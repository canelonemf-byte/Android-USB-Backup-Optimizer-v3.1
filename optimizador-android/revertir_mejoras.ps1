<#
.SYNOPSIS
  revertir_mejoras.ps1 - Revierte mejoras aplicadas al Redmi usando el manifiesto de cambios o el respaldo.
.DESCRIPTION
  Autoría: Lázaro López Paz (con asistencia de IA)
  Licencia: MIT
  - Por defecto SIMULACIÓN (DryRun): imprime los comandos inversos exactos.
  - Para revertir de verdad: -Confirmar.
  - Fuente 1 (defecto): manifiesto de cambios aplicados (cambios_<serial>_<ts>.json) -> usa su "comando_revertir".
  - Fuente 2: -DesdeRespaldo <carpeta respaldo_...> -> restaura settings (global/system/secure) que difieran
    del respaldo, rehabilita paquetes deshabilitados, reinstala para el usuario 0 SOLO los que estaban instalados
    al hacer el respaldo y restaura standby buckets, RUN_ANY_IN_BACKGROUND y permisos de ejecución (estado_apps.json).
  - Permisos: solo se vuelve a conceder un permiso si el manifiesto registra que estaba concedido antes.
  - Nunca toca paquetes de la lista NO TOCAR.
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\revertir_mejoras.ps1
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\revertir_mejoras.ps1 -Manifiesto C:\AndroidUSBToolkit\cambios\ABC\cambios_ABC_20261210_120000_1.json -Confirmar
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\revertir_mejoras.ps1 -DesdeRespaldo C:\AndroidUSBToolkit\respaldos\respaldo_ABC_20261210_110000_1 -Confirmar
#>
[CmdletBinding()]
param(
  [string]$Serial = "",
  [string]$Manifiesto = "",
  [string]$DesdeRespaldo = "",
  [switch]$Confirmar,
  [switch]$DryRun,
  [string]$Cambios = "C:\AndroidUSBToolkit\cambios",
  [string]$LogDir = "C:\AndroidUSBToolkit\logs"
)

$ErrorActionPreference = 'Continue'
$KitDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
. (Join-Path $KitDir 'redmi_comun.ps1')
$Cambios = Resolve-ToolkitPath $Cambios 'cambios' $KitDir
$LogDir = Resolve-ToolkitPath $LogDir 'logs' $KitDir
$script:LogFile = New-LogWriter $LogDir 'revertir_mejoras'
$Aplicar = [bool]$Confirmar -and -not [bool]$DryRun

Write-Log ("=== revertir_mejoras inicio · modo: {0} ===" -f $(if ($Aplicar) { 'REVERTIR (-Confirmar)' } else { 'SIMULACIÓN (DryRun)' }))

$Adb = Find-Adb
if (-not $Adb) { Write-Log "adb no encontrado." 'ERROR'; exit 1 }

$Plan = New-Object System.Collections.Generic.List[object]
$ExitCode = 0

function Parse-Settings([string]$Path) {
  $h = @{}
  if (Test-Path -LiteralPath $Path) {
    foreach ($l in (Get-Content -LiteralPath $Path -Encoding UTF8)) {
      $i = $l.IndexOf('=')
      if ($i -gt 0) { $h[$l.Substring(0, $i)] = $l.Substring($i + 1) }
    }
  }
  return $h
}
function Parse-Pkgs([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path)) { return @() }
  return @(Get-Content -LiteralPath $Path -Encoding UTF8 | ForEach-Object { $_.Trim() } | Where-Object { $_ -like 'package:*' } | ForEach-Object {
    $x = $_ -replace '^package:', ''
    if ($x -match '^(.+)=([^=]+)$') { $Matches[2] } else { $x }
  })
}

