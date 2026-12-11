<#
.SYNOPSIS
  backup_sync.ps1 - Backup incremental por ADB de móviles Android (Windows PowerShell 5.1+ / PowerShell 7)
.DESCRIPTION
  Autoría: Lázaro López Paz (con asistencia de IA)
  Licencia: MIT
  - Copia (adb pull) las carpetas listadas en config_sync.json desde cada móvil autorizado.
  - Destino: <destino_local>/<modelo>_<serial>/<categoria>/...
  - Incremental: omite archivos locales que ya existen con el mismo tamaño (-Modo tamano, defecto) o con el mismo
    tamaño y fecha ±2 s (-Modo tamano_mtime, detecta ediciones de igual tamaño). También "modo_incremental" en la config.
  - Nombres repetidos tras adaptarlos a Windows: sufijo '~<hash6>' determinista (no se pisan copias).
  - Destino relativo: Windows = junto al script (como antes); Linux/macOS = carpeta de datos del usuario (nunca el kit).
  - Códigos de salida: 0 ok · 1 entorno/config · 2 error de listado/copia ADB · 3 ningún móvil autorizado · 4 error de rclone
  - Si un archivo local existe con otro tamaño, se reemplaza la copia LOCAL (nunca el móvil).
  - NUNCA borra ni modifica nada en el móvil (solo usa 'adb shell find/stat' y 'adb pull').
  - Opcional: sube la carpeta local a Google Drive con 'rclone copy' (no borra en Drive).
  - v3.1 · WiFi ADB: -Wifi (o -PerfilTransporte wireless, o "perfil_transporte": "wireless" en la config) ejecuta
    'adb tcpip <puerto>' (por USB; pone adbd del móvil en modo TCP hasta reiniciar, no toca datos) + 'adb connect <ip>:<puerto>'
    y respalda SOLO ese móvil por WiFi. IP/puerto: -WifiIp/-WifiPuerto o "wifi_ip"/"wifi_puerto" en la config (puerto 5555 por defecto).
    -WifiSinTcpip: solo 'adb connect' (móvil ya en modo TCP). Con -DryRun solo se informan los comandos previstos.
    IP/host o puerto no válidos => código 1 (validación estricta, sin inyección). Bluetooth NO sirve para ADB.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\backup_sync.ps1
.EXAMPLE
  pwsh -File ./backup_sync.ps1 -Serial MOCK001 -DryRun
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\backup_sync.ps1 -Wifi -WifiIp 192.0.2.10 -DryRun
#>
[CmdletBinding()]
param(
  [string]$Config = "",
  [string]$Serial = "",
  [switch]$DryRun,
  [string]$Modo = "",
  [switch]$Wifi,
  [string]$WifiIp = "",
  [string]$WifiPuerto = "",
  [string]$PerfilTransporte = "",
  [switch]$WifiSinTcpip
)

$ErrorActionPreference = 'Continue'
$ScriptDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
if (-not $Config) { $Config = Join-Path $ScriptDir 'config_sync.json' }
if (-not (Test-Path -LiteralPath $Config)) { Write-Error "No encuentro la configuración: $Config"; exit 1 }

$now = Get-Date
$TsFile = $now.ToString('yyyyMMdd_HHmmss') + '_' + $PID
$TsIso = $now.ToString("yyyy-MM-ddTHH:mm:sszzz")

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

