<#
.SYNOPSIS
  verificar_entorno.ps1 - Diagnóstico de entorno USB/ADB (Windows PowerShell 5.1+ / PowerShell 7)
.DESCRIPTION
  Autoría: Lázaro López Paz (con asistencia de IA)
  Licencia: MIT
  Solo lectura: no modifica nada en el móvil ni en la PC (salvo el JSON de salida).
  Salida: estado_usb_<AAAAMMDD_HHMMSS>_<pid>.json (LLP JSON compacto: sin null, sin nombre del equipo)
  Carpeta por defecto: Windows = carpeta del script (como antes); Linux/macOS = carpeta de datos del usuario
  ($env:AUBO_DATA_DIR, ~/Library/Application Support/AndroidUSBToolkit o ~/.local/share/AndroidUSBToolkit) + estados.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\verificar_entorno.ps1
.EXAMPLE
  pwsh -File ./verificar_entorno.ps1 -Salida C:\AndroidUSBToolkit\estados
#>
[CmdletBinding()]
param(
  [string]$Salida = "",
  [string]$Remoto = ""
)

$ErrorActionPreference = 'Continue'
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
function Get-AuboDataRoot {
  if ($env:OS -eq 'Windows_NT') { return 'C:\AndroidUSBToolkit' }
  if ($env:AUBO_DATA_DIR) { return $env:AUBO_DATA_DIR }
  $h = if ($env:HOME) { $env:HOME } else { [System.IO.Path]::GetTempPath() }
  if ((Test-Path variable:IsMacOS) -and $IsMacOS) { return (Join-Path (Join-Path (Join-Path $h 'Library') 'Application Support') 'AndroidUSBToolkit') }
  $x = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { Join-Path (Join-Path $h '.local') 'share' }
  return (Join-Path $x 'AndroidUSBToolkit')
}
if (-not $Salida) {
  # BUG-12: en Linux/macOS nunca se escribe dentro de la carpeta del kit
  if ($env:OS -eq 'Windows_NT') { $Salida = $ScriptDir } else { $Salida = Join-Path (Get-AuboDataRoot) 'estados' }
}
if (-not (Test-Path -LiteralPath $Salida)) { New-Item -ItemType Directory -Path $Salida -Force | Out-Null }

$now = Get-Date
$TsFile = $now.ToString('yyyyMMdd_HHmmss') + '_' + $PID
$TsIso = $now.ToString("yyyy-MM-ddTHH:mm:sszzz")

$Pend = New-Object System.Collections.Generic.List[string]

