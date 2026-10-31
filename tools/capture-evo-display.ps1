param(
    [Parameter(Mandatory=$true)][ValidatePattern('^[a-zA-Z0-9_-]{1,40}$')][string]$Label,
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9._-]*$')][string]$EvoHost='169.254.199.119',
    [string]$IdentityFile
)
$ErrorActionPreference='Stop'
$sshExe=(Get-Command ssh.exe -ErrorAction Stop).Source
$options=@('-o','HostKeyAlgorithms=+ssh-rsa','-o','PubkeyAcceptedAlgorithms=+ssh-rsa',
    '-o','MACs=+hmac-sha1','-o','ConnectTimeout=15')
if($IdentityFile){$options+=@('-i',(Resolve-Path -LiteralPath $IdentityFile).Path)}
$outputDirectory=Join-Path (Split-Path -Parent $PSScriptRoot) 'build/diagnostics'
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$logFile=Join-Path $outputDirectory ("display-$Label-"+[DateTime]::Now.ToString('yyyyMMdd-HHmmss-fff')+'.log')
# Only GET operations and reads. No uploads, mounts, process control or setters.
$script=@'
echo '=== Android Auto state ==='
if [ -f /dev/shmem/nbt-aad-state ]; then cat /dev/shmem/nbt-aad-state; fi
echo '=== Saved surface geometry ==='
if [ -f /dev/shmem/nbt-aad-lm1280 ]; then cat /dev/shmem/nbt-aad-lm1280; fi
echo '=== Pending CP layer restore journal ==='
if [ -f /dev/shmem/nbt-aad-cp-layer ]; then cat /dev/shmem/nbt-aad-cp-layer; fi
echo '=== HMI layer 0x80000000 ==='
/opt/sys/bin/LayerManagerControl get layer 0x80000000 2>&1
echo '=== CarPlay layer 0x800d0000 ==='
/opt/sys/bin/LayerManagerControl get layer 0x800d0000 2>&1
echo '=== HMI surface 256 ==='
/opt/sys/bin/LayerManagerControl get surface 256 2>&1
echo '=== CarPlay/AA surface 1280 ==='
/opt/sys/bin/LayerManagerControl get surface 1280 2>&1
echo '=== Snapshot complete ==='
exit 0
'@
[IO.File]::WriteAllText($logFile,"Label: $Label`nCaptured: $([DateTime]::Now.ToString('o'))`n")
$savedPreference=$ErrorActionPreference
try {
    $ErrorActionPreference='Continue'
    ($script.Replace("`r`n","`n")+"`n") | & $sshExe @options "root@$EvoHost" 'sh -s' 2>&1 | ForEach-Object {
        Write-Host "$_"
        Add-Content -LiteralPath $logFile -Value "$_"
    }
    $code=$LASTEXITCODE
} finally {$ErrorActionPreference=$savedPreference}
if($code -ne 0){throw "Read-only capture failed (SSH exit $code). Log: $logFile"}
Write-Host "Snapshot saved: $logFile"