if ($DesdeRespaldo) {
  # ---------- fuente: respaldo ----------
  if (-not (Test-Path -LiteralPath (Join-Path $DesdeRespaldo 'respaldo.json'))) { Write-Log "No es una carpeta de respaldo válida: $DesdeRespaldo" 'ERROR'; exit 2 }
  $meta = Get-Content -LiteralPath (Join-Path $DesdeRespaldo 'respaldo.json') -Raw -Encoding UTF8 | ConvertFrom-Json
  if (-not $Serial) { $Serial = [string]$meta.serial }
  $Serial = Select-Serial $Adb $Serial
  if (-not $Serial) { exit 1 }
  Write-Log "Fuente: respaldo $DesdeRespaldo (serial $($meta.serial))"
  if ([string]$meta.serial -ne $Serial) { Write-Log "El respaldo es de otro serial ($($meta.serial) ≠ $Serial). Se rechaza." 'ERROR'; exit 2 }

  foreach ($ns in @('global', 'system', 'secure')) {
    $old = Parse-Settings (Join-Path $DesdeRespaldo "settings_$ns.txt")
    $cur = @{}
    foreach ($l in ((Invoke-AdbShell $Adb $Serial "settings list $ns").Out -split "`n")) {
      $i = $l.IndexOf('='); if ($i -gt 0) { $cur[$l.Substring(0, $i)] = $l.Substring($i + 1) }
    }
    foreach ($k in $old.Keys) {
      if (-not (Test-SafeArg $k)) { continue }
      $ov = [string]$old[$k]
      $cv = if ($cur.ContainsKey($k)) { [string]$cur[$k] } else { $null }
      if ($cv -ne $ov) {
        if ($ov -eq '' ) { $cmd = "settings delete $ns $k" }
        elseif (-not (Test-SafeArg $ov)) { Write-Log "  ${ns}/${k}: valor con caracteres especiales, se omite (restaurar a mano)" 'AVISO'; continue }
        else { $cmd = "settings put $ns $k $ov" }
        $Plan.Add([ordered]@{ tipo = 'ajuste'; objetivo = "$ns/$k"; comando = $cmd; valor_actual = $(if ($null -eq $cv) { '' } else { $cv }); valor_respaldo = $ov })
      }
    }
    # ajustes añadidos después del respaldo: solo se propone borrarlos si el kit los gestiona (animaciones)
    foreach ($k in $cur.Keys) {
      if (-not $old.ContainsKey($k) -and $ns -eq 'global' -and $k -in @('window_animation_scale', 'transition_animation_scale', 'animator_duration_scale')) {
        $Plan.Add([ordered]@{ tipo = 'ajuste'; objetivo = "$ns/$k"; comando = "settings delete $ns $k"; valor_actual = [string]$cur[$k]; valor_respaldo = '' })
      }
    }
  }
  # paquetes
  $oldAll = Parse-Pkgs (Join-Path $DesdeRespaldo 'paquetes_todos_u.txt')
  $oldDis = Parse-Pkgs (Join-Path $DesdeRespaldo 'paquetes_deshabilitados_d.txt')
  # BUG-02: instalados para el usuario al hacer el respaldo (los ya quitados antes NO se reinstalan)
  if (Test-Path -LiteralPath (Join-Path $DesdeRespaldo 'paquetes_instalados.txt')) {
    $oldInstalled = @(Parse-Pkgs (Join-Path $DesdeRespaldo 'paquetes_instalados.txt'))
  } else {
    $oldInstalled = @(@(Parse-Pkgs (Join-Path $DesdeRespaldo 'paquetes_habilitados_e.txt')) + @($oldDis) | Sort-Object -Unique)
    Write-Log "  Respaldo antiguo sin paquetes_instalados.txt: se usa habilitados (-e) + deshabilitados (-d)." 'AVISO'
  }
}

# helper para texto
function Parse-Pkgs-FromText([string]$Text) {
  return @($Text -split "`n" | ForEach-Object { $_.Trim() } | Where-Object { $_ -like 'package:*' } | ForEach-Object { $_ -replace '^package:', '' })
}

