<#
.SYNOPSIS
  Builds a self-contained Windows folder: the desktop app, the API and Node.js.
.DESCRIPTION
  Everything stays on this computer: packages must already be installed
  ("npm ci" in backend, "flutter pub get" in app). The app starts the API
  itself and stops it on exit. No database, .env file or test is copied.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File scripts\package-windows.ps1
#>
param(
  # Skip "flutter build" and package the last release build.
  [switch]$NoBuild,
  [string]$Node = (Get-Command node.exe -ErrorAction Stop).Source
)
$ErrorActionPreference = 'Stop'

$root = Split-Path $PSScriptRoot -Parent
$backend = Join-Path $root 'backend'
$release = Join-Path $root 'app\build\windows\x64\runner\Release'
$out = Join-Path $root 'dist\GamingCenterPOS'

if (-not (Test-Path "$backend\node_modules\better-sqlite3\build\Release\better_sqlite3.node")) {
  throw 'Backend packages are missing. Run "npm ci" in the backend folder first.'
}
if (-not $NoBuild) {
  Push-Location (Join-Path $root 'app')
  try {
    flutter build windows --release
    if ($LASTEXITCODE -ne 0) { throw 'The Flutter build failed.' }
  } finally { Pop-Location }
}
if (-not (Test-Path "$release\gaming_center_pos.exe")) { throw 'There is no release build to package.' }

if (Test-Path $out) { Remove-Item $out -Recurse -Force }
New-Item -ItemType Directory -Force "$out\backend", "$out\node" | Out-Null

Copy-Item "$release\*" $out -Recurse
Copy-Item "$backend\src" "$out\backend\src" -Recurse
Copy-Item "$backend\package.json" "$out\backend"
Copy-Item "$backend\node_modules" "$out\backend\node_modules" -Recurse
# Only needed to compile the SQLite module, not to run it.
foreach ($name in 'deps', 'src', 'binding.gyp') {
  $path = "$out\backend\node_modules\better-sqlite3\$name"
  if (Test-Path $path) { Remove-Item $path -Recurse -Force }
}

# The native module only loads in the Node.js version it was installed for.
Copy-Item $Node "$out\node\node.exe"
& "$out\node\node.exe" -e "require(process.argv[1])(':memory:').close()" "$out\backend\node_modules\better-sqlite3"
if ($LASTEXITCODE -ne 0) { throw 'The packaged SQLite module does not load in the packaged Node.js.' }

$licence = Join-Path (Split-Path $Node -Parent) 'LICENSE'
if (Test-Path $licence) {
  Copy-Item $licence "$out\node\LICENSE"
} else {
  Write-Warning 'The Node.js licence file was not found. Add it as node\LICENSE before giving this folder to anyone.'
}

$size = (Get-ChildItem $out -Recurse -File | Measure-Object Length -Sum).Sum / 1MB
Write-Output ('Packaged to {0} ({1:N0} MB)' -f $out, $size)
