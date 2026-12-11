<#
.SYNOPSIS
  adb-rclone-sync.ps1 - Backup incremental ADB de móviles Android + subida a Google Drive con rclone (Windows)
.DESCRIPTION
  Autoría: Lázaro López Paz (con asistencia de IA)
  Licencia: MIT
  Ruta prevista en la PC: C:\AndroidUSBToolkit\adb-rclone-sync.ps1

  1. Detecta todos los móviles autorizados por ADB (serial + ro.product.model).
  2. Copia incremental (adb pull) de /sdcard/DCIM/Camera, /sdcard/Download y /sdcard/Documents
     a C:\AndroidUSBToolkit\Dispositivos\<modelo>_<serial>\<categoria>\  (omite si el archivo local tiene el mismo tamaño).
  3. Escribe un manifiesto JSON con SHA256 por archivo (Get-FileHash).
  4. Sube cada carpeta de dispositivo a gdrive:AndroidUSB-Dispositivos/<modelo>_<serial> con rclone.
  NUNCA borra ni modifica nada en el móvil.

  -Mode (subida a Drive):
    copy        (defecto) SEGURO: rclone copy. Sube nuevos/cambiados. No borra nada en Drive.
                OJO: si el archivo de Drive es más nuevo pero distinto, copy lo reemplaza con el local.
    sync        ESPEJO: rclone sync. Drive queda igual a la copia local: BORRA en Drive lo que no esté
                en local. Requiere -Force (salvo con -DryRun).
    incremental INTELIGENTE: rclone copy --update (+ --checksum). Sube nuevos y cambiados, pero NO
                sobrescribe un archivo de Drive cuya fecha de modificación sea más nueva que la local.
  -Profile auto|small|large|slow: conjunto de flags de rclone (ver README / GDRIVE_RCLONE.md).
  -DryRun: no copia del móvil, no escribe manifiesto y pasa --dry-run a rclone (solo simula).
  -ModoIncremental tamano|tamano_mtime: comparar solo tamaño (defecto) o tamaño + fecha ±2 s.
  Linux/macOS: las rutas C:\... por defecto se sustituyen por la carpeta de datos del usuario (nunca el kit).
  v3.1 · WiFi ADB: -Wifi -WifiIp <IPv4|host> [-WifiPuerto 5555] [-WifiSinTcpip] (o -PerfilTransporte wireless):
  'adb tcpip <puerto>' + 'adb connect <ip>:<puerto>' y respaldo SOLO de ese móvil; con -DryRun solo informa los comandos.
  Bluetooth NO sirve para ADB.
  Códigos de salida: 0 ok · 1 sin adb o IP/puerto WiFi no válidos · 2 errores ADB · 3 sin móvil autorizado, rclone o remoto ausente · 4 error rclone · 5 sync sin -Force.
  -Setup: crea C:\AndroidUSBToolkit\{Dispositivos, Dispositivos\_manifiestos, logs, kit} y copia el kit a C:\AndroidUSBToolkit\kit
          (idempotente). No hace backup.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File C:\AndroidUSBToolkit\adb-rclone-sync.ps1
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File C:\AndroidUSBToolkit\adb-rclone-sync.ps1 -DryRun
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File C:\AndroidUSBToolkit\adb-rclone-sync.ps1 -Mode incremental -Profile auto
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File C:\AndroidUSBToolkit\adb-rclone-sync.ps1 -Mode sync -Force
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File C:\AndroidUSBToolkit\adb-rclone-sync.ps1 -Setup
#>
[CmdletBinding()]
param(
  [ValidateSet('copy', 'sync', 'incremental')]
  [string]$Mode = 'copy',
  [ValidateSet('auto', 'small', 'large', 'slow')]
  [Alias('Profile')]
  [string]$RcloneProfile = 'auto',   # BUG-13: antes $RcloneProfile (variable automática); -Profile sigue funcionando (alias)
  [string]$BwLimit = "",
  [switch]$DryRun,
  [switch]$Force,
  [switch]$Setup,
  [string]$Root = 'C:\AndroidUSBToolkit',
  [string]$Serial = "",
  [string]$LocalRoot = 'C:\AndroidUSBToolkit\Dispositivos',
  [string]$LogDir = 'C:\AndroidUSBToolkit\logs',
  [string]$RemoteName = 'gdrive',
  [string]$RemoteDestBase = 'gdrive:AndroidUSB-Dispositivos',
  [switch]$SkipRclone,
  [ValidateSet('tamano', 'tamano_mtime')]
  [string]$ModoIncremental = 'tamano',
  [switch]$Wifi,
  [string]$WifiIp = "",
  [string]$WifiPuerto = "5555",
  [ValidateSet('usb', 'wireless')]
  [string]$PerfilTransporte = 'usb',
  [switch]$WifiSinTcpip
)

$ErrorActionPreference = 'Continue'
$IsWin = ($env:OS -eq 'Windows_NT')
$Sep = [System.IO.Path]::DirectorySeparatorChar