if ($DesdeRespaldo) {
  $curInstalled = Parse-Pkgs-FromText ((Invoke-AdbShell $Adb $Serial 'pm list packages').Out)
  $curDis = Parse-Pkgs-FromText ((Invoke-AdbShell $Adb $Serial 'pm list packages -d').Out)
  foreach ($p in $oldInstalled) {
    if (-not (Test-SafeArg $p)) { continue }
    if ($curInstalled -notcontains $p) {
      if (Test-NoTocar $p) { Write-Log "  $p quitado pero está en NO TOCAR: se informa, no se toca" 'AVISO'; continue }
      $Plan.Add([ordered]@{ tipo = 'reinstalar_usuario'; objetivo = $p; comando = "cmd package install-existing --user 0 $p" })
    }
  }
  foreach ($p in $curDis) {
    if ($oldDis -notcontains $p -and -not (Test-NoTocar $p)) {
      $Plan.Add([ordered]@{ tipo = 'habilitar'; objetivo = $p; comando = "pm enable $p" })
    }
  }
  # BUG-02: standby buckets, appops y permisos de ejecución desde estado_apps.json
  $estPath = Join-Path $DesdeRespaldo 'estado_apps.json'
  if (Test-Path -LiteralPath $estPath) {
    $est = Get-Content -LiteralPath $estPath -Raw -Encoding UTF8 | ConvertFrom-Json
    $names = @{ '10' = 'active'; '20' = 'working_set'; '30' = 'frequent'; '40' = 'rare'; '45' = 'restricted' }
    $curPerms = Get-GrantedPermsMap ((Invoke-AdbShell $Adb $Serial 'dumpsys package packages').Out)
    foreach ($prop in $est.apps.PSObject.Properties) {
      $p = $prop.Name; $a = $prop.Value
      if (-not (Test-SafeArg $p) -or (Test-NoTocar $p)) { continue }
      $bOld = [string]$a.standby_bucket
      $bCur = ((Invoke-AdbShell $Adb $Serial "am get-standby-bucket $p").Out).Trim()
      if ($bOld -and $bOld -ne $bCur -and $names.ContainsKey($bOld)) {
        $Plan.Add([ordered]@{ tipo = 'standby_bucket'; objetivo = $p; comando = "am set-standby-bucket $p $($names[$bOld])" })
      }
      $aoOld = [string]$a.run_any_in_background
      $ao = (Invoke-AdbShell $Adb $Serial "cmd appops get $p RUN_ANY_IN_BACKGROUND").Out
      $mo = [regex]::Match($ao, 'RUN_ANY_IN_BACKGROUND:\s*(\w+)')
      $aoCur = if ($mo.Success) { $mo.Groups[1].Value } else { 'default' }
      if ($aoOld -and $aoOld -ne $aoCur -and @('allow', 'ignore', 'deny', 'default') -contains $aoOld) {
        $Plan.Add([ordered]@{ tipo = 'appops'; objetivo = "$p/RUN_ANY_IN_BACKGROUND"; comando = "cmd appops set $p RUN_ANY_IN_BACKGROUND $aoOld" })
      }
      $pOld = @($a.permisos_concedidos | Where-Object { $_ })
      $pCur = if ($curPerms.ContainsKey($p)) { @($curPerms[$p]) } else { @() }
      foreach ($perm in $pOld) { if ($pCur -notcontains $perm -and (Test-SafeArg $perm)) { $Plan.Add([ordered]@{ tipo = 'permiso_conceder'; objetivo = "$p/$perm"; comando = "pm grant --user 0 $p $perm" }) } }
      foreach ($perm in $pCur) { if ($pOld -notcontains $perm -and (Test-SafeArg $perm)) { $Plan.Add([ordered]@{ tipo = 'permiso_revocar'; objetivo = "$p/$perm"; comando = "pm revoke --user 0 $p $perm" }) } }
    }
  } else {
    Write-Log "  Respaldo sin estado_apps.json (versión anterior): standby buckets, appops y permisos no se restauran." 'AVISO'
  }
} else {
  # ---------- fuente: manifiesto ----------
  if (-not $Manifiesto) {
    $cands = @()
    if (Test-Path -LiteralPath $Cambios) {
      $cands = @(Get-ChildItem -LiteralPath $Cambios -Recurse -File -Filter 'cambios_*.json' | Sort-Object LastWriteTime -Descending)
    }
    foreach ($c in $cands) {
      $j = Get-Content -LiteralPath $c.FullName -Raw -Encoding UTF8 | ConvertFrom-Json
      if ($j.modo -ne 'aplicado' -or $j.revertido -eq $true) { continue }
      if ($Serial -and [string]$j.serial -ne $Serial) { continue }
      $Manifiesto = $c.FullName; break
    }
    if (-not $Manifiesto) { Write-Log "No hay manifiesto de cambios aplicados sin revertir en $Cambios." 'ERROR'; exit 2 }
  }
  $man = Get-Content -LiteralPath $Manifiesto -Raw -Encoding UTF8 | ConvertFrom-Json
  if (-not $Serial) { $Serial = [string]$man.serial }
  $Serial = Select-Serial $Adb $Serial
  if (-not $Serial) { exit 1 }
  if ([string]$man.serial -ne $Serial) { Write-Log "El manifiesto es de otro serial ($($man.serial) ≠ $Serial). Se rechaza." 'ERROR'; exit 2 }
  Write-Log "Fuente: manifiesto $Manifiesto (modo $($man.modo))"
  if ($man.modo -ne 'aplicado') { Write-Log "El manifiesto es de una simulación: no hay nada que revertir." 'AVISO'; exit 0 }
  $lista = @($man.cambios)
  [array]::Reverse($lista)   # revertir en orden inverso
  foreach ($c in $lista) {
    if ($c.ejecutado -ne $true -or $c.resultado -ne 'ok') { continue }
    if (-not $c.comando_revertir) { Write-Log "  $($c.id) $($c.objetivo): sin comando de reversión (p. ej. trim-caches)" 'AVISO'; continue }
    if ($c.tipo -eq 'revocar_permiso' -and $c.concedido_antes -ne $true) {
      # BUG-01: nunca conceder un permiso que no conste como concedido antes del cambio
      Write-Log "  $($c.objetivo): el manifiesto no registra que estuviera concedido antes; no se concede (restaurar a mano si hace falta)" 'AVISO'; continue
    }
    $cmd = ([string]$c.comando_revertir) -replace '^adb -s \S+ shell ', ''
    $pkg = ([string]$c.objetivo) -replace '/.*$', ''
    if ($c.tipo -like 'debloat*' -or $c.tipo -in @('appops', 'standby_bucket', 'revocar_permiso')) {
      if (Test-NoTocar $pkg) { Write-Log "  BLOQUEADO (NO TOCAR): $pkg" 'AVISO'; continue }
    }
    $Plan.Add([ordered]@{ tipo = [string]$c.tipo; objetivo = [string]$c.objetivo; comando = $cmd })
  }
}

