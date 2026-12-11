<#
.SYNOPSIS
  instalar.ps1 - Instalador único del kit Android USB Backup Optimizer en C:\AndroidUSBToolkit (Windows PowerShell 5.1+ / PowerShell 7)
.DESCRIPTION
  Autoría: Lázaro López Paz (con asistencia de IA)
  Licencia: MIT

  1. Crea C:\AndroidUSBToolkit\{Dispositivos, Dispositivos\_manifiestos, logs, kit} y copia el kit a C:\AndroidUSBToolkit\kit
     (y adb-rclone-sync.ps1 / instalar.ps1 a C:\AndroidUSBToolkit\). Idempotente: se puede repetir sin duplicar.
  2. Comprueba adb, rclone y el remoto rclone 'gdrive'.
  3. Con -RegisterTask: registra la tarea diaria 09:00 "AndroidUSBToolkit\adb-rclone-sync" que ejecuta
     adb-rclone-sync.ps1 -Mode incremental -Profile auto (pide la contraseña de Windows de forma interactiva).
  -DryRun: solo muestra lo que haría.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\instalar.ps1
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\instalar.ps1 -RegisterTask
#>
[CmdletBinding()]
param(
  [string]$Root = 'C:\AndroidUSBToolkit',
  [switch]$RegisterTask,
  [string]$TaskTime = '09:00',
  [string]$TaskName = 'AndroidUSBToolkit\adb-rclone-sync',
  [string]$RemoteName = 'gdrive',
  [switch]$DryRun
)

$ErrorActionPreference = 'Continue'
$IsWin = ($env:OS -eq 'Windows_NT')
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
function Get-AuboDataRoot {
  if ($env:AUBO_DATA_DIR) { return $env:AUBO_DATA_DIR }
  $h = if ($env:HOME) { $env:HOME } else { [System.IO.Path]::GetTempPath() }
  if ((Test-Path variable:IsMacOS) -and $IsMacOS) { return (Join-Path (Join-Path (Join-Path $h 'Library') 'Application Support') 'AndroidUSBToolkit') }
  $x = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { Join-Path (Join-Path $h '.local') 'share' }
  return (Join-Path $x 'AndroidUSBToolkit')
}
# BUG-12: en Linux/macOS la raíz por defecto es la carpeta de datos del usuario (nunca la carpeta del kit)
if (-not $IsWin -and $Root -like 'C:\*') { $Root = Get-AuboDataRoot }

function Write-Step([string]$Msg, [string]$Level = 'INFO') {
  Write-Output ("[{0}] [{1}] {2}" -f (Get-Date).ToString("yyyy-MM-dd HH:mm:ss zzz"), $Level, $Msg)
}

