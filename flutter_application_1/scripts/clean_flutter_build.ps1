# Limpieza profunda: Gradle + build + .dart_tool (hooks sqlite3, caché de análisis).
# Corrige a menudo:
#   - PathExistsException en flutter_assets (logo.png)
#   - "Flutter failed to write ... hooks_runner\sqlite3\...\stdout.txt"
#
# Uso (PowerShell, desde flutter_application_1):
#   .\scripts\clean_flutter_build.ps1
#   flutter pub get
#   flutter run

$ErrorActionPreference = "SilentlyContinue"
$root = Split-Path -Parent $PSScriptRoot
Set-Location $root

function Clear-ReadOnlyRecursively {
  param([string]$Path)
  if (-not (Test-Path $Path)) { return }
  Get-ChildItem -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue |
    ForEach-Object { $_.Attributes = [System.IO.FileAttributes]::Normal }
}

function Remove-ProjectTree {
  param([string]$RelPath, [string]$Label)
  $full = Join-Path $root $RelPath
  if (-not (Test-Path $full)) { return $true }
  Write-Host "Eliminando $Label ..." -ForegroundColor Cyan
  Clear-ReadOnlyRecursively $full
  Remove-Item -LiteralPath $full -Recurse -Force -ErrorAction SilentlyContinue
  if (Test-Path $full) {
    Write-Host "No se pudo borrar $RelPath (archivo en uso). Cierra Cursor, Android Studio, emulador y antivirus; reintenta." -ForegroundColor Yellow
    return $false
  }
  return $true
}

Write-Host "Gradle: deteniendo daemons..." -ForegroundColor Cyan
Push-Location "$root\android"
& .\gradlew.bat --stop
Pop-Location

if (-not (Remove-ProjectTree "build" "build\")) { exit 1 }
if (-not (Remove-ProjectTree ".dart_tool" ".dart_tool\")) { exit 1 }

Write-Host "Listo. Ejecuta: flutter pub get" -ForegroundColor Green
Write-Host "          luego: flutter run" -ForegroundColor Green
exit 0
