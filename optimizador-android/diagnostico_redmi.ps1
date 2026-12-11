<#
.SYNOPSIS
  diagnostico_redmi.ps1 - Diagnóstico SOLO LECTURA de un móvil Android por ADB (Xiaomi/HyperOS, Samsung/One UI, Pixel, genérico) (Windows PowerShell 5.1+ / PowerShell 7)
.DESCRIPTION
  Autoría: Lázaro López Paz (con asistencia de IA)
  Licencia: MIT
  No cambia nada en el móvil: solo ejecuta comandos de consulta (getprop, dumpsys, pm list, settings get, df, du, top).
  Salida: diagnostico_<serial>_<AAAAMMDD_HHMMSS>_<pid>.json (formato JSON) + archivos crudos en una subcarpeta.
  v3.1 · WiFi ADB: -Wifi [-WifiIp <IPv4|host>] [-WifiPuerto 5555] [-WifiSinTcpip] o -PerfilTransporte wireless
  (IP por defecto: "wifi_ip"/"wifi_puerto" de ../config_sync.json). Ejecuta 'adb tcpip' + 'adb connect' (cambia solo el
  modo de adbd hasta reiniciar, no datos). -DryRun: solo informa esos comandos (el diagnóstico sigue siendo de lectura).
  Bluetooth NO sirve para ADB. v3.1 · -Adbtop [-AdbtopPaquete com.app]: informe opcional con adbtop si está instalado.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\diagnostico_redmi.ps1
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\diagnostico_redmi.ps1 -Serial ABC123 -Salida C:\AndroidUSBToolkit\diagnosticos
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\diagnostico_redmi.ps1 -Wifi -WifiIp 192.0.2.10 -Adbtop
#>
[CmdletBinding()]
param(
  [string]$Serial = "",
  [string]$Salida = "C:\AndroidUSBToolkit\diagnosticos",
  [int]$TopN = 15,
  [switch]$Wifi,
  [string]$WifiIp = "",
  [string]$WifiPuerto = "",
  [string]$PerfilTransporte = "",
  [switch]$WifiSinTcpip,
  [switch]$DryRun,
  [switch]$Adbtop,
  [string]$AdbtopPaquete = ""
)

$ErrorActionPreference = 'Continue'
$KitDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
. (Join-Path $KitDir 'redmi_comun.ps1')
$Salida = Resolve-ToolkitPath $Salida 'diagnosticos' $KitDir
if (-not (Test-Path -LiteralPath $Salida)) { New-Item -ItemType Directory -Path $Salida -Force | Out-Null }

$Adb = Find-Adb
if (-not $Adb) { Write-Output "adb no encontrado. Instalá Android SDK Platform-Tools (ver ../GUIA_VINCULACION.md)."; exit 1 }
# ---------- transporte (v3.1): usb | wireless ----------
$wcfg = Get-AuboWifiConfig $KitDir
if (-not $PerfilTransporte) { $PerfilTransporte = $wcfg.perfil_transporte }
if ($Wifi) { $PerfilTransporte = 'wireless' }
if (@('usb', 'wireless') -notcontains $PerfilTransporte) { Write-Output "perfil_transporte no válido: $PerfilTransporte (usb|wireless)"; exit 2 }
$Transporte = [ordered]@{ perfil = $PerfilTransporte; objetivo = ''; comandos = @(); ejecutado = $false; conectado = $false; resultado = ''; error = '' }
if ($PerfilTransporte -eq 'wireless') {
  if (-not $WifiIp) { $WifiIp = $wcfg.wifi_ip }
  if (-not $WifiPuerto) { $WifiPuerto = $wcfg.wifi_puerto }
  if (-not (Test-AuboWifiHost $WifiIp)) { Write-Output "IP/host WiFi no válido o vacío (-WifiIp IPv4 o nombre de host, o wifi_ip en config_sync.json)"; exit 2 }
  if (-not (Test-AuboWifiPort $WifiPuerto)) { Write-Output "Puerto WiFi no válido (1-65535)"; exit 2 }
  $esMock = (((Invoke-AdbRaw $Adb @('version')).Out) -match '(?i)mock')
  $Transporte = Invoke-AuboWifiConnect $Adb $WifiIp $WifiPuerto $Serial ([bool]$DryRun) ([bool]$WifiSinTcpip) $esMock
  foreach ($c in $Transporte.comandos) { Write-Output ($(if ($DryRun) { "(dry-run) WiFi: se ejecutaría: $c" } else { "WiFi: $c" })) }
  if ($Transporte.error) { Write-Output "WiFi AVISO: $($Transporte.error)" }
  $Serial = $Transporte.objetivo
}
$Serial = Select-Serial $Adb $Serial
if (-not $Serial) { exit 1 }

