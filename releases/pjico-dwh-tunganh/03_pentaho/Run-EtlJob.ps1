[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('J_MAIN','J_HOURLY','J_EXTRACT_REF','J_LOAD_DIM_CONTRACT')]
    [string]$Job,
    [string]$PentahoHome=$env:PJICO_PDI_HOME,
    [string]$JavaHome=$env:PENTAHO_JAVA_HOME
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if ([string]::IsNullOrWhiteSpace($PentahoHome)) { throw 'Set PJICO_PDI_HOME or pass -PentahoHome.' }
if ($JavaHome) { $env:PENTAHO_JAVA_HOME=$JavaHome }
$kitchen=(Resolve-Path (Join-Path $PentahoHome 'Kitchen.bat')).Path
$jobFile=(Resolve-Path (Join-Path $root "03_pentaho/Jobs/$Job.kjb")).Path
$logs=(New-Item -ItemType Directory -Force (Join-Path $root 'logs')).FullName
$log=Join-Path $logs "$Job-$(Get-Date -Format 'yyyyMMdd-HHmmss-fff').log"
$municipalEtl=[Threading.Mutex]::new($false,'Local\PJICO_DWH_ETL')
$entered=$false
try {
    try { $entered=$municipalEtl.WaitOne([TimeSpan]::FromMinutes(45)) }
    catch [Threading.AbandonedMutexException] { $entered=$true }
    if(!$entered) { throw 'Another PJICO DWH job did not finish within 45 minutes.' }
    $command='""'+$kitchen+'" /file:"'+$jobFile+'" /level:Basic /logfile:"'+$log+'""'
    $global:LASTEXITCODE=0
    & cmd.exe /d /s /c $command
    $jobExit=$LASTEXITCODE
    if($jobExit -eq 0 -and (Select-String -LiteralPath $log 'Finished with errors|result=\[false\]' -Quiet)){ $jobExit=1 }
    exit $jobExit
} finally {
    if($entered){$municipalEtl.ReleaseMutex()}
    $municipalEtl.Dispose()
}