function Invoke-AdbRaw([string]$Adb, [string[]]$AdbArgs) {
  # Ejecuta adb capturando stdout/stderr como bytes -> texto UTF-8 (evita que PowerShell
  # recodifique o convierta saltos de línea). Devuelve @{ Code; Out; Err }.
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

$AdbPath = Find-Tool 'adb'
if (-not $AdbPath) { Write-Error "adb no encontrado. Instalá Android SDK Platform-Tools (ver GUIA_VINCULACION.md)."; exit 1 }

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

# ---------- config ----------
try {
  $cfg = Get-Content -LiteralPath $Config -Raw -Encoding UTF8 | ConvertFrom-Json
} catch { Write-Error "config_sync.json inválido: $_"; exit 1 }

$DestCfg = if ($cfg.destino_local) { [string]$cfg.destino_local } else { 'AndroidUSB_Dispositivos' }
if ([System.IO.Path]::IsPathRooted($DestCfg)) { $DestRoot = $DestCfg }
elseif ($env:OS -eq 'Windows_NT') { $DestRoot = Join-Path $ScriptDir $DestCfg }
else { $DestRoot = Join-Path (Get-AuboDataRoot) $DestCfg }   # BUG-12
if (-not $Modo) { $Modo = if ($cfg.modo_incremental) { [string]$cfg.modo_incremental } else { 'tamano' } }
if (@('tamano', 'tamano_mtime') -notcontains $Modo) { Write-Error "Modo incremental no válido: $Modo (tamano|tamano_mtime)"; exit 1 }
$StatFmt = if ($Modo -eq 'tamano_mtime') { '%s|%Y|%n' } else { '%s|%n' }
$IsMock = ((Invoke-AdbRaw $AdbPath @('version')).Out -match '(?i)mock')
$Origenes = @($cfg.origenes)
if ($Origenes.Count -eq 0) { Write-Error "config_sync.json no tiene 'origenes'."; exit 1 }
if (-not (Test-Path -LiteralPath $DestRoot)) { New-Item -ItemType Directory -Path $DestRoot -Force | Out-Null }

$Pend = New-Object System.Collections.Generic.List[string]

# ---------- transporte (v3.1): usb | wireless ----------
if (-not $PerfilTransporte) { $PerfilTransporte = if ($cfg.perfil_transporte) { [string]$cfg.perfil_transporte } else { 'usb' } }
if ($Wifi) { $PerfilTransporte = 'wireless' }
if (@('usb', 'wireless') -notcontains $PerfilTransporte) { Write-Error "perfil_transporte no válido: $PerfilTransporte (usb|wireless)"; exit 1 }
$Transporte = [ordered]@{ perfil = $PerfilTransporte; objetivo = ''; comandos = @(); ejecutado = $false; conectado = $false; resultado = ''; error = '' }
if ($PerfilTransporte -eq 'wireless') {
  if (-not $WifiIp) { $WifiIp = [string]$cfg.wifi_ip }
  if (-not $WifiPuerto) { $WifiPuerto = if ($cfg.wifi_puerto) { [string]$cfg.wifi_puerto } else { '5555' } }
  if (-not $WifiIp) { Write-Error "Perfil wireless sin IP: usá -WifiIp o "wifi_ip" en config_sync.json"; exit 1 }
  if (-not (Test-AuboWifiHost $WifiIp)) { Write-Error "IP/host WiFi no válido: se esperaba IPv4 o nombre de host"; exit 1 }
  if (-not (Test-AuboWifiPort $WifiPuerto)) { Write-Error "Puerto WiFi no válido (1-65535)"; exit 1 }
  $Transporte = Invoke-AuboWifiConnect $AdbPath $WifiIp $WifiPuerto $Serial ([bool]$DryRun) ([bool]$WifiSinTcpip) $IsMock
  foreach ($c in $Transporte.comandos) { Write-Output ($(if ($DryRun) { "(dry-run) WiFi: se ejecutaría: $c" } else { "WiFi: $c" })) }
  if ($Transporte.resultado) { Write-Output "WiFi: $($Transporte.resultado)" }
  if ($Transporte.error) { Write-Output "WiFi AVISO: $($Transporte.error)"; $Pend.Add("WiFi ADB: $($Transporte.error)") }
  if ($DryRun -and -not $Transporte.conectado) { $Pend.Add("WiFi ADB en simulación: no se conectó a $($Transporte.objetivo); solo se respalda si ya figura en 'adb devices'") }
  $Serial = $Transporte.objetivo   # respaldar solo el móvil por WiFi (evita duplicar el mismo móvil por USB)
}

# ---------- dispositivos ----------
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
  if ($st -eq 'device') { $Serials.Add($s) } else { $Pend.Add("Dispositivo $s en estado '$st' (no se respalda)") }
}
if ($Serials.Count -eq 0) { $Pend.Add("Ningún dispositivo autorizado por ADB") }

$Devs = New-Object System.Collections.Generic.List[object]
[int64]$TCopied = 0; [int64]$TSkipped = 0; [int64]$TUpdated = 0; [int64]$TErrors = 0; [int64]$TBytes = 0

