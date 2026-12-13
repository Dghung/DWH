[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$InputFile,
    [Parameter(Mandatory=$true)][ValidateSet('Periodic','History')][string]$Channel,
    [ValidatePattern('^N[0-9]{2}-[0-9]{2}$')][string]$LocationCode,
    [ValidatePattern('^[0-9A-Fa-f]{40}$')][string]$ExpectedSha1,
    [ValidatePattern('^[A-Za-z0-9_]+$')][string]$Database = 'PJICO_DWH',
    [string]$StagingRoot = (Join-Path $(if ($env:STAGING_DIR) { $env:STAGING_DIR } else { 'C:\staging' }) 'np')
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$invariant = [Globalization.CultureInfo]::InvariantCulture
Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Utility\Microsoft.PowerShell.Utility.psd1')

function Get-NpSha1($Content) {
    $algorithm = [Security.Cryptography.SHA1]::Create()
    try { return ([BitConverter]::ToString($algorithm.ComputeHash($Content))).Replace('-','').ToLowerInvariant() }
    finally { $algorithm.Dispose() }
}

function Convert-NpMeasure([string]$Text) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return [DBNull]::Value }
    $number = [decimal]::Parse($Text, [Globalization.NumberStyles]::Float, $invariant)
    if ($number -eq -999) { return [DBNull]::Value }
    return $number
}

function Move-NpStagedFile([string]$Source, [string]$Folder, [string]$Hash) {
    $inputStream = [IO.File]::OpenRead($Source)
    try { $existingHash = Get-NpSha1 $inputStream }
    finally { $inputStream.Dispose() }
    if ($existingHash -ine $Hash) { throw "NP input changed after SQL load: $Source" }
    $null = New-Item -ItemType Directory -Path $Folder -Force
    if ((Get-Item -LiteralPath $Folder).Attributes -band [IO.FileAttributes]::ReparsePoint) {
        throw "NP archive folder is a link: $Folder"
    }
    $name = Split-Path $Source -Leaf
    for ($suffix=0; $suffix -lt 1000; $suffix++) {
        $archiveName = if ($suffix -eq 0) { $name } else { "${suffix}_$name" }
        $destination = Join-Path $Folder $archiveName
        try {
            [IO.File]::Move($Source, $destination)
            return $destination
        } catch [IO.IOException] {
            if (-not (Test-Path -LiteralPath $destination)) { throw }
        }
    }
    throw "No available NP archive name for $name"
}

$staging = (Get-Item -LiteralPath $StagingRoot).FullName
$inbox = Get-Item -LiteralPath (Join-Path $staging 'inbox')
$file = if ([IO.Path]::IsPathRooted($InputFile)) { Get-Item -LiteralPath $InputFile }
        else { Get-Item -LiteralPath (Join-Path $inbox.FullName $InputFile) }
