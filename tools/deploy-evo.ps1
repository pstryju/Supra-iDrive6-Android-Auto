param(
    [ValidatePattern('^[a-zA-Z0-9][a-zA-Z0-9._-]*$')]
    [string]$EvoHost = '169.254.199.119',
    [ValidateRange(1, 65535)][int]$Port = 22,
    [ValidatePattern('^[a-zA-Z0-9_][a-zA-Z0-9_.-]*$')]
    [string]$User = 'root',
    [string]$IdentityFile,
    [string]$PayloadDirectory = $PSScriptRoot,
    [switch]$WithTools,
    [string]$Password = 'ts&SK412',
    [switch]$InteractivePassword
)

$ErrorActionPreference = 'Stop'
$sshExe = (Get-Command ssh.exe -ErrorAction Stop).Source
$scpExe = (Get-Command scp.exe -ErrorAction Stop).Source
$PayloadDirectory = (Resolve-Path -LiteralPath $PayloadDirectory).Path
$files = @('install.sh', 'nbt-aad', 'kombi-player', 'libNbtAad.so', 'NbtAad.xml',
    'NbtAad_ALL_Texts.zip', 'NbtAad_ALL_Images.zip', 'NbtAad.manifest')
foreach ($name in $files) {
    $item = Get-Item -LiteralPath (Join-Path $PayloadDirectory $name)
    if ($item.PSIsContainer -or $item.Length -eq 0) { throw "Missing or empty payload file: $name" }
}
foreach ($name in @('NbtAad_Direct.xml', 'NbtAad_Multimedia.xml', 'home-label.txt', 'home-icon.png')) {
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
if (Test-Path -LiteralPath (Join-Path $PayloadDirectory 'home-branding')) {
    throw 'Experimental widget payload is not supported on develop. Rebuild before deployment.'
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
    param([string]$Executable, [string[]]$Arguments, [string]$Step = 'SSH/SCP', [switch]$CaptureOutput)
    Write-Host "STEP: $Step"
    Add-Content -LiteralPath $logFile -Value "STEP: $Step"
    $savedPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $Executable @Arguments 2>&1 | ForEach-Object {
            $line = "$_"
            Write-Host $line
            Add-Content -LiteralPath $logFile -Value $line
            if ($CaptureOutput) { Write-Output $line }
        }
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $savedPreference }
    if ($code -ne 0) { throw "$Step failed (exit $code). Log: $logFile. Remote staging: $stage" }
}

# PowerShell 5.1 pipelines transcode binary data. Use redirected native streams
# both to bootstrap scp with SSH/cat and to speak SCP to its temporary path.
function Start-BinarySsh {
    param([string]$Command)
    $argsToQuote = $options + @('-T', '-p', "$Port", $destination, $Command)
    $quoted = foreach ($arg in $argsToQuote) {
        '"' + [regex]::Replace([regex]::Replace($arg, '(\\*)"', '$1$1\"'), '(\\+)$', '$1$1') + '"'
    }
    $info = New-Object Diagnostics.ProcessStartInfo
    $info.FileName = $sshExe
    $info.Arguments = $quoted -join ' '
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.RedirectStandardInput = $true
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $process = New-Object Diagnostics.Process
    $process.StartInfo = $info
    if (-not $process.Start()) { throw 'Cannot start binary SSH transfer.' }
    return $process
}

function Read-ScpAck {
    param([IO.Stream]$Stream)
    $code = $Stream.ReadByte()
    if ($code -eq 0) { return }
    if ($code -lt 0) { throw 'Remote scp closed the connection before acknowledging the transfer.' }
    $message = New-Object Text.StringBuilder
    while (($c = $Stream.ReadByte()) -ge 0 -and $c -ne 10 -and $message.Length -lt 4096) {
        [void]$message.Append([char]$c)
    }
    throw "Remote scp error ($code): $message"
}