$Ts = Get-TsFile
$SafeSerial = ConvertTo-SafeName $Serial
$RawDir = Join-Path $Salida ("diagnostico_" + $SafeSerial + "_" + $Ts + "_crudo")
New-Item -ItemType Directory -Path $RawDir -Force | Out-Null
$Pend = New-Object System.Collections.Generic.List[string]

function Get-Shell([string]$Cmd, [string]$RawName = "") {
  $r = Invoke-AdbShell $Adb $Serial $Cmd
  if ($RawName) { Write-TextFile (Join-Path $RawDir $RawName) ($r.Out + $(if ($r.Err) { "`n[stderr]`n" + $r.Err } else { "" })) }
  return $r
}
function Get-Prop([string]$Name) { return ((Get-Shell "getprop $Name").Out).Trim() }

# ---------- dispositivo ----------
$dev = [ordered]@{
  serial = $Serial
  fabricante = Get-Prop 'ro.product.manufacturer'
  marca = Get-Prop 'ro.product.brand'
  modelo = Get-Prop 'ro.product.model'
  nombre_dispositivo = Get-Prop 'ro.product.device'
  android = Get-Prop 'ro.build.version.release'
  sdk = Get-Prop 'ro.build.version.sdk'
  hyperos = Get-Prop 'ro.mi.os.version.name'
  hyperos_incremental = Get-Prop 'ro.mi.os.version.incremental'
  miui = Get-Prop 'ro.miui.ui.version.name'
  build = Get-Prop 'ro.build.version.incremental'
  region = Get-Prop 'ro.miui.build.region'
  parche_seguridad = Get-Prop 'ro.build.version.security_patch'
  oneui = Get-Prop 'ro.build.version.oneui'
  build_flavor = Get-Prop 'ro.build.flavor'
}
# OEM/ROM (BUG-10): perfil detectado por getprop (reglas de ../aubo_core/profiles/oem_profiles.json)
$propsOem = @{}
foreach ($k in @('ro.product.manufacturer', 'ro.mi.os.version.name', 'ro.miui.ui.version.name', 'ro.build.version.oneui')) {
  $propsOem[$k] = switch ($k) { 'ro.product.manufacturer' { $dev.fabricante } 'ro.mi.os.version.name' { $dev.hyperos } 'ro.miui.ui.version.name' { $dev.miui } default { $dev.oneui } }
}
$dev['perfil_oem'] = Get-OemProfile $propsOem

# ---------- batería ----------
$bat = (Get-Shell 'dumpsys battery' 'dumpsys_battery.txt').Out
function Get-BatField([string]$Name) {
  $m = [regex]::Match($bat, '(?m)^\s*' + [regex]::Escape($Name) + ':\s*(.+)$')
  if ($m.Success) { return $m.Groups[1].Value.Trim() }
  return $null
}
$bstats = (Get-Shell 'dumpsys batterystats' 'dumpsys_batterystats.txt').Out
$bsLines = @($bstats -split "`n")
$bsSummary = @()
$inSummary = $false
foreach ($l in $bsLines) {
  if ($l -match '^\s*(Statistics since last charge|Discharge step durations)') { $inSummary = $true }
  if ($inSummary) { $bsSummary += $l.TrimEnd(); if ($bsSummary.Count -ge 25) { break } }
}
if ($bsSummary.Count -eq 0) { $bsSummary = @($bsLines | Select-Object -First 15 | ForEach-Object { $_.TrimEnd() }) }
$bateria = [ordered]@{
  nivel_pct = Get-BatField 'level'
  estado = Get-BatField 'status'
  salud = Get-BatField 'health'
  temperatura_decimas_c = Get-BatField 'temperature'
  cargando_ac = Get-BatField 'AC powered'
  cargando_usb = Get-BatField 'USB powered'
  batterystats_resumen = $bsSummary
}

# ---------- almacenamiento ----------
$df = (Get-Shell 'df -k /sdcard /data' 'df.txt').Out
$dfRows = @()
foreach ($l in ($df -split "`n" | Select-Object -Skip 1)) {
  $f = $l.Trim() -split '\s+'
  if ($f.Count -ge 6 -and $f[1] -match '^\d+$') {
    $dfRows += [ordered]@{ sistema_archivos = $f[0]; total_kb = [int64]$f[1]; usado_kb = [int64]$f[2]; libre_kb = [int64]$f[3]; uso_pct = $f[4]; montado_en = $f[5] }
  }
}
# -L: /sdcard es un enlace simbólico; sin -L, du solo informa el propio enlace (p. ej. 4 KB) y no las carpetas.
$du = (Get-Shell 'du -L -d 1 -k /sdcard 2>/dev/null' 'du_sdcard.txt').Out
$duRows = @()
foreach ($l in ($du -split "`n")) {
  $m = [regex]::Match($l, '^\s*(\d+)\s+(.+)$')
  if ($m.Success) { $duRows += [ordered]@{ kb = [int64]$m.Groups[1].Value; ruta = $m.Groups[2].Value.Trim() } }
}
$duRows = @($duRows | Sort-Object { $_.kb } -Descending | Select-Object -First $TopN)
$almacenamiento = [ordered]@{ df = $dfRows; sdcard_top_directorios = $duRows }

