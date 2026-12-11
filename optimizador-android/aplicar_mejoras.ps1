<#
.SYNOPSIS
  aplicar_mejoras.ps1 - Aplica mejoras al Redmi por ADB según mejoras_config.json, con confirmación y respaldo previo.
.DESCRIPTION
  Autoría: Lázaro López Paz (con asistencia de IA)
  Licencia: MIT
  Reglas de seguridad: nada se aplica sin su confirmación explícita; respaldo primero; verificar antes; todo reversible.

  - Por defecto es SIMULACIÓN (DryRun): imprime los comandos exactos y no cambia nada.
  - Para aplicar de verdad: -Confirmar.
  - Solo procesa mejoras con "enabled": true en mejoras_config.json (todas vienen en false).
  - Se niega si no hay un respaldo (respaldo_redmi.ps1) de las últimas 24 h para ese serial.
  - Nunca toca paquetes de la lista NO TOCAR (lista dura en redmi_comun.ps1).
  - Guarda un manifiesto JSON de cambios aplicados (con comando de reversión) para revertir_mejoras.ps1.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\aplicar_mejoras.ps1
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\aplicar_mejoras.ps1 -Confirmar
#>
[CmdletBinding()]
param(
  [string]$Serial = "",
  [string]$Config = "",
  [switch]$Confirmar,
  [switch]$DryRun,
  [string]$Respaldos = "C:\AndroidUSBToolkit\respaldos",
  [string]$Cambios = "C:\AndroidUSBToolkit\cambios",
  [string]$LogDir = "C:\AndroidUSBToolkit\logs",
  [double]$HorasRespaldo = 24
)

$ErrorActionPreference = 'Continue'
$KitDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
. (Join-Path $KitDir 'redmi_comun.ps1')
if (-not $Config) { $Config = Join-Path $KitDir 'mejoras_config.json' }
$Respaldos = Resolve-ToolkitPath $Respaldos 'respaldos' $KitDir
$Cambios = Resolve-ToolkitPath $Cambios 'cambios' $KitDir
$LogDir = Resolve-ToolkitPath $LogDir 'logs' $KitDir
$script:LogFile = New-LogWriter $LogDir 'aplicar_mejoras'

$Aplicar = [bool]$Confirmar -and -not [bool]$DryRun
$ModoTxt = if ($Aplicar) { 'APLICAR (-Confirmar)' } else { 'SIMULACIÓN (DryRun, no cambia nada)' }

Write-Log "=== aplicar_mejoras inicio · modo: $ModoTxt ==="

$Adb = Find-Adb
if (-not $Adb) { Write-Log "adb no encontrado." 'ERROR'; exit 1 }
$Serial = Select-Serial $Adb $Serial
if (-not $Serial) { exit 1 }
Write-Log "Móvil: $Serial"

# ---------- config ----------
if (-not (Test-Path -LiteralPath $Config -PathType Leaf)) {
  Write-Log "No encuentro el archivo de configuración: $Config. No se hizo nada. Indicá uno existente con -Config <archivo.json> o usá mejoras_config.json junto al script." 'ERROR'
  exit 2
}
try { $cfg = Get-Content -LiteralPath $Config -Raw -Encoding UTF8 | ConvertFrom-Json }
catch { Write-Log "No se pudo leer la config: $Config ($_)" 'ERROR'; exit 2 }
$MetodoDebloat = if ($cfg.metodo_debloat) { [string]$cfg.metodo_debloat } else { 'desinstalar_usuario' }
$habilitadas = @($cfg.mejoras | Where-Object { $_.enabled -eq $true })
Write-Log ("Mejoras habilitadas en config: {0} de {1}" -f $habilitadas.Count, @($cfg.mejoras).Count)
if ($habilitadas.Count -eq 0) { Write-Log "No hay mejoras habilitadas (enabled=true). Nada que hacer."; exit 0 }

