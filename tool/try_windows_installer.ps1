# Installs Alice from its installer, opens two books with it the way Explorer
# does, checks that one Alice has taken both, and removes it again. The release
# workflow runs it. It uses the real library of whoever runs it, so it stops if
# there is one.
#
#   tool\try_windows_installer.ps1 build\packaging\Alice-<version>-x64-setup.exe
param([Parameter(Mandatory)][string]$Setup)
$ErrorActionPreference = 'Stop'

$library = "$env:LOCALAPPDATA\Alice"
$app = "$env:LOCALAPPDATA\Programs\Alice"
if ((Test-Path $library) -or (Test-Path $app)) { throw 'There is an Alice here already; this is for a clean Windows' }

function Wait-Until([string]$what, [scriptblock]$check) {
  for ($i = 0; $i -lt 60; $i++) {
    if (& $check) { Write-Output "ok: $what"; return }
    Start-Sleep -Seconds 1
  }
  throw "This did not happen within a minute: $what"
}

$run = Start-Process $Setup -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -Wait -PassThru
if ($run.ExitCode -ne 0) { throw "The installer ended with $($run.ExitCode)" }

foreach ($kind in 'epub', 'pdf') {
  $command = (Get-Item "HKCU:\Software\Classes\Alice.$kind\shell\open\command").GetValue('')
  if ($command -ne "`"$app\alice.exe`" `"%1`"") { throw "Alice opens .$kind files with: $command" }
}

# Enough of a PDF for the library to take it. The names are not plain ASCII, as
# many books' are not.
$books = Join-Path ([IO.Path]::GetTempPath()) 'alice books'
New-Item -ItemType Directory -Force $books | Out-Null
$first = "$books\D$([char]0xFC)nya.pdf"
$second = "$books\$([char]0x15E)iir.pdf"
[IO.File]::WriteAllText($first, "%PDF-1.4`nfirst")
[IO.File]::WriteAllText($second, "%PDF-1.4`nsecond")

Start-Process "$app\alice.exe" -ArgumentList "`"$first`""
Wait-Until 'the book Alice was started with is in the library' { @(Get-ChildItem "$library\books" -Filter *.pdf -ErrorAction SilentlyContinue).Count -eq 1 }
Start-Process "$app\alice.exe" -ArgumentList "`"$second`""
Wait-Until 'the book opened while Alice ran is in the library' { @(Get-ChildItem "$library\books" -Filter *.pdf).Count -eq 2 }
Wait-Until 'there is one Alice' { @(Get-Process alice -ErrorAction SilentlyContinue).Count -eq 1 }

Get-Process alice | Stop-Process -Force
Wait-Until 'Alice has ended' { @(Get-Process alice -ErrorAction SilentlyContinue).Count -eq 0 }
Start-Process "$app\unins000.exe" -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -Wait
Wait-Until 'Alice is removed' { -not (Test-Path "$app\alice.exe") }
if (-not (Test-Path "$library\books")) { throw 'Removing Alice took the library with it' }
Remove-Item -Recurse -Force $library, $books
