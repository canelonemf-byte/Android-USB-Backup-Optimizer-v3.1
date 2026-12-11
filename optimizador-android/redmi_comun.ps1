<#
  redmi_comun.ps1 - Funciones comunes del kit Redmi (dot-source desde los scripts)
  Autoría: Lázaro López Paz (con asistencia de IA)
  Licencia: MIT
  Reglas de seguridad: nada se aplica sin su confirmación explícita; respaldo primero;
  verificar antes de implementar; todo reversible.
#>

$script:IsWin = ($env:OS -eq 'Windows_NT')
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)

function Find-Adb {
  $exe = if ($script:IsWin) { 'adb.exe' } else { 'adb' }
  $cmd = Get-Command $exe -ErrorAction SilentlyContinue | Select-Object -First 1
  if ($cmd) { return $cmd.Source }
  $cands = @("C:\platform-tools\$exe", "C:\Platform Tools\$exe", "C:\Platform Tools\platform-tools\$exe", "C:\PlatformTools\$exe", "C:\PlatformTools\platform-tools\$exe", "C:\AndroidUSBToolkit\platform-tools\$exe", "C:\AndroidUSBToolkit\kit\platform-tools\$exe")
  if ($env:LOCALAPPDATA) { $cands += (Join-Path $env:LOCALAPPDATA "Android\Sdk\platform-tools\$exe") }
  if ($env:USERPROFILE)  { $cands += (Join-Path $env:USERPROFILE "platform-tools\$exe") }
  if ($env:HOME) { $cands += (Join-Path $env:HOME "platform-tools/$exe"); $cands += (Join-Path $env:HOME "Android/Sdk/platform-tools/$exe") }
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
  return @{ Code = $p.ExitCode; Out = $script:Utf8NoBom.GetString($msOut.ToArray()); Err = $script:Utf8NoBom.GetString($msErr.ToArray()) }
}

function Invoke-AdbShell([string]$Adb, [string]$Serial, [string]$Cmd) {
  # Ejecuta un comando en el shell del móvil (solo lectura o cambio, según quien llame).
  $r = Invoke-AdbRaw $Adb @('-s', $Serial, 'shell', $Cmd)
  return @{ Code = $r.Code; Out = (($r.Out) -replace "`r", ''); Err = (($r.Err) -replace "`r", '') }
}

function Get-AdbDevices([string]$Adb) {
  $r = Invoke-AdbRaw $Adb @('devices')
  $list = New-Object System.Collections.Generic.List[object]
  $lines = (($r.Out) -replace "`r", '') -split "`n"
  foreach ($line in ($lines | Select-Object -Skip 1)) {
    $line = $line.Trim()
    if (-not $line -or $line -like '*daemon*') { continue }
    $p = $line -split '\s+'
    if ($p.Count -ge 2) { $list.Add([pscustomobject]@{ Serial = $p[0]; Estado = $p[1] }) }
  }
  return ,$list
}

function Select-Serial([string]$Adb, [string]$Serial) {
  # Devuelve el serial autorizado a usar o $null (con mensaje).
  $devs = Get-AdbDevices $Adb
  $auth = @($devs | Where-Object { $_.Estado -eq 'device' })
  if ($Serial) {
    $m = @($devs | Where-Object { $_.Serial -eq $Serial })
    if ($m.Count -eq 0) { Write-Host "El serial '$Serial' no está conectado."; return $null }
    if ($m[0].Estado -ne 'device') { Write-Host "El serial '$Serial' está en estado '$($m[0].Estado)' (aceptá el aviso RSA en el móvil)."; return $null }
    return $Serial
  }
  if ($auth.Count -eq 0) { Write-Host "Ningún móvil autorizado por ADB."; return $null }
  if ($auth.Count -gt 1) { Write-Host ("Hay varios móviles autorizados: " + (($auth | ForEach-Object { $_.Serial }) -join ', ') + ". Indicá uno con -Serial."); return $null }
  return $auth[0].Serial
}

