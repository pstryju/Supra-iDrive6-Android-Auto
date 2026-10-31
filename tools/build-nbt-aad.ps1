param([string]$ImageName = 'qnx650-sdk', [string]$QnxDirectory)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$sourceDirectory = Join-Path $repoRoot 'milestone-7'
if (-not $QnxDirectory) { $QnxDirectory = Join-Path (Split-Path -Parent $repoRoot) 'qnx650-docker' }
$QnxDirectory = [IO.Path]::GetFullPath($QnxDirectory)
$licenseFile = Join-Path $QnxDirectory '.local-qnx/config/license/licenses'
$outputDirectory = Join-Path $repoRoot 'build'
$dockerCommand = Get-Command docker -ErrorAction SilentlyContinue
if ($dockerCommand) { $dockerExe = $dockerCommand.Source }
else { $dockerExe = Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop\resources\bin\docker.exe' }
if (-not (Test-Path -LiteralPath $dockerExe)) { throw 'Docker CLI not found.' }
if (-not (Test-Path -LiteralPath $licenseFile)) { throw "License missing. Run $QnxDirectory/tools/set-qnx650-license.ps1 first." }
if (-not (Test-Path -LiteralPath (Join-Path $sourceDirectory 'Makefile'))) { throw 'Milestone 7 Makefile missing.' }

& $dockerExe image inspect $ImageName --format '{{.Id}}'
if ($LASTEXITCODE -ne 0) { throw "Docker image unavailable: $ImageName" }

$containerName = 'nbt-aad-build-' + [Guid]::NewGuid().ToString('N')
$created = $false
try {
    # Use the native container filesystem, not Windows bind mounts.
    # -B rebuilds every object even if the source tree contains old artifacts.
    & $dockerExe create --name $containerName --network none $ImageName `
        make -B -C /src/milestone-7 nbt-aad
    if ($LASTEXITCODE -ne 0) { throw 'Cannot create build container.' }
    $created = $true
    & $dockerExe cp $sourceDirectory "${containerName}:/src/"
    if ($LASTEXITCODE -ne 0) { throw 'Cannot copy source code to container.' }
    & $dockerExe cp $licenseFile "${containerName}:/etc/qnx/license/licenses"
    if ($LASTEXITCODE -ne 0) { throw 'Cannot copy license to container.' }

    & $dockerExe start --attach $containerName
    if ($LASTEXITCODE -ne 0) { throw 'Container execution failed. Review compiler output.' }
    $buildExit = & $dockerExe inspect --format '{{.State.ExitCode}}' $containerName
    if ($LASTEXITCODE -ne 0 -or "$buildExit".Trim() -ne '0') {
        throw "Compilation failed (container exit $buildExit). Review compiler output."
    }

    New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
    # Stage the result so a failed export cannot overwrite the previous build.
    $stagedFile = Join-Path $outputDirectory "nbt-aad.new-$PID"
    & $dockerExe cp "${containerName}:/src/milestone-7/nbt-aad" $stagedFile
    if ($LASTEXITCODE -ne 0) { throw 'Cannot export the compiled binary.' }
    $binary = [IO.File]::ReadAllBytes($stagedFile)
    if ($binary.Length -lt 20 -or $binary[0] -ne 127 -or $binary[1] -ne 69 -or
        $binary[2] -ne 76 -or $binary[3] -ne 70 -or $binary[4] -ne 1 -or
        $binary[5] -ne 1 -or $binary[18] -ne 40 -or $binary[19] -ne 0) {
        throw 'Output is not a little-endian ARM ELF32 binary.'
    }
    $outputFile = Join-Path $outputDirectory 'nbt-aad'
    Move-Item -LiteralPath $stagedFile -Destination $outputFile -Force
    Write-Host "BUILD OK: $outputFile ($($binary.Length) bytes, ELF32 ARM little-endian)"
    Write-Host 'Only the daemon was rebuilt; the HMI plugin and graphics are unchanged.'
} finally {
    if ($created) {
        $savedPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            & $dockerExe rm -f $containerName | Out-Null
            if ($LASTEXITCODE -ne 0) { Write-Warning "Remove the build container manually: $containerName (contains a license copy)." }
        } finally { $ErrorActionPreference = $savedPreference }
    }
}