# ---------- respaldo obligatorio < 24 h ----------
$resp = Get-RespaldoReciente $Respaldos $Serial $HorasRespaldo
if ($null -eq $resp -or -not $resp.Vigente) {
  $det = if ($null -eq $resp) { "no hay respaldo para $Serial en $Respaldos" } else { "el último respaldo tiene $($resp.EdadHoras) h ($($resp.Ruta))" }
  if ($Aplicar) {
    Write-Log "RECHAZADO: se exige un respaldo de menos de $HorasRespaldo h. $det. Ejecutá primero respaldo_redmi.ps1." 'ERROR'
    exit 6
  }
  Write-Log "(simulación) AVISO: $det. Con -Confirmar se rechazaría. Ejecutá primero respaldo_redmi.ps1." 'AVISO'
} else {
  Write-Log "Respaldo vigente: $($resp.Ruta) ($($resp.EdadHoras) h)"
}

# ---------- utilidades ----------
function Get-SettingValue([string]$Ns, [string]$Key) {
  return ((Invoke-AdbShell $Adb $Serial "settings get $Ns $Key").Out).Trim()
}
function Get-AppOpMode([string]$Pkg, [string]$Op) {
  $out = (Invoke-AdbShell $Adb $Serial "cmd appops get $Pkg $Op").Out
  $m = [regex]::Match($out, [regex]::Escape($Op) + ':\s*(\w+)')
  if ($m.Success) { return $m.Groups[1].Value }
  if ($out -match 'No operations') { return 'default' }
  return 'desconocido'
}
function Test-PermGranted([string]$Pkg, [string]$Perm) {
  # BUG-01: comprobar si el permiso estaba concedido ANTES de revocarlo (solo así se puede revertir con pm grant).
  $out = (Invoke-AdbShell $Adb $Serial "dumpsys package $Pkg").Out
  return [bool]([regex]::IsMatch($out, '(?m)' + [regex]::Escape($Perm) + ':\s*granted=true'))
}
function Test-PkgPresent([string]$Pkg, [string]$ListText) {
  return [bool]([regex]::IsMatch($ListText, '(?m)^package:' + [regex]::Escape($Pkg) + '\s*$'))
}

$pkgEnabledNow = (Invoke-AdbShell $Adb $Serial 'pm list packages').Out          # instalados para el usuario
$pkgAllU = (Invoke-AdbShell $Adb $Serial 'pm list packages -u').Out             # incluye desinstalados para el usuario
$pkgDisabled = (Invoke-AdbShell $Adb $Serial 'pm list packages -d').Out

$CambiosLista = New-Object System.Collections.Generic.List[object]
$Informes = New-Object System.Collections.Generic.List[object]
$Bloqueados = New-Object System.Collections.Generic.List[object]
$Errores = New-Object System.Collections.Generic.List[string]
$ExitCode = 0

function Invoke-Change([string]$Id, [string]$Area, [string]$Tipo, [string]$Objetivo, [string]$Cmd, [string]$Revert, [hashtable]$Extra) {
  $entry = [ordered]@{
    id = $Id; area = $Area; tipo = $Tipo; objetivo = $Objetivo
    comando = "adb -s $Serial shell $Cmd"
    comando_revertir = $(if ($Revert) { "adb -s $Serial shell $Revert" } else { '' })
    ejecutado = $false; resultado = ''
  }
  if ($Extra) { foreach ($k in $Extra.Keys) { $entry[$k] = $Extra[$k] } }
  if (-not $Aplicar) {
    Write-Log "  (simulación) $Cmd"
    if ($Revert) { Write-Log "       revertir: $Revert" }
    $entry.resultado = 'simulado'
    $CambiosLista.Add($entry)
    return
  }
  Write-Log "  ejecutar: $Cmd"
  $r = Invoke-AdbShell $Adb $Serial $Cmd
  $txt = (($r.Out + ' ' + $r.Err) -replace '\s+', ' ').Trim()
  $ok = ($r.Code -eq 0) -and ($txt -notmatch '(?i)exception|failure|error|cannot')
  $entry.ejecutado = $true
  $entry.resultado = $(if ($ok) { 'ok' } else { "fallo: $txt" })
  if (-not $ok) {
    Write-Log "  FALLO: $txt" 'ERROR'
    $Errores.Add("$Id $Objetivo : $txt")
    $script:ExitCode = 2
  } else { Write-Log "  ok $(if ($txt) { "($txt)" })" }
  $CambiosLista.Add($entry)
}