foreach ($s in $Serials) {
  $model = ((Invoke-AdbRaw $AdbPath @('-s', $s, 'shell', 'getprop', 'ro.product.model')).Out).Trim()
  if (-not $model) { $model = 'Android' }
  $devDir = Join-Path $DestRoot ((ConvertTo-SafeName $model) + '_' + (ConvertTo-SafeName $s))
  Write-Output "== Dispositivo $s ($model) -> $devDir"
  $cats = New-Object System.Collections.Generic.List[object]
  $errs = New-Object System.Collections.Generic.List[object]
  $warns = New-Object System.Collections.Generic.List[object]

  foreach ($o in $Origenes) {
    $cat = [string]$o.categoria
    $src = ([string]$o.ruta).TrimEnd('/')
    $remoteCmd = "find '$src' -type f -exec stat -c '$StatFmt' {} +"
    $r = Invoke-AdbRaw $AdbPath @('-s', $s, 'shell', $remoteCmd)
    if ($r.Code -ne 0) {
      $msg = ($r.Err -replace "[\r\n]+", ' ').Trim()
      Write-Output "  [$cat] ERROR listando ${src}: $msg"
      $errs.Add([ordered]@{ categoria = $cat; ruta = $src; detalle = "no se pudo listar: $msg" })
      $TErrors++
      continue
    }
    [int]$nCopied = 0; [int]$nSkipped = 0; [int]$nUpdated = 0; [int]$nErr = 0
    $sepB = [string][System.IO.Path]::DirectorySeparatorChar
    $catDir = Join-Path $devDir (ConvertTo-SafeName $cat)
    foreach ($e in (Get-IncrementalPlan $r.Out $src $catDir $Modo $sepB)) {
      $rel = $e.Rel; $rpath = $e.RPath; $rsize = $e.Size; $lpath = $e.LPath; $action = $e.Accion
      if ($e.Renombrado) {
        $warns.Add([ordered]@{ categoria = $cat; ruta = $rpath; detalle = "nombre no válido en Windows o repetido: copia local como $($e.RelLocal)" })
        Write-Output "  [$cat] AVISO nombre adaptado para Windows: $rel -> $($e.RelLocal)"
      }
      if ($action -eq 'omitir') { $nSkipped++; continue }
      if ($DryRun) {
        Write-Output "  [$cat] (dry-run) ${action}: $rel ($rsize bytes)"
        if ($action -eq 'copiar') { $nCopied++ } else { $nUpdated++ }
        continue
      }
      $parent = Split-Path -Parent $lpath
      if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
      $pr = Invoke-AdbRaw $AdbPath @('-s', $s, 'pull', '-a', $rpath, $lpath)
      if ($pr.Code -eq 0 -and (Test-Path -LiteralPath $lpath -PathType Leaf)) {
        $got = (Get-Item -LiteralPath $lpath -Force).Length
        if ($got -ne $rsize) {
          $warns.Add([ordered]@{ categoria = $cat; ruta = $rpath; detalle = "tamaño distinto tras copiar (móvil=$rsize, local=$got)" })
        }
        if ($action -eq 'copiar') { $nCopied++ } else { $nUpdated++ }
        $TBytes += $rsize
      } else {
        $msg = (($pr.Err + ' ' + $pr.Out) -replace "[\r\n]+", ' ').Trim()
        $errs.Add([ordered]@{ categoria = $cat; ruta = $rpath; detalle = "fallo adb pull: $msg" })
        $nErr++
        if ($action -eq 'copiar' -and (Test-Path -LiteralPath $lpath -PathType Leaf)) {
          Remove-Item -LiteralPath $lpath -Force   # solo copia local incompleta; nunca el móvil
        }
      }
    }
    $cats.Add([ordered]@{ categoria = $cat; origen = $src; copiados = $nCopied; omitidos_mismo_tamano = $nSkipped; actualizados = $nUpdated; errores = $nErr })
    $TCopied += $nCopied; $TSkipped += $nSkipped; $TUpdated += $nUpdated; $TErrors += $nErr
    Write-Output "  [$cat] copiados=$nCopied actualizados=$nUpdated omitidos(mismo tamaño)=$nSkipped errores=$nErr"
  }
  $Devs.Add([ordered]@{ serial = $s; modelo = $model; destino = $devDir; categorias = @($cats.ToArray()); avisos = @($warns.ToArray()); errores = @($errs.ToArray()) })
}

