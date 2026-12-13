[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][ValidateSet('AWC','IEM')][string]$Feed,
    [Parameter(Mandatory=$true)][string]$InputFile,
    [ValidatePattern('^[0-9A-Fa-f]{40}$')][string]$ExpectedSha1,
    [ValidatePattern('^[A-Za-z0-9_]+$')][string]$Database='PJICO_DWH',
    [string]$StagingRoot=$(if ($env:STAGING_DIR) { $env:STAGING_DIR } else { 'C:\staging' })
)

$ErrorActionPreference='Stop'
Set-StrictMode -Version 2
Import-Module (Join-Path $PSHOME 'Modules\Microsoft.PowerShell.Utility\Microsoft.PowerShell.Utility.psd1')
$invariant=[Globalization.CultureInfo]::InvariantCulture
$Feed=$Feed.ToUpperInvariant()
$feedRoot=(Get-Item -LiteralPath (Join-Path $StagingRoot $Feed.ToLowerInvariant())).FullName
$inbox=Get-Item -LiteralPath (Join-Path $feedRoot 'inbox')
$file=if ([IO.Path]::IsPathRooted($InputFile)) { Get-Item -LiteralPath $InputFile }
      else { Get-Item -LiteralPath (Join-Path $inbox.FullName $InputFile) }
$ext=if ($Feed -eq 'AWC') { '.xml' } else { '.csv' }
if ($file.PSIsContainer -or $file.Extension -ine $ext -or $file.DirectoryName -ine $inbox.FullName -or
    ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) -or
    ($inbox.Attributes -band [IO.FileAttributes]::ReparsePoint)) { throw "Select a $Feed $ext file directly inside its inbox." }
$bytes=[IO.File]::ReadAllBytes($file.FullName)

function Get-Sha1($InputData) {
    $algorithm=[Security.Cryptography.SHA1]::Create()
    try { ([BitConverter]::ToString($algorithm.ComputeHash($InputData))).Replace('-','').ToLowerInvariant() }
    finally { $algorithm.Dispose() }
}

function Measure-Number([string]$Text,[decimal]$Factor=1,[decimal]$Offset=0) {
    if ([string]::IsNullOrWhiteSpace($Text)) { return [DBNull]::Value }
    $value=$Text.Trim()
    if ($value -in @('M','NA','NULL')) { return [DBNull]::Value }
    if ($value -eq 'T') { return [decimal]0 }
    $number=[decimal]::Parse($value,[Globalization.NumberStyles]::Float,$invariant)
    if ($number -eq -999) { return [DBNull]::Value }
    return ($number+$Offset)*$Factor
}

function Round-MetarMeasure($Value,[int]$Scale) {
    if ($Value -is [DBNull]) { return [DBNull]::Value }
    return [math]::Round([decimal]$Value,$Scale,[MidpointRounding]::AwayFromZero)
}

function Put-Report([datetime]$Observed,[string]$Station,[string]$Raw,$Temp,$Dew,$Rh,$Rain,$Wind) {
    $stationCode=$Station.Trim().ToUpperInvariant()
    if ($stationCode -notmatch '^[A-Z0-9]{4}$') { throw "Invalid ICAO station in $($file.Name): $Station" }
    if ($Rh -is [DBNull] -and $Temp -isnot [DBNull] -and $Dew -isnot [DBNull]) {
        $a=17.625
        $b=243.04
        $rhEstimate=100*[math]::Exp(($a*$Dew/($b+$Dew))-($a*$Temp/($b+$Temp)))
        $Rh=[decimal][math]::Max(0,[math]::Min(100,$rhEstimate))
    }
    $row=$table.NewRow()
    $row.Ordinal=$table.Rows.Count+1
    $row.Observed=$Observed
    $row.StationIcao=$stationCode
    $row.IsCorrection=($Raw -match '(?i)(?:^|\s)COR(?=\s|$)')
    $row.Temp=Round-MetarMeasure $Temp 2
    $row.Dew=Round-MetarMeasure $Dew 2
    $row.Rh=Round-MetarMeasure $Rh 2
    $row.Rain=Round-MetarMeasure $Rain 3
    $row.Wind=Round-MetarMeasure $Wind 3
    $table.Rows.Add($row)
}