function Get-AuboDataRoot {
  # Carpeta de datos fuera del kit (BUG-12). Windows: C:\AndroidUSBToolkit. Linux/macOS: AUBO_DATA_DIR,
  # o ~/Library/Application Support/AndroidUSBToolkit (macOS), o ${XDG_DATA_HOME:-~/.local/share}/AndroidUSBToolkit.
  if ($script:IsWin) { return 'C:\AndroidUSBToolkit' }
  if ($env:AUBO_DATA_DIR) { return $env:AUBO_DATA_DIR }
  $h = if ($env:HOME) { $env:HOME } else { [System.IO.Path]::GetTempPath() }
  if ((Test-Path variable:IsMacOS) -and $IsMacOS) { return (Join-Path (Join-Path (Join-Path $h 'Library') 'Application Support') 'AndroidUSBToolkit') }
  $x = if ($env:XDG_DATA_HOME) { $env:XDG_DATA_HOME } else { Join-Path (Join-Path $h '.local') 'share' }
  return (Join-Path $x 'AndroidUSBToolkit')
}

function Resolve-ToolkitPath([string]$Path, [string]$Sub, [string]$Base) {
  # En Linux/macOS las rutas "C:\..." no son válidas: se usa la carpeta de datos del usuario (nunca la carpeta del kit).
  # $Base se conserva por compatibilidad de firma y ya no se usa.
  if (-not $script:IsWin -and $Path -like 'C:\*') { return (Join-Path (Get-AuboDataRoot) $Sub) }
  return $Path
}