function Add-Blocked([string]$Id, [string]$Pkg, [string]$Motivo) {
  Write-Log "  BLOQUEADO: $Pkg ($Motivo)" 'AVISO'
  $Bloqueados.Add([ordered]@{ id = $Id; paquete = $Pkg; motivo = $Motivo })
}

# ---------- procesar mejoras ----------
foreach ($mj in $habilitadas) {
  $id = [string]$mj.id; $area = [string]$mj.area; $tipo = [string]$mj.tipo
  Write-Log "-- [$area] $id : $($mj.descripcion) (riesgo $($mj.riesgo))"

  switch ($tipo) {
    'ajustes' {
      foreach ($a in @($mj.ajustes)) {
        $ns = [string]$a.namespace; $k = [string]$a.clave; $v = [string]$a.valor
        if (-not ((Test-SafeArg $ns) -and (Test-SafeArg $k) -and (Test-SafeArg $v))) { Add-Blocked $id "$ns/$k" 'caracteres no permitidos'; continue }
        $prev = Get-SettingValue $ns $k
        $rev = if ($prev -eq 'null' -or $prev -eq '') { "settings delete $ns $k" } else { "settings put $ns $k $prev" }
        Invoke-Change $id $area 'ajuste' "$ns/$k" "settings put $ns $k $v" $rev @{ valor_anterior = $prev; valor_nuevo = $v }
      }
    }
    'standby_bucket' {
      $bucket = [string]$mj.bucket
      if (@('active', 'working_set', 'frequent', 'rare', 'restricted') -notcontains $bucket) { Add-Blocked $id $bucket 'bucket no válido'; continue }
      foreach ($p in @($mj.paquetes)) {
        $p = [string]$p
        if (-not (Test-SafeArg $p)) { Add-Blocked $id $p 'caracteres no permitidos'; continue }
        if (Test-NoTocar $p) { Add-Blocked $id $p 'lista NO TOCAR'; continue }
        $prev = ((Invoke-AdbShell $Adb $Serial "am get-standby-bucket $p").Out).Trim()
        $names = @{ '5' = 'exempted'; '10' = 'active'; '20' = 'working_set'; '30' = 'frequent'; '40' = 'rare'; '45' = 'restricted'; '50' = 'never' }
        $prevName = if ($names.ContainsKey($prev)) { $names[$prev] } else { '' }
        $rev = if ($prevName -and $prevName -ne 'exempted' -and $prevName -ne 'never') { "am set-standby-bucket $p $prevName" } else { '' }
        Invoke-Change $id $area 'standby_bucket' $p "am set-standby-bucket $p $bucket" $rev @{ bucket_anterior = $prev; bucket_anterior_nombre = $prevName; bucket_nuevo = $bucket }
      }
      if (@($mj.paquetes).Count -eq 0) { Write-Log "  (sin paquetes en la lista: nada que hacer)" }
    }
    'appops' {
      $op = [string]$mj.op; $modo = [string]$mj.modo
      if (-not ((Test-SafeArg $op) -and @('allow', 'ignore', 'deny', 'default') -contains $modo)) { Add-Blocked $id "$op/$modo" 'op/modo no válido'; continue }
      foreach ($p in @($mj.paquetes)) {
        $p = [string]$p
        if (-not (Test-SafeArg $p)) { Add-Blocked $id $p 'caracteres no permitidos'; continue }
        if (Test-NoTocar $p) { Add-Blocked $id $p 'lista NO TOCAR'; continue }
        $prev = Get-AppOpMode $p $op
        $revMode = if (@('allow', 'ignore', 'deny', 'default') -contains $prev) { $prev } else { 'default' }
        Invoke-Change $id $area 'appops' "$p/$op" "cmd appops set $p $op $modo" "cmd appops set $p $op $revMode" @{ modo_anterior = $prev; modo_nuevo = $modo }
      }
      if (@($mj.paquetes).Count -eq 0) { Write-Log "  (sin paquetes en la lista: nada que hacer)" }
    }
    'trim_caches' {
      Invoke-Change $id $area 'trim_caches' 'cache' 'pm trim-caches 999G' '' @{ nota_reversion = 'No reversible; las cachés se regeneran con el uso. No borra archivos del usuario.' }
    }
    'informe_archivos' {
      $mb = if ($mj.umbral_mb) { [int]$mj.umbral_mb } else { 100 }
      $kb = $mb * 1024
      $r = Invoke-AdbShell $Adb $Serial "find /sdcard -type f -size +${kb}k -exec stat -c '%s|%n' {} + 2>/dev/null"
      $files = @()
      foreach ($l in ($r.Out -split "`n")) {
        $i = $l.IndexOf('|'); if ($i -lt 1) { continue }
        [int64]$sz = 0
        if ([int64]::TryParse($l.Substring(0, $i), [ref]$sz)) { $files += [pscustomobject]@{ bytes = $sz; ruta = $l.Substring($i + 1) } }
      }
      $grandes = @($files | Sort-Object bytes -Descending | Select-Object -First 50 | ForEach-Object { [ordered]@{ mb = [Math]::Round($_.bytes / 1MB, 1); ruta = $_.ruta } })
      # posibles duplicados: mismo tamaño y mismo nombre de archivo (heurística, no compara contenido)
      $all = Invoke-AdbShell $Adb $Serial "find /sdcard -type f -exec stat -c '%s|%n' {} + 2>/dev/null"
      $rows = @()
      foreach ($l in ($all.Out -split "`n")) {
        $i = $l.IndexOf('|'); if ($i -lt 1) { continue }
        [int64]$sz = 0
        if ([int64]::TryParse($l.Substring(0, $i), [ref]$sz) -and $sz -gt 0) {
          $ruta = $l.Substring($i + 1)
          $rows += [pscustomobject]@{ bytes = $sz; nombre = ($ruta -split '/')[-1]; ruta = $ruta }
        }
      }
      $dups = @($rows | Group-Object { "$($_.bytes)|$($_.nombre)" } | Where-Object { $_.Count -gt 1 } | ForEach-Object {
        [ordered]@{ nombre = $_.Group[0].nombre; bytes = $_.Group[0].bytes; copias = $_.Count; rutas = @($_.Group | ForEach-Object { $_.ruta }) }
      })
      $Informes.Add([ordered]@{ id = $id; tipo = 'informe_archivos'; umbral_mb = $mb; archivos_grandes = $grandes; posibles_duplicados = $dups; nota = 'Solo informe. Nunca se borran archivos del usuario automáticamente. Duplicados = mismo tamaño + mismo nombre (heurística).' })
      Write-Log ("  informe: {0} archivos > {1} MB · {2} grupos de posibles duplicados (solo informe)" -f $grandes.Count, $mb, $dups.Count)
    }
    'revocar_permiso' {
      foreach ($it in @($mj.items)) {
        $p = [string]$it.paquete; $perm = [string]$it.permiso
        if (-not ((Test-SafeArg $p) -and (Test-SafeArg $perm))) { Add-Blocked $id "$p/$perm" 'caracteres no permitidos'; continue }
        if (Test-NoTocar $p) { Add-Blocked $id $p 'lista NO TOCAR'; continue }
        $antes = Test-PermGranted $p $perm
        if (-not $antes) { Write-Log "  $p/$perm no estaba concedido: nada que revocar (y nada que conceder al revertir)"; continue }
        Invoke-Change $id $area 'revocar_permiso' "$p/$perm" "pm revoke --user 0 $p $perm" "pm grant --user 0 $p $perm" @{ concedido_antes = $true }
      }
      if (@($mj.items).Count -eq 0) { Write-Log "  (sin elementos en la lista: nada que hacer)" }
    }
    'debloat' {
      foreach ($p in @($mj.paquetes)) {
        $p = [string]$p
        if (-not (Test-SafeArg $p)) { Add-Blocked $id $p 'caracteres no permitidos'; continue }
        if (Test-NoTocar $p) { Add-Blocked $id $p 'lista NO TOCAR'; continue }
        if (-not (Test-PkgPresent $p $pkgAllU)) { Write-Log "  $p no está en el móvil: se omite" 'AVISO'; continue }
        if (-not (Test-PkgPresent $p $pkgEnabledNow)) { Write-Log "  $p ya está quitado para el usuario 0: se omite"; continue }
        if ($MetodoDebloat -eq 'deshabilitar') {
          Invoke-Change $id $area 'debloat_deshabilitar' $p "pm disable-user --user 0 $p" "pm enable $p" @{ nota = 'HyperOS suele bloquear disable-user en apps del sistema.' }
        } else {
          Invoke-Change $id $area 'debloat_desinstalar_usuario' $p "pm uninstall -k --user 0 $p" "cmd package install-existing --user 0 $p" @{ nota = 'Quita la app solo para el usuario 0; el APK queda en la partición del sistema.' }
        }
      }
      if (@($mj.paquetes).Count -eq 0) { Write-Log "  (sin paquetes en la lista: nada que hacer)" }
    }
    'informe_seguridad' {
      $g = { param($p) ((Invoke-AdbShell $Adb $Serial "getprop $p").Out).Trim() }
      $info = [ordered]@{
        id = $id; tipo = 'informe_seguridad'
        parche_seguridad = & $g 'ro.build.version.security_patch'
        cifrado_estado = & $g 'ro.crypto.state'
        cifrado_tipo = & $g 'ro.crypto.type'
        depuracion_usb = ((Invoke-AdbShell $Adb $Serial 'settings get global adb_enabled').Out).Trim()
        origenes_desconocidos_global = ((Invoke-AdbShell $Adb $Serial 'settings get secure install_non_market_apps').Out).Trim()
        arranque_verificado = & $g 'ro.boot.verifiedbootstate'
        recomendacion = 'Cuando termines, desactivá Depuración USB en el móvil: Ajustes > Ajustes adicionales > Opciones de desarrollador > Depuración USB.'
      }
      $Informes.Add($info)
      Write-Log ("  informe seguridad: parche={0} cifrado={1}/{2} depuracion_usb={3}" -f $info.parche_seguridad, $info.cifrado_estado, $info.cifrado_tipo, $info.depuracion_usb)
    }
    default { Write-Log "  tipo desconocido '$tipo': se omite" 'AVISO' }
  }
}

