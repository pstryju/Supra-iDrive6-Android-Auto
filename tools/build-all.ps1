param(
    [string]$ImageName = 'qnx650-sdk',
    [string]$PythonImage = 'python:3.12-slim',
    [string]$OutputDirectory,
    [string]$HmiDataDirectory = (Join-Path $env:USERPROFILE 'evo/opt/hmi/ID5/data/ro'),
    [switch]$EnableHomeBranding,
    [string]$QnxDirectory
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$sourceDirectory = Join-Path $repoRoot 'milestone-7'
if (-not $QnxDirectory) { $QnxDirectory = Join-Path (Split-Path -Parent $repoRoot) 'qnx650-docker' }
$QnxDirectory = [IO.Path]::GetFullPath($QnxDirectory)
$licenseFile = Join-Path $QnxDirectory '.local-qnx/config/license/licenses'
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $repoRoot 'build' }
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
$dockerCommand = Get-Command docker -ErrorAction SilentlyContinue
if ($dockerCommand) { $dockerExe = $dockerCommand.Source }
else { $dockerExe = Join-Path $env:LOCALAPPDATA 'Programs\DockerDesktop\resources\bin\docker.exe' }

function Invoke-Docker {
    param([string[]]$DockerArgs)
    # Windows PowerShell must not treat compiler warnings on stderr as fatal.
    $savedPreference = $ErrorActionPreference
    try {
        $ErrorActionPreference = 'Continue'
        & $dockerExe @DockerArgs | Out-Host
        $code = $LASTEXITCODE
    } finally { $ErrorActionPreference = $savedPreference }
    if ($code -ne 0) { throw "Docker operation failed (exit $code): $($DockerArgs[0])" }
}

function Assert-ArmBinary {
    param([string]$Path, [int]$ExpectedElfType = 0)
    $b = [IO.File]::ReadAllBytes($Path)
    if ($b.Length -lt 20 -or $b[0] -ne 127 -or $b[1] -ne 69 -or
        $b[2] -ne 76 -or $b[3] -ne 70 -or $b[4] -ne 1 -or
        $b[5] -ne 1 -or $b[18] -ne 40 -or $b[19] -ne 0) {
        throw "Not an ARM little-endian ELF32 binary: $Path"
    }
    $elfType = [int]$b[16] + 256 * [int]$b[17]
    if ($ExpectedElfType -ne 0 -and $elfType -ne $ExpectedElfType) {
        throw "Wrong ELF type $elfType (expected $ExpectedElfType): $Path. QNX executables must use ET_EXEC (2), libraries ET_DYN (3)."
    }
}

if (-not (Test-Path -LiteralPath $dockerExe)) { throw 'Docker CLI not found.' }
if (-not (Test-Path -LiteralPath $licenseFile)) { throw "License missing. Run $QnxDirectory/tools/set-qnx650-license.ps1 first." }
foreach ($required in @('Makefile', 'rhmiapp/make_db.py', 'rhmiapp/lib/libAppFramework.A.so', 'rhmiapp/lib/libCoreFramework.A.so')) {
    if (-not (Test-Path -LiteralPath (Join-Path $sourceDirectory $required))) { throw "Missing source dependency: $required" }
}
Invoke-Docker -DockerArgs @('image', 'inspect', $ImageName, '--format', '{{.Id}}')

$runId = [Guid]::NewGuid().ToString('N')
$sdkContainer = "nbt-all-$runId"
$resourcesContainer = "nbt-resources-$runId"
$containers = New-Object 'System.Collections.Generic.List[string]'
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$staging = Join-Path $OutputDirectory ".staging-$runId"
New-Item -ItemType Directory -Path $staging -Force | Out-Null
$startedAt = [DateTime]::UtcNow