function New-LogWriter([string]$LogDir, [string]$Prefix) {
  try {
    if (-not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
    return (Join-Path $LogDir ($Prefix + '_' + (Get-Date).ToString('yyyyMMdd_HHmmss') + '_' + $PID + '.log'))
  } catch { return $null }
}

function Write-Log([string]$Msg, [string]$Level = 'INFO') {
  $line = "[{0}] [{1}] {2}" -f (Get-Date).ToString("yyyy-MM-dd HH:mm:ss zzz"), $Level, $Msg
  Write-Output $line
  if ($script:LogFile) {
    try { [System.IO.File]::AppendAllText($script:LogFile, $line + "`n", $script:Utf8NoBom) } catch { }
  }
}

function ConvertTo-LlpValue($Value) {
  # LLP JSON (BUG-09): nunca null. null -> "" ; listas vacías se conservan como [].
  if ($null -eq $Value) { return '' }
  if ($Value -is [string] -or $Value -is [System.ValueType]) { return $Value }
  if ($Value -is [System.Collections.IDictionary]) {
    $o = [ordered]@{}
    foreach ($k in @($Value.Keys)) { $o[[string]$k] = ConvertTo-LlpValue $Value[$k] }
    return $o
  }
  if ($Value -is [System.Management.Automation.PSCustomObject]) {
    $o = [ordered]@{}
    foreach ($p in $Value.PSObject.Properties) { $o[$p.Name] = ConvertTo-LlpValue $p.Value }
    return $o
  }
  if ($Value -is [System.Collections.IEnumerable]) {
    $l = New-Object System.Collections.Generic.List[object]
    foreach ($x in $Value) { $l.Add((ConvertTo-LlpValue $x)) }
    return ,$l.ToArray()
  }
  return $Value
}

function Write-JsonFile([string]$Path, $Object, [int]$Depth = 12) {
  $json = (ConvertTo-LlpValue $Object) | ConvertTo-Json -Depth $Depth
  [System.IO.File]::WriteAllText($Path, $json + "`n", $script:Utf8NoBom)
}

function Write-TextFile([string]$Path, [string]$Text) {
  [System.IO.File]::WriteAllText($Path, $Text, $script:Utf8NoBom)
}

function Get-Sha256([string]$Path) {
  return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLower()
}

function Write-Sha256Sums([string]$Dir) {
  # Formato compatible con 'sha256sum -c': "<hash>  <ruta relativa>"
  $lines = New-Object System.Collections.Generic.List[string]
  Get-ChildItem -LiteralPath $Dir -Recurse -File | Where-Object { $_.Name -ne 'SHA256SUMS' } | Sort-Object FullName | ForEach-Object {
    $rel = $_.FullName.Substring($Dir.Length).TrimStart('\', '/') -replace '\\', '/'
    $lines.Add((Get-Sha256 $_.FullName) + '  ' + $rel)
  }
  Write-TextFile (Join-Path $Dir 'SHA256SUMS') (($lines -join "`n") + "`n")
}

function ConvertTo-SafeName([string]$s) {
  $r = [regex]::Replace($s, '[^A-Za-z0-9._+-]', '_')
  return $r
}

function Test-SafeArg([string]$s) {
  # Solo caracteres seguros para meter en un comando de shell del móvil (evita inyección).
  return ($s -match '^[A-Za-z0-9._:+/-]+$')
}

function Get-NowIso { return (Get-Date).ToString("yyyy-MM-ddTHH:mm:sszzz") }
function Get-TsFile { return ((Get-Date).ToString('yyyyMMdd_HHmmss') + '_' + $PID) }

# ---------- NO TOCAR: lista dura (no editable desde la config) ----------
$script:NoTocarExact = @(
  # Núcleo Android
  'android', 'com.android.systemui', 'com.android.settings', 'com.android.phone', 'com.android.providers.telephony',
  'com.android.providers.settings', 'com.android.providers.contacts', 'com.android.providers.media',
  'com.android.providers.media.module', 'com.android.providers.downloads', 'com.android.shell',
  'com.android.permissioncontroller', 'com.google.android.permissioncontroller', 'com.android.packageinstaller',
  'com.google.android.packageinstaller', 'com.android.bluetooth', 'com.android.nfc', 'com.android.server.telecom',
  'com.android.incallui', 'com.android.contacts', 'com.android.mms', 'com.android.keychain',
  'com.android.location.fused', 'com.android.networkstack', 'com.google.android.networkstack',
  'com.android.networkstack.tethering', 'com.android.externalstorage', 'com.android.se', 'com.android.dynsystem',
  # Google
  'com.google.android.gms', 'com.google.android.gsf', 'com.android.vending', 'com.google.android.webview',
  # Núcleo Xiaomi/HyperOS
  'com.miui.securitycenter', 'com.miui.securityadd', 'com.lbe.security.miui', 'com.xiaomi.finddevice',
  'com.miui.home', 'com.miui.system', 'com.miui.rom', 'com.xiaomi.xmsf', 'com.miui.powerkeeper',
  'com.xiaomi.joyose', 'com.xiaomi.misettings', 'com.xiaomi.micloud.sdk', 'com.android.updater',
  # Núcleo Samsung/One UI (BUG-04)
  'com.sec.android.app.launcher', 'com.samsung.android.knox.attestation', 'com.samsung.android.kgclient',
  'com.sec.android.app.secsetupwizard', 'com.samsung.android.providers.context',
  # Núcleo Google Pixel/AOSP (BUG-04)
  'com.google.android.apps.nexuslauncher', 'com.google.android.setupwizard', 'com.google.android.ext.services',
  'com.google.android.apps.pixelmigrate',
  # Otros lanzadores/núcleos comunes multi-OEM (BUG-04)
  'com.android.launcher3', 'com.google.android.ext.shared'
)
$script:NoTocarPrefijos = @('com.android.providers.', 'com.android.systemui', 'com.miui.systemui', 'com.google.android.networkstack')

# Integración aubo_core (F2): la lista por OEM de ../aubo_core/profiles/oem_profiles.json se SUMA a la lista dura.
$script:OemProfilesPath = Join-Path (Split-Path -Parent $PSScriptRoot) (Join-Path 'aubo_core' (Join-Path 'profiles' 'oem_profiles.json'))
$script:OemProfiles = $null
try { if (Test-Path -LiteralPath $script:OemProfilesPath) { $script:OemProfiles = Get-Content -LiteralPath $script:OemProfilesPath -Raw -Encoding UTF8 | ConvertFrom-Json } } catch { $script:OemProfiles = $null }
if ($script:OemProfiles) {
  foreach ($x in @($script:OemProfiles.no_tocar_comun.exactos)) { if ($script:NoTocarExact -notcontains ([string]$x).ToLower()) { $script:NoTocarExact += ([string]$x).ToLower() } }
  foreach ($pf in @($script:OemProfiles.perfiles)) {
    foreach ($x in @($pf.no_tocar_extra)) { if ($x -and $script:NoTocarExact -notcontains ([string]$x).ToLower()) { $script:NoTocarExact += ([string]$x).ToLower() } }
  }
}

function Test-NoTocar([string]$Pkg) {
  if (-not $Pkg) { return $true }
  $p = $Pkg.Trim().ToLower()
  if ($script:NoTocarExact -contains $p) { return $true }
  foreach ($pre in $script:NoTocarPrefijos) { if ($p.StartsWith($pre)) { return $true } }
  # Overlays/RRO por SEGMENTO del nombre (BUG-03: antes '*rro*' bloqueaba p. ej. com.carrot.app).
  foreach ($seg in ($p -split '\.')) {
    if ($seg -eq 'overlay' -or $seg -eq 'rro' -or $seg.EndsWith('overlay') -or $seg.StartsWith('rro_') -or $seg.EndsWith('_rro')) { return $true }
  }
  return $false
}

function Get-OemProfile([hashtable]$Props) {
  # Detección OEM/ROM (BUG-10). Usa las reglas de oem_profiles.json si está; si no, reglas internas equivalentes.
  $get = { param($k) if ($Props.ContainsKey($k)) { ([string]$Props[$k]).Trim() } else { '' } }
  if ($script:OemProfiles) {
    foreach ($pf in (@($script:OemProfiles.perfiles) | Sort-Object { [int]$_.prioridad })) {
      if ($pf.detectar.siempre -eq $true) { return [string]$pf.id }
      foreach ($r in @($pf.detectar.cualquiera)) {
        $v = & $get ([string]$r.prop)
        if ($r.no_vacio -eq $true -and $v) { return [string]$pf.id }
        if ($r.igual_ci -and $v -and $v.ToLower() -eq ([string]$r.igual_ci).ToLower()) { return [string]$pf.id }
      }
    }
  }
  if ((& $get 'ro.mi.os.version.name') -or (& $get 'ro.miui.ui.version.name')) { return 'xiaomi_hyperos' }
  if ((& $get 'ro.build.version.oneui') -or (& $get 'ro.product.manufacturer') -eq 'samsung') { return 'samsung_oneui' }
  if ((& $get 'ro.product.manufacturer').ToLower() -eq 'google') { return 'pixel_aosp' }
  return 'generic_android'
}

function Get-EvidenceCode([string]$Adb, [bool]$DatosDeMovil) {
  # Escala LLP: E0 sin herramientas · E1 solo entorno · E2 simulación (adb simulado) · E4 una ejecución con móvil real.
  # E5/E6 se reservan para replicación/validación sostenida y nunca los asigna un script.
  if (-not $Adb) { return 'E0' }
  $v = (Invoke-AdbRaw $Adb @('version')).Out
  if ($v -match '(?i)mock') { return 'E2' }
  if ($DatosDeMovil) { return 'E4' }
  return 'E1'
}

$script:PermisosRuntime = @('ACCESS_FINE_LOCATION', 'ACCESS_COARSE_LOCATION', 'ACCESS_BACKGROUND_LOCATION', 'CAMERA', 'RECORD_AUDIO',
  'READ_CONTACTS', 'WRITE_CONTACTS', 'GET_ACCOUNTS', 'READ_SMS', 'SEND_SMS', 'RECEIVE_SMS', 'READ_CALL_LOG', 'WRITE_CALL_LOG',
  'READ_PHONE_STATE', 'CALL_PHONE', 'POST_NOTIFICATIONS', 'READ_MEDIA_IMAGES', 'READ_MEDIA_VIDEO', 'READ_MEDIA_AUDIO',
  'READ_EXTERNAL_STORAGE', 'WRITE_EXTERNAL_STORAGE', 'BODY_SENSORS', 'ACTIVITY_RECOGNITION', 'NEARBY_WIFI_DEVICES',
  'BLUETOOTH_CONNECT', 'BLUETOOTH_SCAN', 'READ_CALENDAR', 'WRITE_CALENDAR')

function Get-GrantedPermsMap([string]$DumpText) {
  # 'dumpsys package packages' -> @{ paquete = [android.permission.X concedidos en tiempo de ejecución] }
  $map = @{}; $cur = $null
  foreach ($l in ($DumpText -split "`n")) {
    $m = [regex]::Match($l, '^\s*Package \[([^\]]+)\]')
    if ($m.Success) { $cur = $m.Groups[1].Value; if (-not $map.ContainsKey($cur)) { $map[$cur] = New-Object System.Collections.Generic.List[string] }; continue }
    if ($cur) {
      $pm = [regex]::Match($l, '(android\.permission\.([A-Z_]+)):\s*granted=true')
      if ($pm.Success -and ($script:PermisosRuntime -contains $pm.Groups[2].Value) -and -not $map[$cur].Contains($pm.Groups[1].Value)) { $map[$cur].Add($pm.Groups[1].Value) }
    }
  }
  return $map
}

function Get-RespaldoReciente([string]$RespaldoRoot, [string]$Serial, [double]$Horas = 24) {
  # Busca respaldo_<serial>_<yyyyMMdd_HHmmss>_<pid> más reciente; devuelve objeto o $null.
  if (-not (Test-Path -LiteralPath $RespaldoRoot)) { return $null }
  $safe = ConvertTo-SafeName $Serial
  $best = $null
  foreach ($d in (Get-ChildItem -LiteralPath $RespaldoRoot -Directory -ErrorAction SilentlyContinue)) {
    $m = [regex]::Match($d.Name, '^respaldo_' + [regex]::Escape($safe) + '_(\d{8}_\d{6})_\d+$')
    if (-not $m.Success) { continue }
    # además exigir respaldo.json (respaldo completo)
    if (-not (Test-Path -LiteralPath (Join-Path $d.FullName 'respaldo.json'))) { continue }
    $t = [datetime]::ParseExact($m.Groups[1].Value, 'yyyyMMdd_HHmmss', [Globalization.CultureInfo]::InvariantCulture)
    if ($null -eq $best -or $t -gt $best.Fecha) { $best = [pscustomobject]@{ Ruta = $d.FullName; Fecha = $t } }
  }
  if ($null -eq $best) { return $null }
  $edad = ((Get-Date) - $best.Fecha).TotalHours
  return [pscustomobject]@{ Ruta = $best.Ruta; Fecha = $best.Fecha; EdadHoras = [Math]::Round($edad, 2); Vigente = ($edad -le $Horas -and $edad -ge -1) }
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

function Get-AuboWifiConfig([string]$KitDir) {
  # Lee wifi_ip / wifi_puerto / perfil_transporte de ../config_sync.json (si existe). Nunca devuelve null.
  $r = [ordered]@{ wifi_ip = ''; wifi_puerto = '5555'; perfil_transporte = 'usb' }
  $p = Join-Path (Split-Path -Parent $KitDir) 'config_sync.json'
  if (Test-Path -LiteralPath $p) {
    try {
      $c = Get-Content -LiteralPath $p -Raw -Encoding UTF8 | ConvertFrom-Json
      if ($c.wifi_ip) { $r.wifi_ip = [string]$c.wifi_ip }
      if ($c.wifi_puerto) { $r.wifi_puerto = [string]$c.wifi_puerto }
      if ($c.perfil_transporte) { $r.perfil_transporte = [string]$c.perfil_transporte }
    } catch { }
  }
  return $r
}

# ---------- v3.1 · adbtop (opcional, diagnóstico avanzado; https://github.com/aabolfazl/adbtop, MIT) ----------
$script:AdbtopSugerencia = 'adbtop no está en el PATH (opcional). Instalación según su documentación: macOS "brew install aabolfazl/tap/adbtop"; Linux/macOS script oficial de releases; "cargo install adbtop"; Arch "pacman -S adbtop". Windows: PENDIENTE DE VERIFICACIÓN.'
function Invoke-ToolTimeout([string]$Exe, [string[]]$ToolArgs, [int]$Ms = 30000, [hashtable]$ExtraEnv = @{}) {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = $Exe
  $psi.Arguments = (($ToolArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' ')
  $psi.UseShellExecute = $false; $psi.RedirectStandardOutput = $true; $psi.RedirectStandardError = $true; $psi.CreateNoWindow = $true
  foreach ($k in $ExtraEnv.Keys) { $psi.EnvironmentVariables[$k] = [string]$ExtraEnv[$k] }
  $p = [System.Diagnostics.Process]::Start($psi)
  $tOut = $p.StandardOutput.ReadToEndAsync(); $tErr = $p.StandardError.ReadToEndAsync()
  if (-not $p.WaitForExit($Ms)) { try { $p.Kill() } catch { }; return @{ Code = 124; Out = ''; Err = 'timeout' } }
  $p.WaitForExit()
  return @{ Code = $p.ExitCode; Out = $tOut.Result; Err = $tErr.Result }
}
function Get-AdbtopReport([string]$Serial, [bool]$Simular, [string]$Paquete = '') {
  # Solo comandos sin interfaz y de lectura ('adbtop devices', 'adbtop snapshot -p <paquete>'); nunca la interfaz interactiva
  # ni 'adbtop agent install'. Ausente => disponible=false + sugerencia, sin fallar el diagnóstico.
  $cmd = Get-Command adbtop -ErrorAction SilentlyContinue | Select-Object -First 1
  $r = [ordered]@{ disponible = [bool]$cmd; ruta = ''; comandos = @(); ejecutado = $false; codigo = ''; salida = ''; error = ''; sugerencia = ''
                   nota = 'Herramienta externa opcional; sus opciones exactas y su uso por WiFi: PENDIENTE DE VERIFICACIÓN en hardware real.' }
  $argsList = @(, @('devices'))
  if ($Paquete) {
    if ($Paquete -match '\A[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+\z') { $argsList += , @('snapshot', '-p', $Paquete) }
    else { $r.error = 'nombre de paquete no válido para adbtop snapshot' }
  }
  $r.comandos = @($argsList | ForEach-Object { 'adbtop ' + ($_ -join ' ') })
  if (-not $cmd) { $r.sugerencia = $script:AdbtopSugerencia; return $r }
  $r.ruta = [string]$cmd.Source
  if ($Simular) { $r.salida = 'simulacion: adbtop no se ejecutó'; return $r }
  $r.ejecutado = $true
  $outs = @(); $codes = @()
  foreach ($a in $argsList) {
    $x = Invoke-ToolTimeout $r.ruta $a 30000 @{ ANDROID_SERIAL = $Serial }
    $codes += [string]$x.Code
    $o = ($x.Out + $(if ($x.Err) { ' ' + $x.Err } else { '' })).Trim()
    $outs += $o.Substring(0, [Math]::Min(4000, $o.Length))
  }
  $r.codigo = ($codes -join ',')
  $r.salida = ($outs -join "`n")
  return $r
}