# ---------- memoria / CPU ----------
$mem = (Get-Shell 'dumpsys meminfo' 'dumpsys_meminfo.txt').Out
$memLines = @($mem -split "`n")
$memTop = @()
$inPss = $false
foreach ($l in $memLines) {
  if ($l -match 'Total PSS by process') { $inPss = $true; continue }
  if ($inPss) {
    if ($l.Trim() -eq '' -or $l -match 'Total PSS by OOM') { if ($memTop.Count -gt 0) { break } else { continue } }
    $memTop += $l.Trim()
    if ($memTop.Count -ge $TopN) { break }
  }
}
$memTotal = @($memLines | Where-Object { $_ -match '^\s*(Total RAM|Free RAM|Used RAM|Lost RAM|ZRAM)' } | ForEach-Object { $_.Trim() })
$top = (Get-Shell 'top -b -n 1' 'top.txt').Out
$cpuTop = @()
$seenHeader = $false
foreach ($l in ($top -split "`n")) {
  if ($l -match 'PID' -and $l -match 'CPU') { $seenHeader = $true; continue }
  if ($seenHeader -and $l.Trim()) { $cpuTop += $l.Trim(); if ($cpuTop.Count -ge $TopN) { break } }
}
$rendimiento = [ordered]@{ meminfo_total = $memTotal; meminfo_top_pss = $memTop; cpu_top = $cpuTop }

# ---------- paquetes ----------
function Parse-Pkgs([string]$Text) {
  return @($Text -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -like 'package:*' } | ForEach-Object { ($_ -replace '^package:', '') -replace '=.*$', '' } | Sort-Object -Unique)
}
# @(...) evita que una lista vacía se convierta en null (BUG-09)
$pkgUser = @(Parse-Pkgs (Get-Shell 'pm list packages -3' 'pm_list_usuario.txt').Out)
$pkgSystem = @(Parse-Pkgs (Get-Shell 'pm list packages -s' 'pm_list_sistema.txt').Out)
$pkgDisabled = @(Parse-Pkgs (Get-Shell 'pm list packages -d' 'pm_list_deshabilitados.txt').Out)
$pkgAllU = @(Parse-Pkgs (Get-Shell 'pm list packages -u' 'pm_list_todos_incl_desinstalados.txt').Out)
$installed = @($pkgUser + $pkgSystem | Sort-Object -Unique)
$uninstalledForUser = @($pkgAllU | Where-Object { $installed -notcontains $_ })
$paquetes = [ordered]@{
  usuario_total = $pkgUser.Count
  sistema_total = $pkgSystem.Count
  deshabilitados_total = $pkgDisabled.Count
  desinstalados_para_usuario_total = $uninstalledForUser.Count
  usuario = $pkgUser
  sistema = $pkgSystem
  deshabilitados = $pkgDisabled
  desinstalados_para_usuario = $uninstalledForUser
}

# ---------- animaciones ----------
$anim = [ordered]@{}
foreach ($k in @('window_animation_scale', 'transition_animation_scale', 'animator_duration_scale')) {
  $anim[$k] = ((Get-Shell "settings get global $k").Out).Trim()
}

# ---------- permisos sensibles (appops) por app ----------
$pkgsDump = (Get-Shell 'dumpsys package packages' 'dumpsys_package_packages.txt').Out
$permMap = @{}   # pkg -> list of granted dangerous perms
$current = $null
$danger = @('ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION', 'ACCESS_BACKGROUND_LOCATION', 'CAMERA', 'RECORD_AUDIO', 'READ_CONTACTS', 'READ_SMS', 'READ_CALL_LOG', 'READ_PHONE_STATE')
foreach ($l in ($pkgsDump -split "`n")) {
  $m = [regex]::Match($l, '^\s*Package \[([^\]]+)\]')
  if ($m.Success) { $current = $m.Groups[1].Value; continue }
  if ($current) {
    $pm = [regex]::Match($l, 'android\.permission\.([A-Z_]+):\s*granted=true')
    if ($pm.Success -and ($danger -contains $pm.Groups[1].Value)) {
      if (-not $permMap.ContainsKey($current)) { $permMap[$current] = New-Object System.Collections.Generic.List[string] }
      if (-not $permMap[$current].Contains($pm.Groups[1].Value)) { $permMap[$current].Add($pm.Groups[1].Value) }
    }
  }
}
$permRows = @()
foreach ($k in ($permMap.Keys | Sort-Object)) {
  $permRows += [ordered]@{ paquete = $k; tipo = $(if ($pkgSystem -contains $k) { 'sistema' } else { 'usuario' }); permisos_concedidos = @($permMap[$k]) }
}
if ($permRows.Count -eq 0) { $Pend.Add("No se pudieron extraer permisos concedidos de 'dumpsys package packages' (formato distinto): revisar archivo crudo") }