function Get-IncrementalPlan([string]$ListText, [string]$Src, [string]$BaseDir, [string]$Modo, [string]$Sep) {
  # Plan incremental de una categoría (misma regla que backup_sync.sh / aubo_core):
  # - nombres no válidos en Windows -> '_' ; colisiones (sin distinguir mayúsculas) -> '~<sha256[:6]>' de la ruta original (BUG-06)
  # - modo 'tamano' (defecto) o 'tamano_mtime' (tamaño + fecha ±2 s, BUG-05)
  $rows = New-Object System.Collections.Generic.List[object]
  foreach ($line in (($ListText -replace "`r", '') -split "`n")) {
    if (-not $line) { continue }
    if ($Modo -eq 'tamano_mtime') { $m = [regex]::Match($line, '^(\d+)\|(\d+)\|(.*)$') } else { $m = [regex]::Match($line, '^(\d+)\|(.*)$') }
    if (-not $m.Success) { continue }
    [int64]$size = $m.Groups[1].Value
    if ($Modo -eq 'tamano_mtime') { [int64]$mt = $m.Groups[2].Value; $rpath = $m.Groups[3].Value } else { [int64]$mt = 0; $rpath = $m.Groups[2].Value }
    $rel = $rpath
    if ($rpath.StartsWith("$Src/")) { $rel = $rpath.Substring($Src.Length + 1) }
    $relNorm = (@($rel -split '/' | Where-Object { $_ -ne '' }) -join '/')
    $relLocal = ConvertTo-WindowsSafeRelPath $rel '/'
    $rows.Add([pscustomobject]@{ Size = $size; MTime = $mt; RPath = $rpath; Rel = $rel; RelNorm = $relNorm; RelLocal = $relLocal })
  }
  $sha = [System.Security.Cryptography.SHA256]::Create()
  foreach ($g in ($rows | Group-Object { $_.RelLocal.ToLowerInvariant() } | Where-Object { $_.Count -gt 1 })) {
    $members = [System.Collections.Generic.List[object]]::new()
    foreach ($x in $g.Group) { $members.Add($x) }
    $members.Sort([System.Comparison[object]] { param($a, $b) [string]::CompareOrdinal($a.Rel, $b.Rel) })
    $keep = $null
    foreach ($x in $members) { if ($x.RelLocal -ceq $x.RelNorm) { $keep = $x; break } }
    foreach ($x in $members) {
      if ([object]::ReferenceEquals($x, $keep)) { continue }
      $h = (-join ($sha.ComputeHash([System.Text.Encoding]::UTF8.GetBytes($x.Rel)) | ForEach-Object { $_.ToString('x2') })).Substring(0, 6)
      $i = $x.RelLocal.LastIndexOf('/')
      $dir = if ($i -ge 0) { $x.RelLocal.Substring(0, $i + 1) } else { '' }
      $last = $x.RelLocal.Substring($i + 1)
      $j = $last.LastIndexOf('.')
      if ($j -gt 0) { $last = $last.Substring(0, $j) + '~' + $h + $last.Substring($j) } else { $last = $last + '~' + $h }
      $x.RelLocal = $dir + $last
    }
  }
  foreach ($x in $rows) {
    $lp = Join-Path $BaseDir ($x.RelLocal -replace '/', $Sep)
    $act = 'copiar'
    if (Test-Path -LiteralPath $lp -PathType Leaf) {
      $it = Get-Item -LiteralPath $lp -Force
      $same = ($it.Length -eq $x.Size)
      if ($same -and $Modo -eq 'tamano_mtime') {
        $lt = ([DateTimeOffset]$it.LastWriteTimeUtc).ToUnixTimeSeconds()
        $same = ([Math]::Abs($lt - $x.MTime) -le 2)
      }
      $act = if ($same) { 'omitir' } else { 'actualizar' }
    }
    $x | Add-Member -NotePropertyName LPath -NotePropertyValue $lp
    $x | Add-Member -NotePropertyName Accion -NotePropertyValue $act
    $x | Add-Member -NotePropertyName Renombrado -NotePropertyValue ($x.RelLocal -cne $x.RelNorm)
  }
  return ,$rows
}

function Get-AuboDataRoot {
  if ($env:OS -eq 'Windows_NT') { return 'C:\AndroidUSBToolkit' }
  if ($env:AUBO_DATA_DIR) { return $env:AUBO_DATA_DIR }
  $h = if ($env:HOME) { $env:HOME } else { [System.IO.Path]::GetTempPath() }
  if ((Test-Path variable:IsMacOS) -and $IsMacOS) { return (Join-Path (Join-Path (Join-Path $h 'Library') 'Application Support') 'AndroidUSBToolkit') }
  $x = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { Join-Path (Join-Path $h '.local') 'share' }
  return (Join-Path $x 'AndroidUSBToolkit')
}

# En Linux/macOS las rutas "C:\..." no son válidas: carpeta de datos del usuario, nunca la del kit (BUG-12).
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
if (-not $IsWin) {
  $DataRoot = Get-AuboDataRoot
  if ($LocalRoot -like 'C:\*') { $LocalRoot = Join-Path $DataRoot 'Dispositivos' }
  if ($LogDir -like 'C:\*')    { $LogDir = Join-Path $DataRoot 'logs' }
  if ($Root -like 'C:\*')   { $Root = $DataRoot }
}

$now = Get-Date
$TsFile = $now.ToString('yyyyMMdd_HHmmss') + '_' + $PID
$TsIso = $now.ToString("yyyy-MM-ddTHH:mm:sszzz")