function Send-SshFiles {
    param([string[]]$Paths, [string]$RemoteDirectory, [switch]$Bootstrap)
    $step = if ($Bootstrap) { 'Bootstrap temporary scp over SSH' } else { "Upload via temporary scp: $RemoteDirectory" }
    Write-Host "STEP: $step"
    Add-Content -LiteralPath $logFile -Value "STEP: $step"
    $command = if ($Bootstrap) { "cat > '$stage/scp' && chmod 700 '$stage/scp'" }
               else { "exec '$stage/scp' -t '$RemoteDirectory'" }
    $process = Start-BinarySsh $command
    $stderr = $process.StandardError.ReadToEndAsync()
    # Drain stdout during the raw bootstrap; during SCP it is the ACK channel.
    $stdout = if ($Bootstrap) { $process.StandardOutput.ReadToEndAsync() } else { $null }
    try {
        $inputStream = $process.StandardInput.BaseStream
        $outputStream = $process.StandardOutput.BaseStream
        if (-not $Bootstrap) { Read-ScpAck $outputStream }
        foreach ($path in $Paths) {
            $item = Get-Item -LiteralPath $path
            if (-not $Bootstrap) {
                if ($item.Name -notmatch '^[a-zA-Z0-9_.-]+$') { throw "Unsupported SCP filename: $($item.Name)" }
                $header = [Text.Encoding]::ASCII.GetBytes("C0644 $($item.Length) $($item.Name)`n")
                $inputStream.Write($header, 0, $header.Length)
                $inputStream.Flush()
                Read-ScpAck $outputStream
            }
            $file = [IO.File]::OpenRead($item.FullName)
            try { $file.CopyTo($inputStream) } finally { $file.Dispose() }
            if (-not $Bootstrap) { $inputStream.WriteByte(0) }
            $inputStream.Flush()
            if (-not $Bootstrap) { Read-ScpAck $outputStream }
        }
        $process.StandardInput.Close()
        if (-not $process.WaitForExit(30000)) { throw 'SSH transfer did not finish within 30 seconds after upload.' }
        $errorText = $stderr.GetAwaiter().GetResult()
        if ($stdout) { [void]$stdout.GetAwaiter().GetResult() }
        if ($process.ExitCode -ne 0) { throw "Binary SSH transfer failed (exit $($process.ExitCode)): $errorText" }
    } catch {
        if (-not $process.HasExited) { $process.Kill(); $process.WaitForExit() }
        $errorText = $stderr.GetAwaiter().GetResult()
        throw "SSH upload failed. Remote staging: $stage. $($_.Exception.Message) $errorText"
    } finally {
        $process.Dispose()
    }
}