if ($file.PSIsContainer -or $file.Extension -ine '.csv' -or
    $file.DirectoryName -ine $inbox.FullName -or
    ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
    ($inbox.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
    throw 'Select a CSV file directly inside the NP inbox.'
}
if ($file.Name -match '^np_(N[0-9]{2}-[0-9]{2})_') {
    $fileLocation = $Matches[1].ToUpperInvariant()
    if ($LocationCode -and $LocationCode -ine $fileLocation) { throw 'Location conflicts with the NP filename.' }
    $LocationCode = $fileLocation
}
if (-not $LocationCode) { throw 'Supply -LocationCode when the CSV name does not identify a location.' }
$LocationCode = $LocationCode.ToUpperInvariant()

$bytes = [IO.File]::ReadAllBytes($file.FullName)
$hash = Get-NpSha1 $bytes
if ($ExpectedSha1 -and $hash -ine $ExpectedSha1) { throw 'NP file changed after Pentaho calculated SHA-1.' }

$observations = New-Object System.Data.DataTable
$null = $observations.Columns.Add('RowNumber', [int])
$null = $observations.Columns.Add('ObservationUtc', [datetime])
$observations.Columns['ObservationUtc'].DateTimeMode = [Data.DataSetDateTime]::Utc
foreach ($name in 'Temperature_C','Humidity_Pct','Precip_mm','WindSpeed_ms') {
    $null = $observations.Columns.Add($name, [decimal])
}
$rejected = New-Object System.Data.DataTable
$null = $rejected.Columns.Add('RowNumber', [int])
$null = $rejected.Columns.Add('RowContent', [string])
$null = $rejected.Columns.Add('Reason', [string])

$columns = @{}
$required = @('YEAR','MO','DY','HR','T2M','RH2M','PRECTOTCORR','WS10M')
$lines = [Text.Encoding]::UTF8.GetString($bytes) -split '\r?\n'
$utcNow = [datetime]::UtcNow
$lineNumber = 0
foreach ($rawLine in $lines) {
    $lineNumber++
    $line = $rawLine.Trim().TrimStart([char]0xFEFF)
    if ($line.Length -eq 0) { continue }
    if ($columns.Count -eq 0 -and $line -match '^Dates.*\b(?:LST|Local Solar Time)\b') {
        throw 'NP CSV must be exported using time-standard=UTC.'
    }
    $values = @($line.Split(',') | ForEach-Object { $_.Trim().Trim('"') })
    if ($columns.Count -eq 0) {
        if ($values -notcontains 'YEAR' -or $values -notcontains 'HR') { continue }
        for ($index=0; $index -lt $values.Count; $index++) {
            if ($columns.ContainsKey($values[$index])) { throw "Duplicate NP column: $($values[$index])" }
            $columns[$values[$index]] = $index
        }
        foreach ($name in $required) {
            if (-not $columns.ContainsKey($name)) { throw "Missing NP column $name in $($file.Name)" }
        }
        continue
    }
    try {
        if ($values.Count -ne $columns.Count) { throw 'Wrong number of fields.' }
        $time = [datetime]::new([int]$values[$columns.YEAR], [int]$values[$columns.MO],
            [int]$values[$columns.DY], [int]$values[$columns.HR], 0, 0, [DateTimeKind]::Utc)
        if ($time -gt $utcNow) { continue }
        $row = $observations.NewRow()
        $row['RowNumber'] = $lineNumber
        $row['ObservationUtc'] = $time
        $row['Temperature_C'] = Convert-NpMeasure $values[$columns.T2M]
        $row['Humidity_Pct'] = Convert-NpMeasure $values[$columns.RH2M]
        $row['Precip_mm'] = Convert-NpMeasure $values[$columns.PRECTOTCORR]
        $row['WindSpeed_ms'] = Convert-NpMeasure $values[$columns.WS10M]
        if (!$row.IsNull('Temperature_C') -and [Math]::Abs($row['Temperature_C']) -gt 9999.99) { throw 'Temperature exceeds the SQL decimal range.' }
        if (!$row.IsNull('Humidity_Pct') -and ($row['Humidity_Pct'] -lt 0 -or $row['Humidity_Pct'] -gt 100)) { throw 'Humidity outside 0-100 percent.' }
        if (!$row.IsNull('Precip_mm') -and ($row['Precip_mm'] -lt 0 -or $row['Precip_mm'] -gt 9999999.999)) { throw 'Precipitation outside the SQL decimal range.' }
        if (!$row.IsNull('WindSpeed_ms') -and ($row['WindSpeed_ms'] -lt 0 -or $row['WindSpeed_ms'] -gt 99999.999)) { throw 'Wind speed outside the SQL decimal range.' }
        $observations.Rows.Add($row)
    } catch {
        $reject = $rejected.NewRow()
        $reject['RowNumber'] = $lineNumber
        $reject['RowContent'] = $rawLine
        $reason = ('Line {0}: {1}' -f $lineNumber,$_.Exception.Message)
        $reject['Reason'] = $reason.Substring(0, [Math]::Min(1000, $reason.Length))
        $rejected.Rows.Add($reject)
    }
}
if ($columns.Count -eq 0) { throw 'NP CSV has no supported column header.' }

$connection = New-Object System.Data.SqlClient.SqlConnection(
    "Server=tcp:127.0.0.1,1433;Database=$Database;Integrated Security=True;Encrypt=True;TrustServerCertificate=True;Application Name=Pentaho NP ETL"
)
try {
    $connection.Open()
    $create = $connection.CreateCommand()
    try {
        $create.CommandText = @'
CREATE TABLE #NpInput (
    RowNumber int NOT NULL, ObservationUtc datetime2(0) NOT NULL,
    Temperature_C decimal(6,2) NULL, Humidity_Pct decimal(5,2) NULL,
    Precip_mm decimal(10,3) NULL, WindSpeed_ms decimal(8,3) NULL
);
CREATE TABLE #NpReject (RowNumber int NOT NULL, RowContent nvarchar(max) NOT NULL, Reason nvarchar(1000) NOT NULL);
'@
        $null = $create.ExecuteNonQuery()
    } finally { $create.Dispose() }

    foreach ($inputTable in @(@{Name='#NpInput'; Rows=$observations}, @{Name='#NpReject'; Rows=$rejected})) {
        $dataTable = $inputTable.Rows
        if ($dataTable.Rows.Count -eq 0) { continue }
        $bulk = New-Object System.Data.SqlClient.SqlBulkCopy($connection)
        try {
            $bulk.DestinationTableName = $inputTable.Name
            $bulk.BulkCopyTimeout = 120
            foreach ($column in $dataTable.Columns) {
                $null = $bulk.ColumnMappings.Add($column.ColumnName,$column.ColumnName)
            }
            $bulk.WriteToServer($dataTable)
        } finally { $bulk.Dispose() }
    }

    $command = $connection.CreateCommand()
    try {
        $command.CommandTimeout = 180
        $command.CommandText = [IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\PJICO_DWH\sql\23_load_np_hourly_and_daily.sql'))
        $command.Parameters.Add('@IsHistory',[Data.SqlDbType]::Bit).Value = ($Channel -eq 'History')
        $command.Parameters.Add('@LocationCode',[Data.SqlDbType]::VarChar,10).Value = $LocationCode
        $command.Parameters.Add('@FileName',[Data.SqlDbType]::NVarChar,260).Value = $file.Name
        $command.Parameters.Add('@FileHash',[Data.SqlDbType]::Char,40).Value = $hash
        $command.Parameters.Add('@FileSize',[Data.SqlDbType]::BigInt).Value = [long]$bytes.Length
        $reader = $command.ExecuteReader()
        try {
            if (-not $reader.Read()) { throw 'NP SQL loader returned no summary.' }
            $result = [ordered]@{}
            for ($index=0; $index -lt $reader.FieldCount; $index++) {
                $result[$reader.GetName($index)] = $reader.GetValue($index)
            }
        } finally { $reader.Dispose() }
    } finally { $command.Dispose() }
} finally { $connection.Dispose() }

$folder = Join-Path $staging 'duplicate'
if ($result.Disposition -eq 'LOADED' -or $result.Disposition -eq 'RECOVER_ARCHIVE') {
    $processed = Join-Path (Join-Path $staging 'processed') $result.ArchiveDay
    if ($result.Disposition -eq 'LOADED' -or -not (Test-Path -LiteralPath (Join-Path $processed $file.Name))) {
        $folder = $processed
    }
}
$result.ArchivePath = Move-NpStagedFile $file.FullName $folder $hash
[pscustomobject]$result | ConvertTo-Json -Compress
