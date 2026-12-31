# Downloads the official LibreOffice Windows installer and provisions the
# trimmed runtime bundled beside saber.exe for offline DOCX -> PDF conversion.
[CmdletBinding()]
param(
  [string]$Version = '26.8.4',
  [string]$ExpectedSha256 = 'EE44CBDB322E78EB730CCC4F6A3363443F71918B8AC7970DD3297A44DA4588DB',
  [string]$CacheDir = (Join-Path $env:TEMP 'saber-libreoffice-cache'),
  [string]$TargetDir = '',
  [switch]$Force
)

$ErrorActionPreference = 'Stop'
$windowsDir = Split-Path -Parent $PSScriptRoot
if (-not $TargetDir) { $TargetDir = Join-Path $windowsDir 'libreoffice' }
$target = $TargetDir
$soffice = Join-Path $target 'program\soffice.com'

if ((Test-Path -LiteralPath $soffice) -and -not $Force) {
  Write-Output "Bundled LibreOffice already present at $target"
  exit 0
}

New-Item -ItemType Directory -Force -Path $CacheDir | Out-Null
$msiUrl = "https://download.documentfoundation.org/libreoffice/stable/$Version/win/x86_64/LibreOffice_${Version}_Win_x86-64.msi"
$msi = Join-Path $CacheDir "LibreOffice_${Version}_Win_x86-64.msi"
$log = Join-Path $CacheDir "extract-${Version}.log"

if (-not (Test-Path -LiteralPath $msi)) {
  $partial = "$msi.part"
  if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force }
  Write-Output "Downloading $msiUrl"
  & curl.exe -L --fail --silent --show-error -o $partial $msiUrl
  if ($LASTEXITCODE -ne 0) {
    Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
    throw "LibreOffice download failed (curl exit $LASTEXITCODE)"
  }
  Move-Item -LiteralPath $partial -Destination $msi -Force
}

$hash = (Get-FileHash -LiteralPath $msi -Algorithm SHA256).Hash
if ($hash -ne $ExpectedSha256.ToUpperInvariant()) {
  throw "LibreOffice MSI SHA256 mismatch: expected $ExpectedSha256, got $hash"
}

if (Test-Path -LiteralPath $target) {
  Remove-Item -LiteralPath $target -Recurse -Force
}
New-Item -ItemType Directory -Force -Path $target | Out-Null

Write-Output "Extracting LibreOffice $Version to $target"
$p = Start-Process -FilePath 'msiexec.exe' -ArgumentList @(
  '/a', $msi, '/qn', "TARGETDIR=$target", '/L*v', $log
) -Wait -PassThru
if ($p.ExitCode -ne 0) {
  throw "LibreOffice administrative extraction failed (msiexec exit $($p.ExitCode)); see $log"
}

# Trim components that are not used by headless Writer -> PDF conversion.
$resourceDir = Join-Path $target 'program\resource'
if (Test-Path -LiteralPath $resourceDir) {
  Get-ChildItem -LiteralPath $resourceDir -Directory |
    Where-Object { $_.Name -notin @('en_GB', 'zh_CN', 'zh_TW') } |
    Remove-Item -Recurse -Force
}
$extensionsDir = Join-Path $target 'share\extensions'
if (Test-Path -LiteralPath $extensionsDir) {
  Get-ChildItem -LiteralPath $extensionsDir -Directory |
    Where-Object { $_.Name -like 'dict-*' } |
    Remove-Item -Recurse -Force
}
$configDir = Join-Path $target 'share\config'
if (Test-Path -LiteralPath $configDir) {
  Get-ChildItem -LiteralPath $configDir -File -Filter 'images_*.zip' |
    Remove-Item -Force
}
foreach ($unused in @('help', 'readmes')) {
  $path = Join-Path $target $unused
  if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
}
$embeddedMsi = Join-Path $target "LibreOffice_${Version}_Win_x86-64.msi"
if (Test-Path -LiteralPath $embeddedMsi) {
  Remove-Item -LiteralPath $embeddedMsi -Force
}

if (-not (Test-Path -LiteralPath $soffice)) {
  throw "Extraction finished but $soffice is missing"
}
$size = (Get-ChildItem -LiteralPath $target -Recurse -File |
  Measure-Object Length -Sum).Sum
Write-Output ("Bundled LibreOffice ready: {0:N1} MB at {1}" -f ($size / 1MB), $target)
