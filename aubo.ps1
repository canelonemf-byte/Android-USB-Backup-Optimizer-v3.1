<#
.SYNOPSIS
  aubo.ps1 - Envoltorio Windows/PowerShell (5.1+ / 7) del núcleo multiplataforma aubo_core (Python 3.10+).
.DESCRIPTION
  Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
  Por defecto SIMULACIÓN; las copias reales exigen --confirmar. Pasa todos los argumentos a 'python -m aubo_core.cli'.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\aubo.ps1 dispositivos
#>
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
$py = $null
foreach ($c in @('python3', 'python', 'py')) { $cmd = Get-Command $c -ErrorAction SilentlyContinue | Select-Object -First 1; if ($cmd) { $py = $cmd.Source; break } }
if (-not $py) { Write-Output "Se necesita Python 3.10+ para aubo_core (https://www.python.org/downloads/)."; exit 1 }
# Sin cambiar de carpeta: las rutas relativas se resuelven donde se ejecuta (nunca dentro del kit)
$sepP = [string][System.IO.Path]::PathSeparator
$oldPp = $env:PYTHONPATH
$env:PYTHONPATH = if ($oldPp) { $ScriptDir + $sepP + $oldPp } else { $ScriptDir }
try { & $py -m aubo_core.cli @args; $code = $LASTEXITCODE } finally { $env:PYTHONPATH = $oldPp }
exit $code