$table=New-Object System.Data.DataTable
$null=$table.Columns.Add('Ordinal',[int])
$null=$table.Columns.Add('Observed',[datetime])
$table.Columns['Observed'].DateTimeMode=[Data.DataSetDateTime]::Utc
$null=$table.Columns.Add('StationIcao',[string])
$null=$table.Columns.Add('IsCorrection',[bool])
foreach($key in 'Temp','Dew','Rh','Rain','Wind') { $null=$table.Columns.Add($key,[decimal]) }
$content=[Text.Encoding]::UTF8.GetString($bytes).Trim().TrimStart([char]0xFEFF)
if ($Feed -eq 'AWC') {
    # The current PDI TextFileOutput can wrap the complete XML response as one CSV field.
    if ($content.StartsWith('"') -and $content.EndsWith('"')) {
        $content=$content.Substring(1,$content.Length-2).Replace('""','"')
    }
    $settings=New-Object Xml.XmlReaderSettings
    $settings.DtdProcessing=[Xml.DtdProcessing]::Prohibit
    $settings.XmlResolver=$null
    $textReader=New-Object IO.StringReader($content)
    $reader=[Xml.XmlReader]::Create($textReader,$settings)
    try {
        $xml=New-Object Xml.XmlDocument
        $xml.XmlResolver=$null
        $xml.Load($reader)
    } finally { $reader.Dispose(); $textReader.Dispose() }
    foreach($item in $xml.SelectNodes("//*[local-name()='METAR']")) {
        $fields=@{}
        foreach($node in $item.ChildNodes) { $fields[$node.LocalName]=$node.InnerText }
        $time=[datetimeoffset]::Parse($fields['observation_time'],$invariant,[Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime
        Put-Report $time $fields['station_id'] $fields['raw_text'] (Measure-Number $fields['temp_c']) `
            (Measure-Number $fields['dewpoint_c']) ([DBNull]::Value) (Measure-Number $fields['precip_in'] 25.4) `
            (Measure-Number $fields['wind_speed_kt'] 0.514444)
    }
} else {
    Add-Type -AssemblyName Microsoft.VisualBasic
    $reader=New-Object Microsoft.VisualBasic.FileIO.TextFieldParser((New-Object IO.StringReader($content)))
    try {
        $reader.SetDelimiters(',')
        $reader.HasFieldsEnclosedInQuotes=$true
        $columns=@{}
        $head=$reader.ReadFields()
        for($i=0;$i -lt $head.Count;$i++) { $columns[$head[$i]]=$i }
        foreach($key in 'station','valid','tmpf','dwpf','relh','sknt','metar') {
            if (-not $columns.ContainsKey($key)) { throw "Missing IEM field $key" }
        }
        while (-not $reader.EndOfData) {
            $row=$reader.ReadFields()
            if ($row.Count -ne $head.Count) { throw "Malformed IEM CSV near line $($reader.LineNumber)" }
            $time=[datetime]::ParseExact($row[$columns.valid],[string[]]@('yyyy-MM-dd HH:mm','yyyy-MM-dd HH:mm:ss'),
                $invariant,([Globalization.DateTimeStyles]::AssumeUniversal -bor [Globalization.DateTimeStyles]::AdjustToUniversal))
            $rain=if ($columns.ContainsKey('p01m')) { Measure-Number $row[$columns.p01m] }
                  elseif ($columns.ContainsKey('p01i')) { Measure-Number $row[$columns.p01i] 25.4 }
                  else { [DBNull]::Value }
            Put-Report $time $row[$columns.station] $row[$columns.metar] `
                (Measure-Number $row[$columns.tmpf] (5d/9d) -32) (Measure-Number $row[$columns.dwpf] (5d/9d) -32) `
                (Measure-Number $row[$columns.relh]) $rain (Measure-Number $row[$columns.sknt] 0.514444)
        }
    } finally { $reader.Dispose() }
}
if ($table.Rows.Count -eq 0) { throw "No METAR observations in $($file.Name)" }
$hash=Get-Sha1 $bytes
if ($ExpectedSha1 -and $hash -ine $ExpectedSha1) { throw 'METAR file changed after Pentaho calculated SHA-1.' }
$retrieved=if ($file.BaseName -match '_(\d{8}T\d{4})$') {
    [datetime]::ParseExact($Matches[1],'yyyyMMddTHHmm',$invariant)
} else { $file.LastWriteTimeUtc }

$connection=New-Object Data.SqlClient.SqlConnection(
    "Server=tcp:127.0.0.1,1433;Database=$Database;Integrated Security=True;Encrypt=True;TrustServerCertificate=True;Application Name=PJICO METAR ETL"
)
try {
    $connection.Open()
    $create=$connection.CreateCommand()
    try {
        $create.CommandText=@'
CREATE TABLE #MetarInput (
    Ordinal int NOT NULL, Observed datetime2(0) NOT NULL, StationIcao varchar(4) NOT NULL,
    IsCorrection bit NOT NULL, Temp decimal(6,2) NULL, Dew decimal(6,2) NULL,
    Rh decimal(5,2) NULL, Rain decimal(10,3) NULL, Wind decimal(8,3) NULL
);
'@
        $null=$create.ExecuteNonQuery()
    } finally { $create.Dispose() }
    $bulk=New-Object Data.SqlClient.SqlBulkCopy($connection)
    try {
        $bulk.DestinationTableName='#MetarInput'
        $bulk.BulkCopyTimeout=120
        foreach ($column in $table.Columns) { $null=$bulk.ColumnMappings.Add($column.ColumnName,$column.ColumnName) }
        $bulk.WriteToServer($table)
    } finally { $bulk.Dispose() }
    $cmd=$connection.CreateCommand()
    try {
        $cmd.CommandTimeout=180
        $cmd.CommandText=[IO.File]::ReadAllText((Join-Path $PSScriptRoot '..\PJICO_DWH\sql\26_load_metar_hourly_and_daily.sql'))
        $cmd.Parameters.Add('@Feed',[Data.SqlDbType]::VarChar,10).Value=$Feed
        $cmd.Parameters.Add('@FileName',[Data.SqlDbType]::NVarChar,260).Value=$file.Name
        $cmd.Parameters.Add('@Hash',[Data.SqlDbType]::Char,40).Value=$hash
        $cmd.Parameters.Add('@Size',[Data.SqlDbType]::BigInt).Value=[long]$bytes.Length
        $cmd.Parameters.Add('@Retrieved',[Data.SqlDbType]::DateTime2).Value=$retrieved
        $reader=$cmd.ExecuteReader()
        try {
            if (-not $reader.Read()) { throw 'METAR loader returned no SQL result.' }
            $result=[ordered]@{}
            for($i=0;$i -lt $reader.FieldCount;$i++) { $result[$reader.GetName($i)]=$reader.GetValue($i) }
        } finally { $reader.Dispose() }
    } finally { $cmd.Dispose() }
} finally { $connection.Dispose() }

$folder=Join-Path $feedRoot 'duplicate'
if ($result.Disposition -in 'LOADED','RECOVER_ARCHIVE') {
    $processed=Join-Path (Join-Path $feedRoot 'processed') $result.ArchiveDay
    if ($result.Disposition -eq 'LOADED' -or -not (Test-Path -LiteralPath (Join-Path $processed $file.Name))) { $folder=$processed }
}
$null=New-Item -ItemType Directory -Path $folder -Force
if ((Get-Item -LiteralPath $folder).Attributes -band [IO.FileAttributes]::ReparsePoint) {
    throw "METAR archive folder is a link: $folder"
}
$check=[IO.File]::OpenRead($file.FullName)
try { if ((Get-Sha1 $check) -ine $hash) { throw 'METAR file changed after SQL load.' } }
finally { $check.Dispose() }
$dest=Join-Path $folder $file.Name
for($i=1; (Test-Path -LiteralPath $dest) -and $i -le 1000; $i++) { $dest=Join-Path $folder "$($i)_$($file.Name)" }
[IO.File]::Move($file.FullName,$dest)
$result.ArchivePath=$dest
$result.ReportsRead=$table.Rows.Count
[pscustomobject]$result | ConvertTo-Json -Compress