function Find-Tool([string]$Name) {
  $exe = $Name
  if ($env:OS -eq 'Windows_NT') { $exe = "$Name.exe" }
  $cmd = Get-Command $exe -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($cmd) { return $cmd.Source }
  $cands = @("C:\platform-tools\$exe", "C:\Platform Tools\$exe", "C:\Platform Tools\platform-tools\$exe", "C:\PlatformTools\$exe", "C:\PlatformTools\platform-tools\$exe", "C:\AndroidUSBToolkit\platform-tools\$exe", "C:\rclone\$exe")
  if ($env:LOCALAPPDATA) { $cands += (Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\$exe") }
  if ($env:USERPROFILE)  { $cands += (Join-Path $env:USERPROFILE "platform-tools\$exe") }
  foreach ($c in $cands) { if (Test-Path -LiteralPath $c) { return $c } }
  return $null
}

$Pend = New-Object System.Collections.Generic.List[string]
$ExitCode = 0

Write-Step "=== instalador · raíz: $Root ==="

# ---------- 1. estructura + kit (reutiliza -Setup de adb-rclone-sync.ps1) ----------
$main = Join-Path $ScriptDir 'adb-rclone-sync.ps1'
if (-not (Test-Path -LiteralPath $main)) { $main = Join-Path (Join-Path $Root 'kit') 'adb-rclone-sync.ps1' }
if (Test-Path -LiteralPath $main) {
  # -LogDir explícito: los logs del Setup van a <Root>/logs, nunca junto al script (BUG-12)
  $setupArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $main, '-Setup', '-Root', $Root, '-LogDir', (Join-Path $Root 'logs'), '-LocalRoot', (Join-Path $Root 'Dispositivos'))
  if ($DryRun) { $setupArgs += '-DryRun' }
  $psExe = (Get-Process -Id $PID).Path
  & $psExe @setupArgs | ForEach-Object { Write-Output $_ }
  if ($LASTEXITCODE -ne 0) { Write-Step "Setup devolvió código $LASTEXITCODE" 'ERROR'; $ExitCode = 2 }
} else {
  Write-Step "No encuentro adb-rclone-sync.ps1 junto al instalador." 'ERROR'
  $ExitCode = 2
}

# ---------- 2. comprobaciones ----------
Write-Step "--- Comprobaciones ---"
$adb = Find-Tool 'adb'
if ($adb) {
  $v = (& $adb version 2>$null | Select-Object -Skip 1 -First 1)
  Write-Step "adb: $adb ($v)"
  $devs = @(& $adb devices 2>$null | Select-Object -Skip 1 | Where-Object { "$_".Trim() })
  Write-Step ("adb devices: " + $(if ($devs.Count) { ($devs | ForEach-Object { "$_".Trim() }) -join ' | ' } else { 'ningún móvil detectado' }))
} else {
  Write-Step "adb: NO encontrado. Instalá Android SDK Platform-Tools (GUIA_VINCULACION.md)." 'AVISO'
  $Pend.Add("adb no instalado: PENDIENTE DE VERIFICACIÓN")
}

$rclone = Find-Tool 'rclone'
if ($rclone) {
  $rv = (& $rclone version 2>$null | Select-Object -First 1)
  Write-Step "rclone: $rclone ($rv)"
  $remotes = @(& $rclone listremotes 2>$null | ForEach-Object { "$_".Trim() })
  if ($remotes -contains "${RemoteName}:") {
    Write-Step "remoto rclone '${RemoteName}:' encontrado."
  } else {
    Write-Step "remoto rclone '${RemoteName}:' NO encontrado. Configuralo con: rclone config (ver GDRIVE_RCLONE.md)." 'AVISO'
    $Pend.Add("remoto rclone '$RemoteName' no configurado: PENDIENTE DE VERIFICACIÓN")
  }
} else {
  Write-Step "rclone: NO encontrado. Descargalo de https://rclone.org/downloads/" 'AVISO'
  $Pend.Add("rclone no instalado: PENDIENTE DE VERIFICACIÓN")
}

# ---------- 3. tarea programada (opcional) ----------
$target = Join-Path $Root 'adb-rclone-sync.ps1'
$taskCmd = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$target`" -Mode incremental -Profile auto"
if ($RegisterTask) {
  Write-Step "--- Tarea programada diaria $TaskTime ---"
  if (-not $IsWin) {
    Write-Step "No es Windows: no se registra la tarea. Comando previsto: schtasks /Create /TN `"$TaskName`" /SC DAILY /ST $TaskTime /RU <usuario> /RP * /TR `"$taskCmd`" /F" 'AVISO'
    $Pend.Add("tarea programada: solo Windows, PENDIENTE DE VERIFICACIÓN")
  } elseif ($DryRun) {
    Write-Step "(dry-run) se registraría: schtasks /Create /TN `"$TaskName`" /SC DAILY /ST $TaskTime /RU `"$env:USERDOMAIN\$env:USERNAME`" /RP * /TR `"$taskCmd`" /F"
  } else {
    # /RP * pide la contraseña de forma interactiva (no queda en el script). /RU + /RP = ejecutar aunque no haya sesión iniciada.
    & schtasks.exe /Create /TN $TaskName /SC DAILY /ST $TaskTime /RU "$env:USERDOMAIN\$env:USERNAME" /RP * /TR $taskCmd /F
    if ($LASTEXITCODE -eq 0) { Write-Step "Tarea '$TaskName' registrada (diaria $TaskTime)." }
    else { Write-Step "No se pudo registrar la tarea (código $LASTEXITCODE)." 'ERROR'; $ExitCode = 3 }
  }
} else {
  Write-Step "Tarea programada no solicitada (-RegisterTask para registrarla). Comando manual:"
  Write-Step "  schtasks /Create /TN `"$TaskName`" /SC DAILY /ST $TaskTime /RU `"%USERDOMAIN%\%USERNAME%`" /RP * /TR `"$taskCmd`" /F"
}

Write-Step "--- Resumen ---"
if ($Pend.Count) { foreach ($p in $Pend) { Write-Step "  - $p" 'PENDIENTE' } } else { Write-Step "  Sin pendientes de herramientas." }
Write-Step "=== instalador fin (código $ExitCode) ==="
exit $ExitCode
