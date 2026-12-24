# Packs the Windows build of Alice as an installer and as a .zip that runs from
# any folder, into build\packaging. What the installer does is in
# windows\packaging\alice.iss.
#
#   flutter build windows --release
#   tool\make_windows_packages.ps1 [path to ISCC.exe]
#
# ISCC is the compiler of Inno Setup 6.3 or newer (https://jrsoftware.org/isinfo.php).
param([string]$Iscc = "${env:ProgramFiles(x86)}\Inno Setup 6\ISCC.exe")
$ErrorActionPreference = 'Stop'

$here = Split-Path $PSScriptRoot
$build = "$here\build\windows\x64\runner\Release"
if (-not (Test-Path "$build\alice.exe")) { throw 'Build the app first: flutter build windows --release' }
$found = Select-String -Path "$here\pubspec.yaml" -Pattern '^version: *([0-9.]+)\+'
if (-not $found) { throw 'No version in pubspec.yaml' }
$version = $found.Matches[0].Groups[1].Value

# Without these the app does not start on a Windows that never had them.
foreach ($library in 'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll') {
  if (-not (Test-Path "$build\$library")) { throw "$library is missing from the build" }
}

$out = "$here\build\packaging"
New-Item -ItemType Directory -Force $out | Out-Null
Remove-Item "$out\Alice-*-x64-setup.exe", "$out\Alice-*-x64.zip" -ErrorAction SilentlyContinue

# The .zip holds one folder, so that unpacking it does not scatter files.
$work = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
try {
  New-Item -ItemType Directory $work | Out-Null
  Copy-Item -Recurse $build "$work\Alice"
  Compress-Archive -Path "$work\Alice" -DestinationPath "$out\Alice-$version-x64.zip"
} finally {
  Remove-Item -Recurse -Force $work -ErrorAction SilentlyContinue
}

& $Iscc /Qp "/DVersion=$version" "$here\windows\packaging\alice.iss"
if ($LASTEXITCODE -ne 0) { throw 'The installer could not be made' }
Get-ChildItem $out -Filter "Alice-$version-x64*" | ForEach-Object FullName