# ---------- seguridad ----------
$seg = [ordered]@{
  parche_seguridad = $dev.parche_seguridad
  cifrado_estado = Get-Prop 'ro.crypto.state'
  cifrado_tipo = Get-Prop 'ro.crypto.type'
  depuracion_usb = ((Get-Shell 'settings get global adb_enabled').Out).Trim()
  origenes_desconocidos_global = ((Get-Shell 'settings get secure install_non_market_apps').Out).Trim()
  verificado_arranque = Get-Prop 'ro.boot.verifiedbootstate'
  bootloader_flash_locked = Get-Prop 'ro.boot.flash.locked'
}
if ($dev.perfil_oem -eq 'xiaomi_hyperos') {
  $Pend.Add("Versión exacta de HyperOS/Android y parche de seguridad del móvil: confirmar con este diagnóstico en el móvil real (PENDIENTE DE VERIFICACIÓN)")
} else {
  $Pend.Add("Perfil OEM '$($dev.perfil_oem)' ($($dev.fabricante)): reglas y lista NO TOCAR de este fabricante PENDIENTE DE VERIFICACIÓN en hardware real")
}
$Evid = Get-EvidenceCode $Adb $true
$AdbtopInfo = [ordered]@{ solicitado = [bool]$Adbtop }
if ($Adbtop) {
  $AdbtopInfo = Get-AdbtopReport $Serial ([bool]$DryRun) $AdbtopPaquete
  $AdbtopInfo['solicitado'] = $true
  if (-not $AdbtopInfo.disponible) { $Pend.Add("adbtop no instalado (opcional): " + $AdbtopInfo.sugerencia) }
}

$out = [ordered]@{
  tipo = 'redmi-diagnostico'
  v = '3.1'
  ts = Get-NowIso
  autoria = 'Autoría: Lázaro López Paz (con asistencia de IA)'
  solo_lectura = $true
  transporte = $Transporte
  adbtop = $AdbtopInfo
  dispositivo = $dev
  bateria = $bateria
  almacenamiento = $almacenamiento
  rendimiento = $rendimiento
  paquetes = $paquetes
  animaciones = $anim
  permisos_sensibles = $permRows
  seguridad = $seg
  crudos = $RawDir
  evidencia = $Evid
  evidencia_nota = 'E4 = una ejecución con móvil real por ADB; E2 = adb simulado (mock). E5/E6 solo tras replicación/validación sostenida.'
  pendiente = @($Pend)
}
$jsonPath = Join-Path $Salida ("diagnostico_" + $SafeSerial + "_" + $Ts + ".json")
Write-JsonFile $jsonPath $out

Write-Output "== diagnóstico Android (solo lectura) =="
Write-Output ("Móvil: {0} ({1}) perfil {2} Android {3} HyperOS {4} parche {5}" -f $dev.modelo, $Serial, $dev.perfil_oem, $dev.android, $dev.hyperos, $dev.parche_seguridad)
Write-Output ("Batería: {0}% · Cifrado: {1}/{2} · Depuración USB: {3}" -f $bateria.nivel_pct, $seg.cifrado_estado, $seg.cifrado_tipo, $seg.depuracion_usb)
Write-Output ("Paquetes: usuario={0} sistema={1} deshabilitados={2} desinstalados_para_usuario={3}" -f $pkgUser.Count, $pkgSystem.Count, $pkgDisabled.Count, $uninstalledForUser.Count)
Write-Output ("Animaciones: " + (($anim.Keys | ForEach-Object { "$_=$($anim[$_])" }) -join ' '))
if ($Adbtop) { Write-Output ("adbtop: disponible={0} ejecutado={1} comandos={2}" -f $AdbtopInfo.disponible, $AdbtopInfo.ejecutado, ($AdbtopInfo.comandos -join ' | ')) }
Write-Output "JSON: $jsonPath"
Write-Output "Crudos: $RawDir"