# The owner requested the Evo default password in this script. Askpass supplies
# it to OpenSSH without putting it on an SSH/SCP command line.
# Keep host-key verification enabled; accept a new host only after checking it.
Write-Host "Uploading to $destination (OMAP)."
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
    # Only our staging directory can contain a temporary scp. Never remove a
    # system-installed scp, including when installation fails.
    if [ -f ./scp ]; then
        if ! rm -f ./scp; then
            echo 'ERROR: Could not remove temporary scp.'
            result=1
        fi
    fi
    if [ "$result" = 0 ]; then
        # Remove staging while the disk is still writable.
        for file in ./* ./tools/*; do
            if [ -f "$file" ]; then rm -f "$file"; fi
        done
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
$askpassPath = Join-Path ([IO.Path]::GetTempPath()) ('nbt-askpass-' + [Guid]::NewGuid().ToString('N') + '.exe')
$askpassSource = @'
using System;
public static class NbtEvoAskpass {
    public static int Main(string[] args) {
        // Do not answer host-key confirmation or private-key passphrase prompts.
        if (args.Length != 1 || args[0].IndexOf("password", StringComparison.OrdinalIgnoreCase) < 0)
            return 1;
        string password = Environment.GetEnvironmentVariable("NBT_EVO_SSH_PASSWORD");
        if (String.IsNullOrEmpty(password)) return 1;
        Console.WriteLine(password);
        return 0;
    }
}
'@
$usePassword = -not $InteractivePassword -and $Password -and
    (-not $IdentityFile -or $PSBoundParameters.ContainsKey('Password'))
$savedEnvironment = @{}
$restoreNeeded = $false
$temporaryScp = $false
try {
    if ($usePassword) {
        Add-Type -TypeDefinition $askpassSource -OutputAssembly $askpassPath -OutputType ConsoleApplication
        foreach ($name in @('SSH_ASKPASS', 'SSH_ASKPASS_REQUIRE', 'DISPLAY', 'NBT_EVO_SSH_PASSWORD')) {
            $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
        }
        $env:SSH_ASKPASS = $askpassPath
        $env:SSH_ASKPASS_REQUIRE = 'force'
        $env:DISPLAY = 'nbt-evo'
        $env:NBT_EVO_SSH_PASSWORD = $Password
        $options += @('-o', 'PreferredAuthentications=password,keyboard-interactive', '-o', 'NumberOfPasswordPrompts=1')
        Write-Host 'Automatic Evo password authentication enabled.'
        Write-Host 'If the host key is unknown, verify and accept it in a normal SSH session first.'
    }
    [IO.File]::WriteAllText($tempFile, ($wrapper.Replace("`r`n", "`n") + "`n"), [Text.Encoding]::ASCII)
    # QNX /dev/shmem cannot contain directories. Stage on disk instead.
    # Arm the Windows-side recovery before the first remote remount attempt.
    $restoreNeeded = $true
    Invoke-TransferCommand $sshExe ($options + @('-p', "$Port", $destination, $prepareCommand)) -Step 'Prepare writable staging'
    $probe = @(Invoke-TransferCommand $sshExe ($options + @('-p', "$Port", $destination,
        "if command -v scp >/dev/null 2>&1; then echo NBT_SCP_PRESENT; else echo NBT_SCP_MISSING; fi")) -Step 'Check remote scp' -CaptureOutput)
    if ($probe -contains 'NBT_SCP_MISSING') {
        $bootstrapScp = Join-Path $PayloadDirectory 'tools/scp'
        if (-not (Test-Path -LiteralPath $bootstrapScp)) { $bootstrapScp = Join-Path $PSScriptRoot 'scp' }
        $item = Get-Item -LiteralPath $bootstrapScp
        if ($item.PSIsContainer -or $item.Length -eq 0) { throw "Missing bootstrap binary: $bootstrapScp" }
        Write-Host 'Remote scp missing: uploading temporary ARM binary over SSH.'
        $temporaryScp = $true
        Send-SshFiles -Paths @($bootstrapScp) -Bootstrap
    } elseif (-not ($probe -contains 'NBT_SCP_PRESENT')) {
        throw 'Unexpected remote scp probe response.'
    }
    # -O selects legacy SCP: Evo's SSH server does not need an SFTP subsystem.
    # Relative local names also avoid SCP misinterpreting a Windows drive colon.
    Push-Location -LiteralPath $PayloadDirectory
    try {
        $localFiles = @($files | ForEach-Object { './' + $_ })
        if ($temporaryScp) {
            Send-SshFiles -Paths $localFiles -RemoteDirectory $stage
        } else {
            Invoke-TransferCommand $scpExe ($options + @('-O', '-P', "$Port") + $localFiles + @("${destination}:$stage/")) -Step 'Upload application files'
        }
        if ($WithTools) {
            if ($temporaryScp) {
                Send-SshFiles -Paths @('./tools/test_display', './tools/test_controls') -RemoteDirectory "$stage/tools"
            } else {
                Invoke-TransferCommand $scpExe ($options + @('-O', '-P', "$Port", './tools/test_display', './tools/test_controls', "${destination}:$stage/tools/")) -Step 'Upload tools'
            }
        }
    } finally { Pop-Location }
    if ($temporaryScp) {
        # SCP uses the local basename; publish the expected deploy.sh name afterwards.
        Send-SshFiles -Paths @($tempFile) -RemoteDirectory $stage
        $remoteName = [IO.Path]::GetFileName($tempFile)
        Invoke-TransferCommand $sshExe ($options + @('-p', "$Port", $destination, "mv '$stage/$remoteName' '$stage/deploy.sh'")) -Step 'Publish installation wrapper'
    } else {
        Invoke-TransferCommand $scpExe ($options + @('-O', '-P', "$Port", $tempFile, "${destination}:$stage/deploy.sh")) -Step 'Upload installation wrapper'
    }
    $toolArgument = if ($WithTools) { ' --with-tools' } else { '' }
    Invoke-TransferCommand $sshExe ($options + @('-p', "$Port", $destination, "sh $stage/deploy.sh$toolArgument")) -Step 'Install and restore read-only mode'
    $restoreNeeded = $false
} finally {
    if ($restoreNeeded) {
        try {
            $recovery = if ($temporaryScp) {
                'result=0; if mount -o remount rw /fs/sda0; then rm -f ''{0}/scp'' || result=1; else result=1; fi; mount -o remount ro /fs/sda0 || result=1; exit "$result"' -f $stage
            } else { 'mount -o remount ro /fs/sda0' }
            Invoke-TransferCommand $sshExe ($options + @('-p', "$Port", $destination,
                $recovery)) -Step 'Recovery: remove temporary scp and restore read-only mode'
        } catch {
            Write-Warning "Could not restore read-only mode over SSH. On Evo run: mount -o remount ro /fs/sda0. Details: $_"
        }
    }
    Remove-Item -LiteralPath $tempFile -ErrorAction SilentlyContinue
    foreach ($name in $savedEnvironment.Keys) {
        [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
    }
    Remove-Item -LiteralPath $askpassPath -ErrorAction SilentlyContinue
}
Write-Host 'DEPLOY OK. Restart Evo manually before starting Android Auto.'