# ---------- ejecutar plan ----------
Write-Log ("Comandos de reversión: {0}" -f $Plan.Count)
$hechos = New-Object System.Collections.Generic.List[object]
foreach ($p in $Plan) {
  $cmd = [string]$p.comando
  if (-not $Aplicar) { Write-Log "  (simulación) adb -s $Serial shell $cmd"; $p['resultado'] = 'simulado'; $hechos.Add($p); continue }
  Write-Log "  ejecutar: adb -s $Serial shell $cmd"
  $r = Invoke-AdbShell $Adb $Serial $cmd
  $txt = (($r.Out + ' ' + $r.Err) -replace '\s+', ' ').Trim()
  $ok = ($r.Code -eq 0) -and ($txt -notmatch '(?i)exception|failure|error|cannot')
  $p['resultado'] = $(if ($ok) { 'ok' } else { "fallo: $txt" })
  if (-not $ok) { Write-Log "  FALLO: $txt" 'ERROR'; $ExitCode = 2 }
  $hechos.Add($p)
}

# ---------- manifiesto de reversión ----------
if ($Aplicar) {
  $dir = Join-Path $Cambios (ConvertTo-SafeName $Serial)
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
  $rp = Join-Path $dir ("reversion_" + (ConvertTo-SafeName $Serial) + "_" + (Get-TsFile) + ".json")
  Write-JsonFile $rp ([ordered]@{
    tipo = 'redmi-reversion'; v = '3.0'; ts = Get-NowIso
    autoria = 'Autoría: Lázaro López Paz (con asistencia de IA)'
    serial = $Serial
    fuente = $(if ($DesdeRespaldo) { $DesdeRespaldo } else { $Manifiesto })
    comandos = @($hechos.ToArray())
  })
  if (-not $DesdeRespaldo -and $ExitCode -eq 0 -and $Manifiesto) {
    $man.revertido = $true
    $man | Add-Member -NotePropertyName 'revertido_ts' -NotePropertyValue (Get-NowIso) -Force
    Write-JsonFile $Manifiesto $man
  }
  Write-Log "Manifiesto de reversión: $rp"
}
Write-Log "=== revertir_mejoras fin (código $ExitCode) ==="
exit $ExitCode
