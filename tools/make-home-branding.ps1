param(
    [Parameter(Mandatory=$true)][string]$HmiDataDirectory,
    [Parameter(Mandatory=$true)][string]$OutputDirectory
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing
$repoRoot = Split-Path -Parent $PSScriptRoot
$assetDirectory = Join-Path $OutputDirectory 'widgetasset/NbtAad_Pad/resources'
New-Item -ItemType Directory -Path $assetDirectory -Force | Out-Null
$logo = [Drawing.Bitmap]::new((Join-Path $repoRoot 'milestone-7/plugin/res/aa_row_icon_63x54.png'))
try {
    foreach ($name in @('carplay_inactive.png','carplay_selected.png','carplay_touch.png')) {
        $source = Join-Path $HmiDataDirectory "bmw/id6l/widgetasset/AppleCarPlay_Pad/resources/$name"
        $image = [Drawing.Bitmap]::new($source)
        try {
            if ($image.Width -ne 72 -or $image.Height -ne 378) { throw "Unsupported shortcut texture dimensions: $source" }
            # Preserve the factory strip/borders/highlights. Replace only the
            # bottom glyph region; interpolate the surrounding background.
            for ($y = 315; $y -lt 370; $y++) {
                $left = $image.GetPixel(7, $y)
                $right = $image.GetPixel(56, $y)
                for ($x = 8; $x -lt 56; $x++) {
                    $t = ($x - 7) / 49.0
                    $r = [int]($left.R + ($right.R - $left.R) * $t)
                    $g = [int]($left.G + ($right.G - $left.G) * $t)
                    $b = [int]($left.B + ($right.B - $left.B) * $t)
                    $a = [int]($left.A + ($right.A - $left.A) * $t)
                    $image.SetPixel($x,$y,[Drawing.Color]::FromArgb($a,$r,$g,$b))
                }
            }
            $graphics = [Drawing.Graphics]::FromImage($image)
            try {
                $graphics.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
                $graphics.DrawImage($logo, [Drawing.Rectangle]::new(8,322,48,42))
            } finally { $graphics.Dispose() }
            $image.Save((Join-Path $assetDirectory $name), [Drawing.Imaging.ImageFormat]::Png)
        } finally { $image.Dispose() }
    }
} finally { $logo.Dispose() }
& node (Join-Path $PSScriptRoot 'make-home-branding.mjs') $HmiDataDirectory $OutputDirectory
if ($LASTEXITCODE -ne 0) { throw 'Native home branding generation failed.' }