# ---------- manifiesto ----------
$Ts = Get-TsFile
$manifest = [ordered]@{
  tipo = 'redmi-cambios-aplicados'
  v = '3.0'
  ts = Get-NowIso
  autoria = 'Autoría: Lázaro López Paz (con asistencia de IA)'
  serial = $Serial
  modo = $(if ($Aplicar) { 'aplicado' } else { 'simulacion' })
  respaldo_usado = $(if ($resp) { $resp.Ruta } else { '' })
  metodo_debloat = $MetodoDebloat
  cambios = @($CambiosLista.ToArray())
  bloqueados_no_tocar = @($Bloqueados.ToArray())
  informes = @($Informes.ToArray())
  errores = @($Errores.ToArray())
  revertido = $false
}
if ($Aplicar) {
  $dir = Join-Path $Cambios (ConvertTo-SafeName $Serial)
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $mp = Join-Path $dir ("cambios_" + (ConvertTo-SafeName $Serial) + "_" + $Ts + ".json")
  Write-JsonFile $mp $manifest
  Write-Log "Manifiesto de cambios: $mp"
} else {
  Write-Log "(simulación) No se escribe manifiesto de cambios."
}
Write-Log ("Resumen: cambios={0} bloqueados={1} informes={2} errores={3}" -f $CambiosLista.Count, $Bloqueados.Count, $Informes.Count, $Errores.Count)
Write-Log "=== aplicar_mejoras fin (código $ExitCode) ==="
exit $ExitCode