# ---------- rclone (opcional) ----------
$RcStatus = 'deshabilitado en config_sync.json'
$RcFailed = $false
$rc = $cfg.rclone
if ($rc -and $rc.habilitado -eq $true) {
  $rcRemote = [string]$rc.remoto
  $rcFolder = if ($rc.carpeta_remota) { [string]$rc.carpeta_remota } else { 'AndroidUSB-Backups' }
  $rclone = Get-Command rclone -ErrorAction SilentlyContinue | Select-Object -First 1
  if (-not $rclone) {
    $RcStatus = 'PENDIENTE DE VERIFICACIÓN: rclone no instalado'
  } elseif (-not $rcRemote -or $rcRemote -eq 'NOMBRE_REMOTO') {
    $RcStatus = 'PENDIENTE DE VERIFICACIÓN: falta nombre del remoto rclone en config_sync.json'
  } else {
    $remotes = @(& $rclone.Source listremotes 2>$null | ForEach-Object { "$_".Trim() })
    if ($remotes -notcontains "${rcRemote}:") {
      $RcStatus = "PENDIENTE DE VERIFICACIÓN: el remoto '$rcRemote' no está configurado (rclone config)"
    } elseif ($DryRun) {
      $RcStatus = "dry-run: se ejecutaría rclone copy a ${rcRemote}:${rcFolder}"
    } else {
      $log = & $rclone.Source copy $DestRoot "${rcRemote}:${rcFolder}" --exclude 'manifest_*.json' 2>&1
      if ($LASTEXITCODE -eq 0) { $RcStatus = "ok: rclone copy -> ${rcRemote}:${rcFolder}" }
      else { $RcFailed = $true; $RcStatus = "error rclone: " + ((($log | ForEach-Object { "$_" }) -join ' ').Substring(0, [Math]::Min(300, (($log | ForEach-Object { "$_" }) -join ' ').Length))) }
    }
  }
}
$Pend.Add("Subida a Google Drive 'AndroidUSB-Backups' vía rclone: $RcStatus")
Write-Output "rclone: $RcStatus"

# ---------- manifiesto ----------
# Escala LLP: E1 sin móvil · E2 adb simulado · E4 una ejecución con móvil real (E5/E6 solo con replicación sostenida)
$Evid = if ($Serials.Count -eq 0) { 'E1' } elseif ($IsMock) { 'E2' } else { 'E4' }
$manifest = [ordered]@{
  tipo = 'usb-backup-manifest'
  v = '3.1'
  ts = $TsIso
  autoria = 'Autoría: Lázaro López Paz (con asistencia de IA)'
  dry_run = [bool]$DryRun
  destino_local = $DestRoot
  modo_incremental = $Modo
  transporte = $Transporte
  dispositivos = @($Devs.ToArray())
  totales = [ordered]@{ copiados = $TCopied; omitidos_mismo_tamano = $TSkipped; actualizados = $TUpdated; errores = $TErrors; bytes_copiados = $TBytes }
  rclone = [ordered]@{ estado = $RcStatus }
  borrado_en_movil = $false
  evidencia = $Evid
  pendiente = @($Pend.ToArray())
}
$ManifestPath = Join-Path $DestRoot "manifest_$TsFile.json"
$json = $manifest | ConvertTo-Json -Depth 10 -Compress
[System.IO.File]::WriteAllText($ManifestPath, $json + "`n", (New-Object System.Text.UTF8Encoding($false)))
Write-Output "Manifiesto: $ManifestPath"
Write-Output "Totales: copiados=$TCopied actualizados=$TUpdated omitidos=$TSkipped errores=$TErrors bytes=$TBytes"
# ---------- código de salida (BUG-07) ----------
if ($Serials.Count -eq 0) { exit 3 }
if ($TErrors -gt 0) { exit 2 }
if ($RcFailed) { exit 4 }
exit 0