function Find-Tool([string]$Name) {
  $exe = $Name
  if ($env:OS -eq 'Windows_NT') { $exe = "$Name.exe" }
  $cmd = Get-Command $exe -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($cmd) { return $cmd.Source }
  $cands = @()
  if ($env:LOCALAPPDATA) { $cands += (Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\$exe") }
  if ($env:USERPROFILE)  { $cands += (Join-Path $env:USERPROFILE "platform-tools\$exe") }
  if ($env:HOME) {
    $cands += (Join-Path $env:HOME "Library/Android/sdk/platform-tools/$exe")
    $cands += (Join-Path $env:HOME "Android/Sdk/platform-tools/$exe")
    $cands += (Join-Path $env:HOME "platform-tools/$exe")
  }
  $cands += "C:\platform-tools\$exe", "C:\Platform Tools\$exe", "C:\Platform Tools\platform-tools\$exe", "C:\PlatformTools\$exe", "C:\PlatformTools\platform-tools\$exe"
  foreach ($c in $cands) { if (Test-Path -LiteralPath $c) { return $c } }
  return $null
}

function Invoke-Tool([string]$Tool, [string[]]$ToolArgs) {
  # Devuelve stdout como texto (une stderr aparte, lo descarta)
  $out = & $Tool @ToolArgs 2>$null
  if ($null -eq $out) { return "" }
  return (($out | ForEach-Object { "$_" }) -join "`n")
}

# ---------- host ----------
$IsWin = ($env:OS -eq 'Windows_NT')
$OsLabel = 'desconocido'; $OsVer = ''
try {
  if ($PSVersionTable.PSVersion.Major -ge 6) {
    if ($IsWindows) { $OsLabel = 'Windows' } elseif ($IsMacOS) { $OsLabel = 'macOS' } elseif ($IsLinux) { $OsLabel = 'Linux' }
  } elseif ($IsWin) { $OsLabel = 'Windows' }
  $OsVer = [System.Environment]::OSVersion.VersionString
} catch { }
# Privacidad (BUG-11): el nombre del equipo no se escribe en el JSON ni en la salida.

# ---------- adb / fastboot ----------
$AdbPath = Find-Tool 'adb'
$FbPath = Find-Tool 'fastboot'
$AdbVer = ''; $FbVer = ''
if ($AdbPath) {
  $v = Invoke-Tool $AdbPath @('version')
  $m = [regex]::Match($v, '(?m)^Version\s+(\S+)')
  if ($m.Success) { $AdbVer = $m.Groups[1].Value }
} else {
  $Pend.Add("adb no encontrado: instalá Android SDK Platform-Tools (ver GUIA_VINCULACION.md)")
}
if ($FbPath) {
  $v = Invoke-Tool $FbPath @('--version')
  $m = [regex]::Match($v, 'fastboot version\s+(\S+)')
  if ($m.Success) { $FbVer = $m.Groups[1].Value }
} else {
  $Pend.Add("fastboot no encontrado (no es necesario para backup por ADB)")
}

# ---------- dispositivos ----------
$Devices = New-Object System.Collections.Generic.List[object]
$NDev = 0; $NAuth = 0
# Escala LLP: E0 sin adb · E1 solo entorno · E2 adb simulado · E4 una ejecución con móvil real (E5/E6: replicación sostenida)
$DevEvid = 'E4'
if ($AdbPath -and ((Invoke-Tool $AdbPath @('version')) -match '(?i)mock')) { $DevEvid = 'E2' }
if ($AdbPath) {
  $list = Invoke-Tool $AdbPath @('devices', '-l')
  foreach ($line in ($list -split "`n")) {
    $line = $line.Trim()
    if (-not $line) { continue }
    if ($line -like 'List of devices*' -or $line -like '*daemon*') { continue }
    $parts = $line -split '\s+'
    if ($parts.Count -lt 2) { continue }
    $serial = $parts[0]; $state = $parts[1]
    $NDev++
    $usb = ''
    foreach ($p in $parts) { if ($p -like 'usb:*') { $usb = $p } }

    $model = ''; $android = ''; $hyperos = ''; $batt = ''; $stTotal = ''; $stFree = ''; $ev = 'E1'
    if ($state -eq 'device') {
      $NAuth++
      $model   = (Invoke-Tool $AdbPath @('-s', $serial, 'shell', 'getprop', 'ro.product.model')).Trim()
      $android = (Invoke-Tool $AdbPath @('-s', $serial, 'shell', 'getprop', 'ro.build.version.release')).Trim()
      $hyperos = (Invoke-Tool $AdbPath @('-s', $serial, 'shell', 'getprop', 'ro.mi.os.version.name')).Trim()
      $b = Invoke-Tool $AdbPath @('-s', $serial, 'shell', 'dumpsys', 'battery')
      $m = [regex]::Match($b, '(?m)^\s*level:\s*(\d+)')
      if ($m.Success) { $batt = [int64]$m.Groups[1].Value }
      $df = Invoke-Tool $AdbPath @('-s', $serial, 'shell', 'df', '-k', '/sdcard')
      foreach ($dl in ($df -split "`n")) {
        $f = $dl.Trim() -split '\s+'
        if ($f.Count -ge 4 -and $f[1] -match '^\d+$' -and $f[3] -match '^\d+$') {
          $stTotal = [int64]$f[1] * 1024
          $stFree  = [int64]$f[3] * 1024
          break
        }
      }
      $ev = $DevEvid
    } else {
      switch ($state) {
        'unauthorized' { $Pend.Add("Dispositivo $serial sin autorizar: aceptá el aviso RSA 'Permitir depuración USB' en el móvil") }
        'offline'      { $Pend.Add("Dispositivo $serial offline: reconectá el cable USB-C") }
        default        { $Pend.Add("Dispositivo $serial en estado '$state'") }
      }
    }
    $Devices.Add([ordered]@{
      serial = $serial; estado = $state; conexion = $usb; modelo = $model; android = $android; hyperos = $hyperos
      bateria_pct = $batt; almacenamiento_total_bytes = $stTotal; almacenamiento_libre_bytes = $stFree; evidencia = $ev
    })
  }
  if ($NDev -eq 0) { $Pend.Add("adb no ve ningún dispositivo: revisá cable de datos USB-C, Depuración USB, driver y modo USB") }
}

# ---------- adbtop (v3.1, opcional; solo se detecta, no se ejecuta) ----------
$AdbtopCmd = Get-Command adbtop -ErrorAction SilentlyContinue | Select-Object -First 1
$AdbtopPath = if ($AdbtopCmd) { [string]$AdbtopCmd.Source } else { '' }
$AdbtopHint = if ($AdbtopPath) { '' } else { 'adbtop (opcional, diagnóstico avanzado): macOS brew install aabolfazl/tap/adbtop; Linux/macOS script oficial de releases; cargo install adbtop; Arch pacman -S adbtop' }

# ---------- rclone (BUG-08) ----------
if (-not $Remoto) {
  $cfgP = Join-Path $ScriptDir 'config_sync.json'
  if (Test-Path -LiteralPath $cfgP) {
    try { $r0 = [string](Get-Content -LiteralPath $cfgP -Raw -Encoding UTF8 | ConvertFrom-Json).rclone.remoto; if ($r0 -and $r0 -ne 'NOMBRE_REMOTO') { $Remoto = $r0 } } catch { }
  }
}
if (-not $Remoto) { $Remoto = 'gdrive' }
$RcPath = Find-Tool 'rclone'; $RcVer = ''; $RcRemotes = @(); $RcOk = $false
if ($RcPath) {
  $RcVer = ((Invoke-Tool $RcPath @('version')) -split "`n")[0].Trim()
  $RcRemotes = @((Invoke-Tool $RcPath @('listremotes')) -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
  $RcOk = ($RcRemotes -contains "${Remoto}:")
  if (-not $RcOk) { $Pend.Add("rclone: el remoto '$Remoto' no está configurado (rclone config, ver GDRIVE_RCLONE.md): PENDIENTE DE VERIFICACIÓN") }
} else {
  $Pend.Add("rclone no encontrado (solo necesario para subir a la nube, ver GDRIVE_RCLONE.md)")
}

# ---------- MTP ----------
$MtpTools = New-Object System.Collections.Generic.List[string]
$MtpNote = ''
if ($OsLabel -eq 'Windows') {
  $MtpNote = 'Windows: MTP integrado (el móvil aparece en el Explorador de archivos como dispositivo portátil si está en modo Transferencia de archivos).'
  $MtpTools.Add('windows-mtp-integrado')
} elseif ($OsLabel -eq 'macOS') {
  $MtpNote = 'macOS: MTP no es nativo; usar OpenMTP (https://openmtp.ganeshrvel.com/). Disponibilidad de Android File Transfer: PENDIENTE DE VERIFICACIÓN. ADB no requiere MTP.'
  if (Test-Path '/Applications/OpenMTP.app') { $MtpTools.Add('OpenMTP') }
  if (Test-Path '/Applications/Android File Transfer.app') { $MtpTools.Add('Android File Transfer') }
} else {
  foreach ($t in @('jmtpfs', 'go-mtpfs', 'gio', 'gvfs-mount', 'simple-mtpfs')) {
    if (Get-Command $t -ErrorAction SilentlyContinue) { $MtpTools.Add($t) }
  }
  $MtpNote = 'Linux: MTP vía jmtpfs/go-mtpfs o gvfs (explorador de archivos). ADB no requiere MTP.'
}

# ---------- evidencia ----------
if ($NAuth -gt 0) { $Evid = $DevEvid } elseif ($AdbPath) { $Evid = 'E1' } else { $Evid = 'E0' }
$Pend.Add("Compatibilidad con esta PC y este sistema operativo: PENDIENTE DE VERIFICACIÓN hasta ejecutar el kit aquí")

# ---------- JSON ----------
$state = [ordered]@{
  tipo = 'usb-state'
  v = '1.0'
  ts = $TsIso
  autoria = 'Autoría: Lázaro López Paz (con asistencia de IA)'
  host = [ordered]@{ nombre = ''; so = $OsLabel; version_so = $OsVer; shell = "PowerShell $($PSVersionTable.PSVersion)" }
  adb = [ordered]@{ presente = [bool]$AdbPath; ruta = [string]$AdbPath; version = $AdbVer }
  fastboot = [ordered]@{ presente = [bool]$FbPath; ruta = [string]$FbPath; version = $FbVer }
  adbtop = [ordered]@{ disponible = [bool]$AdbtopPath; ruta = $AdbtopPath; sugerencia = $AdbtopHint }
  rclone = [ordered]@{ presente = [bool]$RcPath; ruta = [string]$RcPath; version = $RcVer; remoto_esperado = $Remoto; remoto_configurado = [bool]$RcOk; remotos = @($RcRemotes) }
  mtp = [ordered]@{ herramientas = @($MtpTools.ToArray()); nota = $MtpNote }
  devices = @($Devices.ToArray())
  resumen = [ordered]@{ dispositivos_detectados = $NDev; dispositivos_autorizados = $NAuth }
  evidencia = $Evid
  pendiente = @($Pend.ToArray())
}
$json = $state | ConvertTo-Json -Depth 8 -Compress
$OutFile = Join-Path $Salida "estado_usb_$TsFile.json"
[System.IO.File]::WriteAllText($OutFile, $json + "`n", (New-Object System.Text.UTF8Encoding($false)))

# ---------- resumen humano ----------
Write-Output "== USB · estado del entorno =="
Write-Output "Host: $OsLabel $OsVer"
Write-Output ("rclone: " + $(if ($RcPath) { $RcPath } else { 'NO ENCONTRADO' }) + " · remoto '$Remoto': " + $(if ($RcOk) { 'configurado' } else { 'NO configurado' }))
Write-Output ("adb: " + $(if ($AdbPath) { "$AdbPath $(if ($AdbVer) { "(v$AdbVer)" })" } else { 'NO ENCONTRADO' }))
Write-Output ("fastboot: " + $(if ($FbPath) { "$FbPath $(if ($FbVer) { "(v$FbVer)" })" } else { 'NO ENCONTRADO' }))
Write-Output "Dispositivos: $NDev detectados, $NAuth autorizados"
foreach ($d in $Devices) { Write-Output ("  " + ($d | ConvertTo-Json -Compress -Depth 4)) }
Write-Output ("MTP: " + $(if ($MtpTools.Count) { $MtpTools -join ', ' } else { 'ninguna detectada' }) + " - $MtpNote")
Write-Output "Evidencia: $Evid"
if ($Pend.Count) { Write-Output "Pendiente:"; foreach ($p in $Pend) { Write-Output "  - $p" } }
Write-Output "JSON: $OutFile"
