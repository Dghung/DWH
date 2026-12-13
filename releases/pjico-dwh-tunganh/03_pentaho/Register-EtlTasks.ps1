[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$PentahoHome,
    [string]$JavaHome='C:\JDK17'
)
$ErrorActionPreference='Stop'
$runner=(Resolve-Path (Join-Path $PSScriptRoot 'Run-EtlJob.ps1')).Path
$pdi=(Resolve-Path $PentahoHome).Path
$java=(Resolve-Path $JavaHome).Path
$windowsPowerShell="$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$cfg=@(
    @{Name='J_MAIN';Schedule=@('/SC','DAILY','/ST','05:00')},
    @{Name='J_HOURLY';Schedule=@('/SC','HOURLY','/MO','1','/ST','00:10')},
    @{Name='J_EXTRACT_REF';Schedule=@('/SC','MONTHLY','/D','1','/ST','05:00')}
)
foreach($item in $cfg){
    $taskName="PJICO_DWH_$($item.Name)"
    & schtasks.exe /Query /TN $taskName 2>$null | Out-Null
    if($LASTEXITCODE -eq 0){throw "A task named $taskName already exists."}
}
$launchRoot=Join-Path (Split-Path $pdi -Parent) 'pjico-task-launchers'
[void](New-Item -ItemType Directory -Force $launchRoot)
foreach($item in $cfg){
    $taskName="PJICO_DWH_$($item.Name)"
    $launch=Join-Path $launchRoot "$($item.Name).cmd"
    Set-Content -LiteralPath $launch -Encoding ascii -Value @(
        '@echo off',
        ('"{0}" -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{1}" -Job {2} -PentahoHome "{3}" -JavaHome "{4}"' -f $windowsPowerShell,$runner,$item.Name,$pdi,$java),
        'exit /b %errorlevel%'
    )
    $action='"'+$launch+'"'
    $schedule=$item.Schedule
    & schtasks.exe /Create /TN $taskName /TR $action @schedule /IT /RL LIMITED
    if($LASTEXITCODE){throw "schtasks failed for $taskName"}
}
