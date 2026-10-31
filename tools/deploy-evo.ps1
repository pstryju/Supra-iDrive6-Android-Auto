param(
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9._-]*$')]
    [string]$EvoHost = '169.254.199.119',
    [ValidateRange(1, 65535)][int]$Port = 22,
    [ValidatePattern('^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$')]
    [string]$User = 'root',
    [string]$IdentityFile,
    [string]$PayloadDirectory = $PSScriptRoot,
    [switch]$WithTools
)

$ErrorActionPreference = 'Stop'
$sshExe = (Get-Command ssh.exe -ErrorAction Stop).Source
$scpExe = (Get-Command scp.exe -ErrorAction Stop).Source
$PayloadDirectory = (Resolve-Path -LiteralPath $PayloadDirectory).Path
$files = @('install.sh', 'nbt-aad', 'libNbtAad.so', 'NbtAad.xml',
    'NbtAad_ALL_Texts.zip', 'NbtAad_ALL_Images.zip', 'NbtAad.manifest')
foreach ($name in $files) {
    $item = Get-Item -LiteralPath (Join-Path $PayloadDirectory $name)
    if ($item.PSIsContainer -or $item.Length -eq 0) { throw "Missing or empty payload file: $name" }
}
foreach ($name in @('NbtAad_Direct.xml', 'NbtAad_Multimedia.xml', 'home-label.txt', 'home-icon.png', 'restore-home-branding.sh')) {
    $path = Join-Path $PayloadDirectory $name
    if (Test-Path -LiteralPath $path) {
        $item = Get-Item -LiteralPath $path
        if ($item.PSIsContainer -or $item.Length -eq 0) { throw "Empty optional resource: $name" }
        $files += $name
    }
}
if ($WithTools) {
    foreach ($name in @('tools/test_display', 'tools/test_controls')) {
        $item = Get-Item -LiteralPath (Join-Path $PayloadDirectory $name)
        if ($item.PSIsContainer -or $item.Length -eq 0) { throw "Missing or empty tool: $name" }
    }
}
$brandingDirectory = Join-Path $PayloadDirectory 'home-branding'
$hasBranding = Test-Path -LiteralPath $brandingDirectory
if ($hasBranding -and -not (Test-Path -LiteralPath (Join-Path $brandingDirectory 'home-branding-check'))) {
    throw 'Incomplete home-branding payload: checker missing.'
}

$options = @('-o', 'HostKeyAlgorithms=+ssh-rsa', '-o', 'PubkeyAcceptedAlgorithms=+ssh-rsa', '-o', 'MACs=+hmac-sha1',
    '-o', 'ConnectTimeout=15', '-o', 'ServerAliveInterval=10', '-o', 'ServerAliveCountMax=3')
if ($IdentityFile) {
    $options += @('-i', (Resolve-Path -LiteralPath $IdentityFile).Path)
}
$destination = "$User@$EvoHost"
$stage = '/fs/sda0/var/tmp/nbt-aad-upload-' + [Guid]::NewGuid().ToString('N')
$logFile = Join-Path $PayloadDirectory 'deploy-evo.log'
[IO.File]::WriteAllText($logFile, "Deploy to $destination started $([DateTime]::Now.ToString('s'))`r`n")

function Invoke-TransferCommand {
    param([string]$Executable, [string[]]$Arguments, [string]$Step = 'SSH/SCP')
    Write-Host "STEP: $Step"
    Add-Content -LiteralPath $logFile -Value "STEP: $Step"
    $savedPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $Executable @Arguments 2>&1 | ForEach-Object {
            $line = "$_"
            Write-Host $line
            Add-Content -LiteralPath $logFile -Value $line
        }
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $savedPreference }
    if ($code -ne 0) { throw "$Step failed (exit $code). Log: $logFile. Remote staging: $stage" }
}

