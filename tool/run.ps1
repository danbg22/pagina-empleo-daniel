$ErrorActionPreference = 'Stop'
Set-Location (Join-Path $PSScriptRoot '..')

$python = Join-Path (Get-Location) '.venv\Scripts\python.exe'
if (-not (Test-Path $python)) {
    $python = 'python'
    if (Get-Command py -ErrorAction SilentlyContinue) { $python = 'py' }
}
& $python -c 'import sys; sys.exit(sys.version_info < (3, 10))'
if ($LASTEXITCODE -ne 0) { throw 'Instala Python 3.10 o posterior o crea .venv.' }

$flutter = $env:CAMELLO_FLUTTER
if (-not $flutter) {
    $flutter = Join-Path $env:USERPROFILE '.cache\camello\flutter-3.47.7\bin\flutter.bat'
    if (-not (Test-Path $flutter)) {
        $flutter = Join-Path $env:USERPROFILE 'flutter\bin\flutter.bat'
        if (-not (Test-Path $flutter)) { $flutter = 'flutter' }
    }
}
& $flutter pub get --enforce-lockfile
$resolved = $LASTEXITCODE
# El IDE puede haber resuelto el archivo local con su propio SDK.
$ideFlutter = Join-Path $env:USERPROFILE 'flutter\bin\flutter.bat'
if ($resolved -eq 65 -and -not $env:CAMELLO_FLUTTER -and
    $flutter -ne $ideFlutter -and (Test-Path $ideFlutter)) {
    Write-Host 'Probando el Flutter local sin modificar pubspec.lock...'
    $flutter = $ideFlutter
    & $flutter pub get --enforce-lockfile
    $resolved = $LASTEXITCODE
}
if ($resolved -ne 0) { throw 'Revisa pubspec.lock y la version de Flutter indicada en CAMELLO_FLUTTER.' }
& $flutter build web --no-web-resources-cdn --csp --no-wasm-dry-run --no-pub
if ($LASTEXITCODE -ne 0) { throw 'No se pudo compilar Flutter Web.' }

& $python -m backend.start
exit $LASTEXITCODE