# ---------- logging ----------
$LogFile = $null
try {
  # -DryRun no crea carpetas nuevas: solo escribe log si la carpeta ya existe (si no, solo consola)
  if (-not $DryRun -and -not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
  if (Test-Path -LiteralPath $LogDir) { $LogFile = Join-Path $LogDir ("adb-rclone-sync_" + $TsFile + ".log") }
} catch { $LogFile = $null }

function Write-Log([string]$Msg, [string]$Level = 'INFO') {
  $line = "[{0}] [{1}] {2}" -f (Get-Date).ToString("yyyy-MM-dd HH:mm:ss zzz"), $Level, $Msg
  Write-Output $line
  if ($script:LogFile) {
    try { [System.IO.File]::AppendAllText($script:LogFile, $line + "`n", (New-Object System.Text.UTF8Encoding($false))) } catch { }
  }
}

function Find-Tool([string]$Name) {
  $exe = $Name
  if ($env:OS -eq 'Windows_NT') { $exe = "$Name.exe" }
  $cmd = Get-Command $exe -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($cmd) { return $cmd.Source }
  $cands = @("C:\platform-tools\$exe", "C:\Platform Tools\$exe", "C:\Platform Tools\platform-tools\$exe", "C:\PlatformTools\$exe", "C:\PlatformTools\platform-tools\$exe", "C:\AndroidUSBToolkit\platform-tools\$exe", "C:\rclone\$exe")
  if ($env:LOCALAPPDATA) { $cands += (Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\$exe") }
  if ($env:USERPROFILE)  { $cands += (Join-Path $env:USERPROFILE "platform-tools\$exe") }
  if ($env:HOME) {
    $cands += (Join-Path $env:HOME "Library/Android/sdk/platform-tools/$exe")
    $cands += (Join-Path $env:HOME "platform-tools/$exe")
  }
  foreach ($c in $cands) { if (Test-Path -LiteralPath $c) { return $c } }
  return $null
}

function Invoke-AdbRaw([string]$Adb, [string[]]$AdbArgs) {
  # Ejecuta adb capturando stdout/stderr como bytes -> texto UTF-8. Devuelve @{ Code; Out; Err }.
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $Adb
  $quoted = foreach ($a in $AdbArgs) {
    if ($a -match '[\s"]') { '"' + ($a -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"' } else { $a }
  }
  $psi.Arguments = ($quoted -join ' ')
  $psi.UseShellExecute = $false
  $psi.RedirectStandardOutput = $true
  $psi.RedirectStandardError = $true
  $psi.CreateNoWindow = $true
  $p = [System.Diagnostics.Process]::Start($psi)
  $msOut = New-Object System.IO.MemoryStream
  $msErr = New-Object System.IO.MemoryStream
  $tOut = $p.StandardOutput.BaseStream.CopyToAsync($msOut)
  $tErr = $p.StandardError.BaseStream.CopyToAsync($msErr)
  $p.WaitForExit()
  [void]$tOut.Wait(); [void]$tErr.Wait()
  $utf8 = New-Object System.Text.UTF8Encoding($false)
  return @{ Code = $p.ExitCode; Out = $utf8.GetString($msOut.ToArray()); Err = $utf8.GetString($msErr.ToArray()) }
}

function ConvertTo-SafeName([string]$s) {
  $r = [regex]::Replace($s, '[^A-Za-z0-9._+-]', '_')
  $r = [regex]::Replace($r, '__+', '_')
  return $r.Trim('_')
}

function ConvertTo-WindowsSafeRelPath([string]$Rel, [string]$Sep) {
  # Windows no admite componentes que terminen en espacio o punto, ni los caracteres < > : " | ? * ni de control,
  # ni nombres reservados (CON, PRN, AUX, NUL, COM1-9, LPT1-9). Android sí los permite.
  # Se reemplazan por '_' para que la copia local se pueda crear en Windows. Devuelve la ruta relativa local.
  $parts = $Rel -split '/'
  $out = New-Object System.Collections.Generic.List[string]
  foreach ($part in $parts) {
    if ($part -eq '') { continue }
    $s = [regex]::Replace($part, '[<>:"|?*\x00-\x1F]', '_')
    $s = [regex]::Replace($s, '[ .]+$', '_')
    if ($s -match '^(?i)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$') { $s = '_' + $s }
    if ($s -eq '') { $s = '_' }
    $out.Add($s)
  }
  return ($out -join $Sep)
}

function Show-RcloneConfigSteps {
  Write-Log "---- Pasos para crear el remoto rclone '$RemoteName' (Google Drive) ----" 'AYUDA'
  $steps = @(
    "1. Instalá rclone: https://rclone.org/downloads/ (Windows) y abrí PowerShell.",
    "2. Ejecutá: rclone config",
    "3. n/s/q> n                         (New remote)",
    "4. name> $RemoteName                (el nombre debe ser exactamente '$RemoteName')",
    "5. Storage> drive                   (Google Drive)",
    "6. client_id> / client_secret>      Enter para el compartido, o tu propio client_id.",
    "   OJO: rclone avisa que su client_id compartido se retira y dejará de funcionar durante 2026;",
    "   recomienda crear uno propio: https://rclone.org/drive/#making-your-own-client-id",
    "7. scope> 1                         (drive = acceso completo)",
    "8. service_account_file>            Enter (vacío)",
    "9. Edit advanced config? y/n> n",
    "10. Use web browser to automatically authenticate? y/n> y  -> iniciá sesión en Google y permití acceso",
    "11. Configure this as a Shared Drive? y/n> n",
    "12. Keep this '$RemoteName' remote? y/e/d> y",
    "13. Verificá: rclone listremotes   (debe aparecer '${RemoteName}:')  y  rclone lsd ${RemoteName}:"
  )
  foreach ($s in $steps) { Write-Log "  $s" 'AYUDA' }
  Write-Log "Detalle: GDRIVE_RCLONE.md" 'AYUDA'
}

# ---------- kit: lista de archivos ----------
$KitFiles = @(
  'adb-rclone-sync.ps1', 'instalar.ps1', 'verificar_entorno.ps1', 'verificar_entorno.sh',
  'backup_sync.ps1', 'backup_sync.sh', 'config_sync.json', 'config_sync.example.json',
  'README.md', 'GUIA_VINCULACION.md', 'GDRIVE_RCLONE.md', 'TAREA_PROGRAMADA.md',
  'LICENSE', 'LICENSE-DOCS.md',
  'optimizador-android/PLAN_MEJORA.md', 'optimizador-android/aplicar_mejoras.ps1',
  'optimizador-android/diagnostico_redmi.ps1', 'optimizador-android/mejoras_config.json',
  'optimizador-android/mejoras_config.example.json', 'optimizador-android/redmi_comun.ps1',
  'optimizador-android/respaldo_redmi.ps1', 'optimizador-android/revertir_mejoras.ps1',
  # v3.0: núcleo multiplataforma aubo_core + envoltorios + pruebas simuladas
  'aubo.ps1', 'aubo.sh',
  'aubo_core/__init__.py', 'aubo_core/cli.py', 'aubo_core/runner.py', 'aubo_core/paths.py', 'aubo_core/llp.py',
  'aubo_core/safety.py', 'aubo_core/oem.py', 'aubo_core/incremental.py', 'aubo_core/scheduler.py',
  'aubo_core/wifi.py', 'aubo_core/bluetooth_detect.py', 'aubo_core/usb_monitor.py', 'aubo_core/adbtop.py',
  'aubo_core/adapters/__init__.py', 'aubo_core/adapters/base.py', 'aubo_core/adapters/android_adb.py',
  'aubo_core/adapters/ios_imobile.py', 'aubo_core/profiles/oem_profiles.json',
  'tests/run_kit_tests.py', 'tests/test_aubo_core.py', 'tests/run_all_tests.py', 'tests/kit_fixtures.py',
  'tests/mocks/adb_mock.py', 'tests/mocks/rclone_mock.py', 'tests/mocks/ios_mock.py', 'tests/mocks/bt_mock.py'
)

function Get-KitAction([string]$Src, [string]$Dst) {
  if (-not (Test-Path -LiteralPath $Dst)) { return 'copiar' }
  $a = (Get-FileHash -LiteralPath $Src -Algorithm SHA256).Hash
  $b = (Get-FileHash -LiteralPath $Dst -Algorithm SHA256).Hash
  if ($a -eq $b) { return 'igual' }
  return 'actualizar'
}

function Invoke-Setup {
  # Crea C:\AndroidUSBToolkit\{Dispositivos, Dispositivos\_manifiestos, logs, kit} y copia el kit a C:\AndroidUSBToolkit\kit. Idempotente.
  Write-Log "=== -Setup: preparar $Root ==="
  $dirs = @($Root,
            (Join-Path $Root 'Dispositivos'),
            (Join-Path (Join-Path $Root 'Dispositivos') '_manifiestos'),
            (Join-Path $Root 'logs'),
            (Join-Path $Root 'kit'))
  foreach ($d in $dirs) {
    if (Test-Path -LiteralPath $d) { Write-Log "  existe: $d" }
    elseif ($DryRun) { Write-Log "  (dry-run) se crearía: $d" }
    else { New-Item -ItemType Directory -Path $d -Force | Out-Null; Write-Log "  creada: $d" }
  }
  $kitDst = Join-Path $Root 'kit'
  $nCopy = 0; $nSame = 0; $nMiss = 0
  foreach ($f in $KitFiles) {
    $rel = $f -replace '/', [string][System.IO.Path]::DirectorySeparatorChar
    $src = Join-Path $ScriptDir $rel
    if (-not (Test-Path -LiteralPath $src)) { Write-Log "  falta en el origen: $f" 'AVISO'; $nMiss++; continue }
    $dst = Join-Path $kitDst $rel
    if ([System.IO.Path]::GetFullPath($src) -eq [System.IO.Path]::GetFullPath($dst)) { Write-Log "  mismo archivo, se omite: $f"; $nSame++; continue }
    $act = Get-KitAction $src $dst
    if ($act -eq 'igual') { $nSame++; continue }
    if ($DryRun) { Write-Log "  (dry-run) ${act}: $f"; $nCopy++; continue }
    $dstParent = Split-Path -Parent $dst
    if (-not (Test-Path -LiteralPath $dstParent)) { New-Item -ItemType Directory -Path $dstParent -Force | Out-Null }
    Copy-Item -LiteralPath $src -Destination $dst -Force
    Write-Log "  ${act}: $f"
    $nCopy++
  }
  # Scripts ejecutables también en la raíz C:\AndroidUSBToolkit (rutas de la tarea programada)
  foreach ($f in @('adb-rclone-sync.ps1', 'instalar.ps1')) {
    $src = Join-Path $ScriptDir $f
    $dst = Join-Path $Root $f
    if (-not (Test-Path -LiteralPath $src)) { continue }
    if ([System.IO.Path]::GetFullPath($src) -eq [System.IO.Path]::GetFullPath($dst)) { continue }
    $act = Get-KitAction $src $dst
    if ($act -eq 'igual') { continue }
    if ($DryRun) { Write-Log "  (dry-run) ${act} en raíz: $f"; continue }
    Copy-Item -LiteralPath $src -Destination $dst -Force
    Write-Log "  ${act} en raíz: $f"
  }
  Write-Log ("Setup: copiados/actualizados={0} sin cambios={1} faltantes={2}" -f $nCopy, $nSame, $nMiss)
  Write-Log "=== -Setup fin ==="
}

# ---------- inicio ----------
Write-Log "=== adb-rclone-sync inicio ==="
Write-Log ("Modo rclone: {0}{1} | DryRun: {2}" -f $Mode, $(if ($Mode -eq 'sync') { ' (¡BORRA en Drive lo que no esté en local!)' } else { ' (no borra en Drive)' }), [bool]$DryRun)
Write-Log "Destino local: $LocalRoot"
Write-Log "Base remota: $RemoteDestBase/<modelo>_<serial>"

if ($Setup) { Invoke-Setup; exit 0 }

# ---------- protección modo sync ----------
if ($Mode -eq 'sync') {
  Write-Log "ATENCIÓN: -Mode sync es un ESPEJO. rclone sync BORRA en Google Drive los archivos que no existan en la copia local (C:\AndroidUSBToolkit\Dispositivos\<modelo>_<serial>)." 'AVISO'
  if (-not $Force -and -not $DryRun) {
    Write-Log "Modo sync rechazado: agregá -Force para confirmar, o probá antes con -DryRun. No se hizo nada." 'ERROR'
    exit 5
  }
  if ($Force) { Write-Log "Confirmado con -Force." 'AVISO' } else { Write-Log "(dry-run) sync simulado: no se borra nada." 'AVISO' }
}

# ---------- v3.1 · ADB por WiFi (adb tcpip + adb connect) ----------
# Validación estricta: IPv4 (0-255 x4) o nombre de host RFC 1123 (sin '-' inicial: no puede parecer una opción);
# puerto 1-65535 solo dígitos. Los argumentos van a adb como lista (sin shell): sin inyección de comandos.
function Test-AuboWifiHost([string]$WifiHost) {
  if (-not $WifiHost -or $WifiHost.Length -gt 253) { return $false }
  if ($WifiHost -match '\A[0-9.]+\z') {
    return [bool]($WifiHost -match '\A((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\z')
  }
  return [bool]($WifiHost -match '\A[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*\z')
}
function Test-AuboWifiPort($WifiPort) {
  $t = [string]$WifiPort
  if ($t -notmatch '\A[0-9]{1,5}\z') { return $false }
  $n = [int]$t
  return ($n -ge 1 -and $n -le 65535)
}
function Invoke-AuboWifiConnect([string]$Adb, [string]$WifiHost, $WifiPort, [string]$UsbSerial, [bool]$Simular, [bool]$SinTcpip, [bool]$EsMock) {
  # Devuelve un objeto LLP (sin null). Simular=$true: solo informa los comandos previstos (DryRun).
  $r = [ordered]@{ perfil = 'wireless'; objetivo = ''; comandos = @(); ejecutado = $false; conectado = $false; resultado = ''; error = '' }
  if (-not (Test-AuboWifiHost $WifiHost)) { $r.error = 'IP/host WiFi no válido (IPv4 o nombre de host RFC 1123)'; return $r }
  if (-not (Test-AuboWifiPort $WifiPort)) { $r.error = 'puerto WiFi no válido (1-65535)'; return $r }
  $port = [string]([int]([string]$WifiPort))
  $r.objetivo = $WifiHost + ':' + $port
  $tcpArgs = @(); if ($UsbSerial) { $tcpArgs += @('-s', $UsbSerial) }; $tcpArgs += @('tcpip', $port)
  $cmds = @()
  if (-not $SinTcpip) { $cmds += ('adb ' + ($tcpArgs -join ' ')) }
  $cmds += ('adb connect ' + $r.objetivo)
  $r.comandos = $cmds
  if ($Simular) { $r.resultado = 'simulacion: no se ejecutó adb tcpip/connect'; return $r }
  $r.ejecutado = $true
  if (-not $SinTcpip) {
    $t = Invoke-AdbRaw $Adb $tcpArgs
    if ($t.Code -ne 0) { $r.resultado = 'adb tcpip falló (¿móvil sin USB o ya en modo TCP?): ' + (($t.Err + ' ' + $t.Out) -replace "[\r\n]+", ' ').Trim() }
    if (-not $EsMock) { Start-Sleep -Seconds 2 }   # adbd se reinicia en modo TCP
  }
  for ($i = 0; $i -lt 3; $i++) {
    $c = Invoke-AdbRaw $Adb @('connect', $r.objetivo)
    $txt = (($c.Out + ' ' + $c.Err) -replace "[\r\n]+", ' ').Trim()
    if ($txt -match '(?i)connected to') { $r.conectado = $true; $r.resultado = ($r.resultado + ' ' + $txt).Trim(); break }
    $r.error = $txt
    if (-not $EsMock) { Start-Sleep -Seconds 2 }
  }
  if ($r.conectado) { $r.error = '' }
  return $r
}

$Pend = New-Object System.Collections.Generic.List[string]
$ExitCode = 0

$AdbPath = Find-Tool 'adb'
if (-not $AdbPath) {
  Write-Log "adb no encontrado. Instalá Android SDK Platform-Tools (ver GUIA_VINCULACION.md)." 'ERROR'
  exit 1
}
Write-Log "adb: $AdbPath"

$Origenes = @(
  @{ categoria = 'DCIM/Camera'; ruta = '/sdcard/DCIM/Camera' },
  @{ categoria = 'Download';    ruta = '/sdcard/Download' },
  @{ categoria = 'Documents';   ruta = '/sdcard/Documents' }
)

# ---------- transporte (v3.1): usb | wireless ----------
if ($Wifi) { $PerfilTransporte = 'wireless' }
$Transporte = [ordered]@{ perfil = $PerfilTransporte; objetivo = ''; comandos = @(); ejecutado = $false; conectado = $false; resultado = ''; error = '' }
if ($PerfilTransporte -eq 'wireless') {
  if (-not (Test-AuboWifiHost $WifiIp)) { Write-Log "IP/host WiFi no válido o vacío (-WifiIp IPv4 o nombre de host)" 'ERROR'; exit 1 }
  if (-not (Test-AuboWifiPort $WifiPuerto)) { Write-Log "Puerto WiFi no válido (1-65535)" 'ERROR'; exit 1 }
  $esMock = (((Invoke-AdbRaw $AdbPath @('version')).Out) -match '(?i)mock')
  $Transporte = Invoke-AuboWifiConnect $AdbPath $WifiIp $WifiPuerto $Serial ([bool]$DryRun) ([bool]$WifiSinTcpip) $esMock
  foreach ($c in $Transporte.comandos) { Write-Log ($(if ($DryRun) { "(dry-run) WiFi: se ejecutaría: $c" } else { "WiFi: $c" })) }
  if ($Transporte.resultado) { Write-Log "WiFi: $($Transporte.resultado)" }
  if ($Transporte.error) { Write-Log "WiFi: $($Transporte.error)" 'AVISO'; $Pend.Add("WiFi ADB: $($Transporte.error)") }
  if ($DryRun -and -not $Transporte.conectado) { $Pend.Add("WiFi ADB en simulación: no se conectó a $($Transporte.objetivo)") }
  $Serial = $Transporte.objetivo
}

# ---------- detectar dispositivos ----------
$Serials = New-Object System.Collections.Generic.List[string]
$dl = Invoke-AdbRaw $AdbPath @('devices')
$lines = ($dl.Out -replace "`r", '') -split "`n"
foreach ($line in ($lines | Select-Object -Skip 1)) {
  $line = $line.Trim()
  if (-not $line -or $line -like '*daemon*') { continue }
  $parts = $line -split '\s+'
  if ($parts.Count -lt 2) { continue }
  $s = $parts[0]; $st = $parts[1]
  if ($Serial -and $s -ne $Serial) { continue }
  if ($st -eq 'device') { $Serials.Add($s) }
  else {
    Write-Log "Dispositivo $s en estado '$st' (no se respalda)" 'AVISO'
    $Pend.Add("Dispositivo $s en estado '$st' (no se respalda)")
  }
}
if ($Serials.Count -eq 0) {
  Write-Log "Ningún móvil autorizado por ADB. Revisá cable USB-C, Depuración USB y el aviso RSA." 'AVISO'
  $Pend.Add("Ningún móvil autorizado por ADB")
  $ExitCode = 3   # BUG-07
}
Write-Log ("Móviles autorizados: {0} {1}" -f $Serials.Count, ($Serials -join ', '))

# ---------- backup por dispositivo ----------
$Devs = New-Object System.Collections.Generic.List[object]
[int64]$TCopied = 0; [int64]$TSkipped = 0; [int64]$TUpdated = 0; [int64]$TErrors = 0; [int64]$TBytes = 0

foreach ($s in $Serials) {
  $model = ((Invoke-AdbRaw $AdbPath @('-s', $s, 'shell', 'getprop', 'ro.product.model')).Out).Trim()
  if (-not $model) { $model = 'Android' }
  $devName = (ConvertTo-SafeName $model) + '_' + (ConvertTo-SafeName $s)
  $devDir = Join-Path $LocalRoot $devName
  Write-Log "== Móvil $s ($model) -> $devDir"

  $cats = New-Object System.Collections.Generic.List[object]
  $errs = New-Object System.Collections.Generic.List[object]
  $warns = New-Object System.Collections.Generic.List[object]
  $files = New-Object System.Collections.Generic.List[object]

  foreach ($o in $Origenes) {
    $cat = [string]$o.categoria
    $src = ([string]$o.ruta).TrimEnd('/')
    $statFmt = if ($ModoIncremental -eq 'tamano_mtime') { '%s|%Y|%n' } else { '%s|%n' }
    $remoteCmd = "find '$src' -type f -exec stat -c '$statFmt' {} +"
    $r = Invoke-AdbRaw $AdbPath @('-s', $s, 'shell', $remoteCmd)
    if ($r.Code -ne 0) {
      $msg = ($r.Err -replace "[\r\n]+", ' ').Trim()
      Write-Log "  [$cat] ERROR listando ${src}: $msg" 'ERROR'
      $errs.Add([ordered]@{ categoria = $cat; ruta = $src; detalle = "no se pudo listar: $msg" })
      $TErrors++; $ExitCode = 2
      continue
    }
    [int]$nCopied = 0; [int]$nSkipped = 0; [int]$nUpdated = 0; [int]$nErr = 0
    $catLocal = $cat -replace '/', $Sep
    foreach ($e in (Get-IncrementalPlan $r.Out $src (Join-Path $devDir $catLocal) $ModoIncremental $Sep)) {
      $rel = $e.Rel; $rpath = $e.RPath; $rsize = $e.Size; $lpath = $e.LPath
      $manifestRel = ($cat + '/' + $rel)
      if ($e.Renombrado) {
        $warns.Add([ordered]@{ categoria = $cat; ruta = $rpath; detalle = "nombre no válido en Windows o repetido: copia local como $($e.RelLocal)" })
        Write-Log "  [$cat] AVISO nombre adaptado para Windows: $rel -> $($e.RelLocal)" 'AVISO'
      }
      if ($e.Accion -eq 'omitir') {
        $nSkipped++
        $sha = ''
        try { $sha = (Get-FileHash -LiteralPath $lpath -Algorithm SHA256).Hash.ToLower() } catch { }
        $files.Add([ordered]@{ ruta = $manifestRel; bytes = [int64](Get-Item -LiteralPath $lpath -Force).Length; sha256 = $sha; accion = 'omitido_mismo_tamano' })
        continue
      }
      $action = if ($e.Accion -eq 'copiar') { 'copiado' } else { 'actualizado' }
      if ($DryRun) {
        Write-Log "  [$cat] (dry-run) ${action}: $rel ($rsize bytes)"
        if ($action -eq 'copiado') { $nCopied++ } else { $nUpdated++ }
        $files.Add([ordered]@{ ruta = $manifestRel; bytes = $rsize; sha256 = ''; accion = "dry-run_$action" })
        continue
      }
      $parent = Split-Path -Parent $lpath
      if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
      $pr = Invoke-AdbRaw $AdbPath @('-s', $s, 'pull', '-a', $rpath, $lpath)
      if ($pr.Code -eq 0 -and (Test-Path -LiteralPath $lpath -PathType Leaf)) {
        $got = (Get-Item -LiteralPath $lpath -Force).Length
        if ($got -ne $rsize) {
          $warns.Add([ordered]@{ categoria = $cat; ruta = $rpath; detalle = "tamaño distinto tras copiar (móvil=$rsize, local=$got)" })
          Write-Log "  [$cat] AVISO tamaño distinto: $rel (móvil=$rsize, local=$got)" 'AVISO'
        }
        $sha = ''
        try { $sha = (Get-FileHash -LiteralPath $lpath -Algorithm SHA256).Hash.ToLower() } catch { Write-Log "  No se pudo calcular SHA256 de $lpath" 'AVISO' }
        $files.Add([ordered]@{ ruta = $manifestRel; bytes = $got; sha256 = $sha; accion = $action })
        if ($action -eq 'copiado') { $nCopied++ } else { $nUpdated++ }
        $TBytes += $got
        Write-Log "  [$cat] ${action}: $rel ($got bytes, sha256=$sha)"
      } else {
        $msg = (($pr.Err + ' ' + $pr.Out) -replace "[\r\n]+", ' ').Trim()
        $errs.Add([ordered]@{ categoria = $cat; ruta = $rpath; detalle = "fallo adb pull: $msg" })
        Write-Log "  [$cat] ERROR adb pull $rel : $msg" 'ERROR'
        $nErr++; $ExitCode = 2
        if ($action -eq 'copiado' -and (Test-Path -LiteralPath $lpath -PathType Leaf)) {
          Remove-Item -LiteralPath $lpath -Force   # solo copia local incompleta; nunca el móvil
        }
      }
    }
    $cats.Add([ordered]@{ categoria = $cat; origen = $src; copiados = $nCopied; omitidos_mismo_tamano = $nSkipped; actualizados = $nUpdated; errores = $nErr })
    $TCopied += $nCopied; $TSkipped += $nSkipped; $TUpdated += $nUpdated; $TErrors += $nErr
    Write-Log "  [$cat] copiados=$nCopied actualizados=$nUpdated omitidos(mismo tamaño)=$nSkipped errores=$nErr"
  }

  $Devs.Add([ordered]@{
    serial = $s; modelo = $model; carpeta = $devName; destino_local = $devDir
    destino_remoto = ($RemoteDestBase.TrimEnd('/') + '/' + $devName)
    categorias = @($cats.ToArray()); archivos = @($files.ToArray())
    avisos = @($warns.ToArray()); errores = @($errs.ToArray())
    rclone = [ordered]@{ estado = 'pendiente' }
  })
}

# ---------- manifiesto ----------
$ManifestDir = Join-Path $LocalRoot '_manifiestos'
$ManifestPath = Join-Path $ManifestDir ("manifest_adb_rclone_" + $TsFile + ".json")
function Save-Manifest {
  if ($DryRun) { Write-Log "(dry-run) No se escribe manifiesto. Sería: $ManifestPath"; return }
  if (-not (Test-Path -LiteralPath $ManifestDir)) { New-Item -ItemType Directory -Path $ManifestDir -Force | Out-Null }
  # Escala LLP: E1 sin móvil · E2 adb simulado · E4 una ejecución con móvil real (E5/E6 solo con replicación sostenida)
  $Evid = if ($Serials.Count -eq 0) { 'E1' } elseif (((Invoke-AdbRaw $AdbPath @('version')).Out) -match '(?i)mock') { 'E2' } else { 'E4' }
  $m = [ordered]@{
    tipo = 'adb-rclone-sync-manifest'
    v = '3.1'
    ts = $TsIso
    autoria = 'Autoría: Lázaro López Paz (con asistencia de IA)'
    modo_rclone = $Mode
    comando_rclone = $RcCmd
    flags_modo = @($ModeFlags)
    perfil_solicitado = $RcloneProfile
    bwlimit = [string]$BwLimit
    modo_incremental = $ModoIncremental
    transporte = $Transporte
    force = [bool]$Force
    dry_run = [bool]$DryRun
    destino_local = $LocalRoot
    base_remota = $RemoteDestBase
    dispositivos = @($Devs.ToArray())
    totales = [ordered]@{ copiados = $TCopied; omitidos_mismo_tamano = $TSkipped; actualizados = $TUpdated; errores = $TErrors; bytes_copiados = $TBytes }
    borrado_en_movil = $false
    evidencia = $Evid
    pendiente = @($Pend.ToArray())
  }
  $json = $m | ConvertTo-Json -Depth 12 -Compress
  [System.IO.File]::WriteAllText($ManifestPath, $json + "`n", (New-Object System.Text.UTF8Encoding($false)))
  Write-Log "Manifiesto: $ManifestPath"
}

# ---------- perfiles de flags rclone ----------
# baseline = flags del usuario (perfil 'auto' cuando no hay archivos para clasificar)
$Profiles = @{
  baseline = [ordered]@{ transfers = 6;  checkers = 12; chunk = '64M';  buffer = '32M'; pacer = 150; tps = 8 }
  small    = [ordered]@{ transfers = 12; checkers = 24; chunk = '16M';  buffer = '16M'; pacer = 150; tps = 8 }
  large    = [ordered]@{ transfers = 3;  checkers = 6;  chunk = '128M'; buffer = '64M'; pacer = 200; tps = 10 }
  slow     = [ordered]@{ transfers = 2;  checkers = 4;  chunk = '32M';  buffer = '16M'; pacer = 100; tps = 2 }
}
$ExcludeFlags = @('--exclude', '*.tmp', '--exclude', '*.cache', '--exclude', 'Thumbs.db')

function Get-ProfileFlags([string]$Name) {
  $p = $Profiles[$Name]
  $f = @(
    '--transfers', [string]$p.transfers, '--checkers', [string]$p.checkers,
    '--drive-chunk-size', [string]$p.chunk, '--buffer-size', [string]$p.buffer,
    '--fast-list', '--checksum',
    '--drive-pacer-burst', [string]$p.pacer, '--tpslimit', [string]$p.tps,
    '--drive-stop-on-upload-limit', '--retries', '5'
  ) + $ExcludeFlags
  if ($BwLimit) { $f += @('--bwlimit', $BwLimit) }
  return ,$f
}

function Get-MemEstimateMiB([string]$Name) {
  # Drive: 1 chunk en memoria por transferencia + buffer-size por transferencia (rclone docs)
  $p = $Profiles[$Name]
  $toMiB = { param($x) $num = [double]($x -replace '[A-Za-z]', ''); if ($x -match 'G') { $num * 1024 } else { $num } }
  return [int]([int]$p.transfers * ((& $toMiB $p.chunk) + (& $toMiB $p.buffer)))
}

function Select-AutoProfile($Dev) {
  # Heurística: archivos de la carpeta local del dispositivo (si existe); si no, los listados por ADB.
  $sizes = New-Object System.Collections.Generic.List[int64]
  $src = [string]$Dev.destino_local
  if ((Test-Path -LiteralPath $src)) {
    Get-ChildItem -LiteralPath $src -Recurse -File -Force -ErrorAction SilentlyContinue | ForEach-Object { $sizes.Add([int64]$_.Length) }
  }
  if ($sizes.Count -eq 0) {
    foreach ($a in @($Dev.archivos)) { if ($null -ne $a.bytes) { $sizes.Add([int64]$a.bytes) } }
  }
  if ($sizes.Count -eq 0) {
    return @{ perfil = 'baseline'; motivo = 'sin archivos para clasificar: se usan los flags base del usuario' }
  }
  $sorted = @($sizes | Sort-Object)
  $n = $sorted.Count
  if ($n % 2 -eq 1) { $median = [double]$sorted[[int][Math]::Floor($n / 2)] }
  else { $median = ([double]$sorted[$n / 2 - 1] + [double]$sorted[$n / 2]) / 2 }
  [int64]$total = 0; [int64]$big = 0; $thr = 100MB
  foreach ($x in $sorted) { $total += $x; if ($x -gt $thr) { $big += $x } }
  $pct = if ($total -gt 0) { [Math]::Round(100.0 * $big / $total, 1) } else { 0 }
  $motivo = ("archivos={0} mediana={1:N1} MiB bytes_en_archivos>100MB={2}%" -f $n, ($median / 1MB), $pct)
  if ($pct -ge 50 -or $median -ge $thr) { return @{ perfil = 'large'; motivo = $motivo } }
  return @{ perfil = 'small'; motivo = $motivo }
}

# Modo -> subcomando rclone + flags de modo
switch ($Mode) {
  'copy'        { $RcCmd = 'copy'; $ModeFlags = @() }
  'sync'        { $RcCmd = 'sync'; $ModeFlags = @() }
  'incremental' { $RcCmd = 'copy'; $ModeFlags = @('--update') }   # --checksum ya está en los flags base
}

if ($SkipRclone) {
  Write-Log "rclone omitido (-SkipRclone)."
  foreach ($d in $Devs) { $d.rclone.estado = 'omitido (-SkipRclone)' }
} else {
  $RclonePath = Find-Tool 'rclone'
  $remoteOk = $false
  if (-not $RclonePath) {
    Write-Log "rclone no encontrado. Instalá rclone desde https://rclone.org/downloads/" 'ERROR'
    $Pend.Add("rclone no instalado: PENDIENTE DE VERIFICACIÓN")
    foreach ($d in $Devs) { $d.rclone.estado = 'rclone no instalado' }
    Show-RcloneConfigSteps
    $ExitCode = 3
  } else {
    Write-Log "rclone: $RclonePath"
    $lr = Invoke-AdbRaw $RclonePath @('listremotes')
    $remotes = @(($lr.Out -replace "`r", '') -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    Write-Log ("Remotos rclone: " + $(if ($remotes.Count) { $remotes -join ', ' } else { '(ninguno)' }))
    if ($remotes -contains "${RemoteName}:") { $remoteOk = $true }
    else {
      Write-Log "El remoto '$RemoteName' NO existe en rclone." 'ERROR'
      $Pend.Add("Remoto rclone '$RemoteName' no configurado: PENDIENTE DE VERIFICACIÓN")
      foreach ($d in $Devs) { $d.rclone.estado = "remoto '$RemoteName' no configurado" }
      Show-RcloneConfigSteps
      $ExitCode = 3
    }
  }

  if ($remoteOk) {
    foreach ($d in $Devs) {
      $srcLocal = [string]$d.destino_local
      $dst = [string]$d.destino_remoto
      if (-not $dst.StartsWith("${RemoteName}:")) {
        Write-Log "La base remota '$RemoteDestBase' no usa el remoto '$RemoteName'." 'AVISO'
      }
      if (-not (Test-Path -LiteralPath $srcLocal)) {
        if ($DryRun) {
          $pp = if ($RcloneProfile -eq 'auto') { [string](Select-AutoProfile $d).perfil } else { $RcloneProfile }
          $d['perfil'] = [ordered]@{ solicitado = $RcloneProfile; aplicado = $pp }
          $planned = (@($RcCmd, $srcLocal, $dst) + $ModeFlags + (Get-ProfileFlags $pp) + @('--dry-run') | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
          Write-Log "(dry-run) La carpeta local $srcLocal todavía no existe; rclone no se ejecuta. Comando previsto: rclone $planned"
          $d.rclone.estado = 'dry-run: carpeta local inexistente (comando previsto registrado)'
        } else {
          $d.rclone.estado = 'sin carpeta local (nada que subir)'
          Write-Log "rclone: no existe $srcLocal, se omite." 'AVISO'
        }
        continue
      }
      if ($RcloneProfile -eq 'auto') {
        $sel = Select-AutoProfile $d
        $profApplied = [string]$sel.perfil
        Write-Log ("  Perfil auto -> {0} ({1})" -f $profApplied, $sel.motivo)
      } else {
        $profApplied = $RcloneProfile
        Write-Log "  Perfil elegido por parámetro: $profApplied"
      }
      $RcloneFlags = Get-ProfileFlags $profApplied
      Write-Log ("  Memoria estimada de buffers rclone ({0}): ~{1} MiB (transfers x (chunk + buffer))" -f $profApplied, (Get-MemEstimateMiB $profApplied))
      $d['perfil'] = [ordered]@{ solicitado = $RcloneProfile; aplicado = $profApplied }
      $rcArgs = @($RcCmd, $srcLocal, $dst) + $ModeFlags + $RcloneFlags
      $d.rclone['comando'] = 'rclone ' + (($rcArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' ')
      if ($DryRun) { $rcArgs += '--dry-run' }
      if ($LogFile) { $rcArgs += @('--log-file', $LogFile, '--log-level', 'INFO') }
      $shown = ($rcArgs | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
      Write-Log "rclone $shown"
      & $RclonePath @rcArgs 2>&1 | ForEach-Object { Write-Log ("  rclone| " + "$_") }
      $code = $LASTEXITCODE
      if ($code -eq 0) { $d.rclone.estado = $(if ($DryRun) { "dry-run ok ($Mode)" } else { "ok ($Mode)" }) }
      else { $d.rclone.estado = "error ($Mode) código $code"; $ExitCode = 4 }
      $d.rclone['codigo'] = $code
      Write-Log "rclone resultado [$($d.carpeta)]: $($d.rclone.estado)"
    }
  }
}

Save-Manifest
Write-Log "Totales ADB: copiados=$TCopied actualizados=$TUpdated omitidos=$TSkipped errores=$TErrors bytes=$TBytes"
if ($LogFile) { Write-Log "Log: $LogFile" }
Write-Log "=== adb-rclone-sync fin (código $ExitCode) ==="
exit $ExitCode