# No password is saved or passed on the command line. OpenSSH prompts normally.
# Keep host-key verification enabled; accept a new host only after checking it.
Write-Host "Uploading to $destination (OMAP); OpenSSH may request the password for each connection."
$prepareCommand = "[ -d /opt/hmi/ID5/data/ro ] || { echo 'ERROR: Not hu-omap'; exit 1; }; mount -o remount rw /fs/sda0 && mkdir -p /fs/sda0/var/tmp && [ ! -e $stage ] && mkdir $stage"
if ($WithTools) { $prepareCommand += " && mkdir $stage/tools" }
$wrapper = @'
#!/bin/sh
set -e
case "$0" in */*) cd "${0%/*}" ;; esac
[ -d /opt/hmi/ID5/data/ro ]
finish() {
    result=$?
    trap - 0 1 2 3 15
    set +e
    if [ "$result" = 0 ]; then
        # Remove staging while the disk is still writable.
        for file in ./* ./tools/*; do
            if [ -f "$file" ]; then rm -f "$file"; fi
        done
        # This is only the freshly created upload directory, never /opt/hmi.
        if [ -d ./home-branding ]; then rm -rf ./home-branding; fi
        if [ -d ./tools ]; then rmdir ./tools; fi
        stage=$PWD
        cd /fs/sda0/var/tmp
        rmdir "$stage" || echo "NOTE: Could not remove staging: $stage"
    else
        echo "Installation failed; uploaded files retained in $PWD"
    fi
    if mount -o remount ro /fs/sda0; then
        echo 'Partition /fs/sda0 restored to read-only.'
    else
        echo 'ERROR: Could not restore read-only mode. Run: mount -o remount ro /fs/sda0'
        result=1
    fi
    exit "$result"
}
trap finish 0
trap 'exit 1' 1 2 3 15
mount -o remount rw /fs/sda0
sh ./install.sh "$@"
'@
$tempFile = Join-Path ([IO.Path]::GetTempPath()) ('nbt-deploy-' + [Guid]::NewGuid().ToString('N') + '.sh')
$restoreNeeded = $false
try {
    [IO.File]::WriteAllText($tempFile, ($wrapper.Replace("`r`n", "`n") + "`n"), [Text.Encoding]::ASCII)
    # QNX /dev/shmem cannot contain directories. Stage on disk instead.
    # Arm the Windows-side recovery before the first remote remount attempt.
    $restoreNeeded = $true
    Invoke-TransferCommand $sshExe ($options + @('-p', "$Port", $destination, $prepareCommand)) -Step 'Prepare writable staging'
    # -O selects legacy SCP: Evo's SSH server does not need an SFTP subsystem.
    # Relative local names also avoid SCP misinterpreting a Windows drive colon.
    Push-Location -LiteralPath $PayloadDirectory
    try {
        $localFiles = @($files | ForEach-Object { './' + $_ })
        Invoke-TransferCommand $scpExe ($options + @('-O', '-P', "$Port") + $localFiles + @("${destination}:$stage/")) -Step 'Upload application files'
        if ($hasBranding) {
            Invoke-TransferCommand $scpExe ($options + @('-O', '-r', '-P', "$Port", './home-branding', "${destination}:$stage/")) -Step 'Upload conditional home shortcut appearance'
        }
        if ($WithTools) {
            Invoke-TransferCommand $scpExe ($options + @('-O', '-P', "$Port", './tools/test_display', './tools/test_controls', "${destination}:$stage/tools/")) -Step 'Upload tools'
        }
    } finally { Pop-Location }
    Invoke-TransferCommand $scpExe ($options + @('-O', '-P', "$Port", $tempFile, "${destination}:$stage/deploy.sh")) -Step 'Upload installation wrapper'
    $toolArgument = if ($WithTools) { ' --with-tools' } else { '' }
    Invoke-TransferCommand $sshExe ($options + @('-p', "$Port", $destination, "sh $stage/deploy.sh$toolArgument")) -Step 'Install and restore read-only mode'
    $restoreNeeded = $false
} finally {
    if ($restoreNeeded) {
        try {
            Invoke-TransferCommand $sshExe ($options + @('-p', "$Port", $destination,
                "mount -o remount ro /fs/sda0")) -Step 'Recovery: restore read-only mode'
        } catch {
            Write-Warning "Could not restore read-only mode over SSH. On Evo run: mount -o remount ro /fs/sda0. Details: $_"
        }
    }
    Remove-Item -LiteralPath $tempFile -ErrorAction SilentlyContinue
}
Write-Host 'DEPLOY OK. Restart Evo manually before starting Android Auto.'