# Paths relative to milestone-7, paired with paths relative to build.
$binaries = @(
    @('nbt-aad', 'nbt-aad'),
    @('rhmiapp/libNbtAad.so', 'libNbtAad.so'),
    @('test_display', 'tools/test_display'),
    @('test_controls', 'tools/test_controls'),
    @('plugin/libhmiaad.so', 'legacy/libhmiaad.so'),
    @('plugin/plugin_check', 'legacy/plugin_check')
)
$makefileText = [IO.File]::ReadAllText((Join-Path $sourceDirectory 'Makefile'))
if ($makefileText -match '(?m)^test_lm_layer:') {
    $binaries += ,@('test_lm_layer', 'tools/test_lm_layer')
}
$assets = @('NbtAad.manifest', 'NbtAad.xml', 'NbtAad_Direct.xml', 'NbtAad_Multimedia.xml')
if (Test-Path -LiteralPath (Join-Path $sourceDirectory 'rhmiapp/home-label.txt')) { $assets += 'home-label.txt' }
$generated = @('NbtAad_ALL_Texts.zip', 'NbtAad_ALL_Images.zip')
$exportedPaths = New-Object 'System.Collections.Generic.List[string]'
try {
    $brandingDirectory = Join-Path $staging 'home-branding'
    $hasBranding = [bool]$EnableHomeBranding
    if ($hasBranding) {
        if (-not (Test-Path -LiteralPath (Join-Path $sourceDirectory 'rhmiapp/home_branding_profile.hpp'))) {
            throw 'This source revision does not include the experimental home branding implementation.'
        }
        if (-not (Test-Path -LiteralPath (Join-Path $HmiDataDirectory 'bmw/id6l/widget/ID56SeeNowTablet.pbw'))) {
            throw 'Experimental home branding requires a supported -HmiDataDirectory.'
        }
        & (Join-Path $PSScriptRoot 'make-home-branding.ps1') -HmiDataDirectory $HmiDataDirectory -OutputDirectory $brandingDirectory
    } else {
        Write-Host 'Native home appearance experiment disabled; factory widget appearance is retained.'
    }
    Write-Host 'Building every QNX target from milestone-7/Makefile...'
    Invoke-Docker -DockerArgs @('create', '--name', $sdkContainer, '--network', 'none', $ImageName,
        'make', '-B', '-C', '/src/milestone-7', 'all')
    $containers.Add($sdkContainer)
    Invoke-Docker -DockerArgs @('cp', $sourceDirectory, "${sdkContainer}:/src/")
    if ($hasBranding) {
        Invoke-Docker -DockerArgs @('cp', (Join-Path $brandingDirectory 'home_branding_profile.hpp'), "${sdkContainer}:/src/milestone-7/rhmiapp/home_branding_profile.hpp")
    }
    Invoke-Docker -DockerArgs @('cp', $licenseFile, "${sdkContainer}:/etc/qnx/license/licenses")
    Invoke-Docker -DockerArgs @('start', '--attach', $sdkContainer)
    $state = & $dockerExe inspect --format '{{.State.ExitCode}}' $sdkContainer
    if ($LASTEXITCODE -ne 0 -or "$state".Trim() -ne '0') { throw "QNX build failed: $state" }

    foreach ($pair in $binaries) {
        $destination = Join-Path $staging $pair[1]
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Invoke-Docker -DockerArgs @('cp', "${sdkContainer}:/src/milestone-7/$($pair[0])", $destination)
        Assert-ArmBinary -Path $destination
        $exportedPaths.Add($pair[1])
    }
    if ($hasBranding) {
        $checker = Join-Path $brandingDirectory 'home-branding-check'
        Invoke-Docker -DockerArgs @('cp', "${sdkContainer}:/src/milestone-7/home_branding_check", $checker)
        Assert-ArmBinary -Path $checker -ExpectedElfType 2
        foreach ($item in Get-ChildItem -LiteralPath $brandingDirectory -File -Recurse) {
            $relative = $item.FullName.Substring($staging.Length + 1).Replace('\','/')
            $exportedPaths.Add($relative)
        }
    }

    Write-Host 'Regenerating text and image archives from current source assets...'
    # The SDK runtime does not include Python. Use a separate container without
    # a license or network access; Docker may first need to pull its base image.
    Invoke-Docker -DockerArgs @('create', '--name', $resourcesContainer, '--network', 'none',
        $PythonImage, 'python3', '/tmp/milestone-7/rhmiapp/make_db.py')
    $containers.Add($resourcesContainer)
    Invoke-Docker -DockerArgs @('cp', $sourceDirectory, "${resourcesContainer}:/tmp/")
    Invoke-Docker -DockerArgs @('start', '--attach', $resourcesContainer)
    $state = & $dockerExe inspect --format '{{.State.ExitCode}}' $resourcesContainer
    if ($LASTEXITCODE -ne 0 -or "$state".Trim() -ne '0') { throw "Resource generation failed: $state" }

    Add-Type -AssemblyName System.IO.Compression.FileSystem
    foreach ($name in $generated) {
        $destination = Join-Path $staging $name
        Invoke-Docker -DockerArgs @('cp', "${resourcesContainer}:/tmp/milestone-7/rhmiapp/$name", $destination)
        $archive = [IO.Compression.ZipFile]::OpenRead($destination)
        try {
            if ($archive.Entries.Count -eq 0) { throw "Empty generated archive: $name" }
            if ($name -eq 'NbtAad_ALL_Images.zip') {
                foreach ($id in @('55001.png', '55002.png', '55010.png', '55011.png', '55012.png', '55013.png', '55014.png', '55015.png', '55016.png', '55017.png')) {
                    if ($null -eq $archive.GetEntry($id)) { throw "Missing image: $id" }
                }
            }
        } finally { $archive.Dispose() }
        $exportedPaths.Add($name)
    }
    foreach ($name in $assets) {
        Copy-Item -LiteralPath (Join-Path $sourceDirectory "rhmiapp/$name") -Destination (Join-Path $staging $name)
        $exportedPaths.Add($name)
    }
    Copy-Item -LiteralPath (Join-Path $sourceDirectory 'plugin/res/aa_row_icon_63x54.png') -Destination (Join-Path $staging 'home-icon.png')
    $exportedPaths.Add('home-icon.png')
    Copy-Item -LiteralPath (Join-Path $sourceDirectory 'plugin/NbtAadPlugin.xml') -Destination (Join-Path $staging 'legacy/NbtAadPlugin.xml')
    $exportedPaths.Add('legacy/NbtAadPlugin.xml')
    Copy-Item -LiteralPath (Join-Path $repoRoot 'install.sh') -Destination (Join-Path $staging 'install.sh')
    $exportedPaths.Add('install.sh')
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'deploy-evo.ps1') -Destination (Join-Path $staging 'deploy-evo.ps1')
    $exportedPaths.Add('deploy-evo.ps1')
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'restore-home-branding.sh') -Destination (Join-Path $staging 'restore-home-branding.sh')
    $exportedPaths.Add('restore-home-branding.sh')

    $hashes = foreach ($relativePath in $exportedPaths) {
        $hash = Get-FileHash -LiteralPath (Join-Path $staging $relativePath) -Algorithm SHA256
        '{0}  {1}' -f $hash.Hash.ToLowerInvariant(), $relativePath
    }
    $hashes | Set-Content -LiteralPath (Join-Path $staging 'SHA256SUMS.txt') -Encoding ASCII
    $exportedPaths.Add('SHA256SUMS.txt')
    $metadata = [ordered]@{
        source = 'milestone-7'; sdkImage = $ImageName; resourceImage = $PythonImage
        startedUtc = $startedAt.ToString('o'); finishedUtc = [DateTime]::UtcNow.ToString('o')
        target = 'make -B all'; hostTestsRun = $false
    }
    $metadata | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $staging 'build-info.json') -Encoding UTF8
    $exportedPaths.Add('build-info.json')

    # An old appearance payload must not be deployed with an unbranded build.
    # Archive it only once the new build has passed all checks.
    if (-not $hasBranding) {
        $oldBranding = [IO.Path]::GetFullPath((Join-Path $OutputDirectory 'home-branding'))
        $archivedBranding = [IO.Path]::GetFullPath((Join-Path $OutputDirectory "disabled-home-branding-$runId"))
        $outputPrefix = [IO.Path]::GetFullPath($OutputDirectory).TrimEnd('\','/') + [IO.Path]::DirectorySeparatorChar
        if (-not $oldBranding.StartsWith($outputPrefix) -or -not $archivedBranding.StartsWith($outputPrefix)) {
            throw 'Invalid branding archive path.'
        }
        if (Test-Path -LiteralPath $oldBranding) { Move-Item -LiteralPath $oldBranding -Destination $archivedBranding }
    }
    # Publish only after all targets, resources, and validations succeeded.
    # On failure, leave the previous published artifacts and staging for inspection.
    foreach ($relativePath in $exportedPaths) {
        $destination = Join-Path $OutputDirectory $relativePath
        New-Item -ItemType Directory -Path (Split-Path -Parent $destination) -Force | Out-Null
        Move-Item -LiteralPath (Join-Path $staging $relativePath) -Destination $destination -Force
    }
    Remove-Item -LiteralPath (Join-Path $staging 'tools') -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $staging 'legacy') -ErrorAction SilentlyContinue
    if ($hasBranding) {
        # Every file was published above. Remove only verified staging folders.
        $resolvedBranding = [IO.Path]::GetFullPath($brandingDirectory)
        if (-not $resolvedBranding.StartsWith([IO.Path]::GetFullPath($staging) + [IO.Path]::DirectorySeparatorChar)) { throw 'Invalid branding staging path.' }
        Remove-Item -LiteralPath $resolvedBranding -Recurse
    }
    Remove-Item -LiteralPath $staging
    Write-Host "BUILD ALL OK: $OutputDirectory"
    Write-Host 'Install the six main application files from the output root. tools/ and legacy/ are separate artifacts.'
    Write-Host 'Host regression tests have not been executed by this build.'
} finally {
    foreach ($name in $containers) {
        $savedPreference = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Continue'
            & $dockerExe rm -f $name | Out-Null
            if ($LASTEXITCODE -ne 0) { Write-Warning "Remove container manually: $name (SDK container contains a license copy)." }
        } finally { $ErrorActionPreference = $savedPreference }
    }
}
