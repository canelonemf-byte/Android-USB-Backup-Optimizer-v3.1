<#
.SYNOPSIS
  respaldo_redmi.ps1 - Respaldo de configuración (solo lectura sobre el móvil) antes de cualquier mejora.
.DESCRIPTION
  Autoría: Lázaro López Paz (con asistencia de IA)
  Licencia: MIT
  Guarda en <Respaldos>\respaldo_<serial>_<AAAAMMDD_HHMMSS>_<pid>\:
    paquetes_todos_u.txt (-u)  paquetes_deshabilitados_d.txt (-d)  paquetes_habilitados_e.txt (-e)
    paquetes_usuario_3.txt (-3)  paquetes_sistema_s.txt (-s)  paquetes_instalados.txt (instalados para el usuario 0)
    estado_apps.json (standby bucket, RUN_ANY_IN_BACKGROUND y permisos de ejecución concedidos por app; para revertir)
    settings_global.txt  settings_system.txt  settings_secure.txt
    appops.txt  animaciones.txt  getprops.txt  respaldo.json  SHA256SUMS
  No modifica el móvil. 'adb backup' está obsoleto (aviso en adb 37.0.3: "adb backup is deprecated")
  y en Android 12+ excluye los datos de apps que apuntan a API 31+: NO se usa.
  Opcional: copia de medios del usuario llamando a ../adb-rclone-sync.ps1 (por defecto con -DryRun;
  con -MediosReal se ejecuta de verdad, solo copia desde el móvil).
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\respaldo_redmi.ps1
.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .\respaldo_redmi.ps1 -Serial ABC123 -IncluirMedios
#>
[CmdletBinding()]
param(
  [string]$Serial = "",
  [string]$Respaldos = "C:\AndroidUSBToolkit\respaldos",
  [switch]$IncluirMedios,
  [switch]$MediosReal,
  [string]$MediosMode = "copy"
)

$ErrorActionPreference = 'Continue'
$KitDir = if ($PSScriptRoot) { $PSScriptRoot } else { (Get-Location).Path }
. (Join-Path $KitDir 'redmi_comun.ps1')
$Respaldos = Resolve-ToolkitPath $Respaldos 'respaldos' $KitDir

$Adb = Find-Adb
if (-not $Adb) { Write-Output "adb no encontrado."; exit 1 }
$Serial = Select-Serial $Adb $Serial
if (-not $Serial) { exit 1 }

$Ts = Get-TsFile
$Dir = Join-Path $Respaldos ("respaldo_" + (ConvertTo-SafeName $Serial) + "_" + $Ts)
New-Item -ItemType Directory -Path $Dir -Force | Out-Null
$Errores = New-Object System.Collections.Generic.List[string]

function Save-Shell([string]$Cmd, [string]$File) {
  $r = Invoke-AdbShell $Adb $Serial $Cmd
  $txt = $r.Out
  if ($r.Err) { $txt += "`n[stderr]`n" + $r.Err }
  Write-TextFile (Join-Path $Dir $File) $txt
  if ($r.Code -ne 0) { $Errores.Add("$Cmd -> código $($r.Code)") }
  Write-Output ("  guardado: {0} ({1} líneas)" -f $File, (@($r.Out -split "`n" | Where-Object { $_ })).Count)
}

Write-Output "== respaldo Redmi · $Serial =="
Save-Shell 'pm list packages -f -u' 'paquetes_todos_u.txt'
Save-Shell 'pm list packages -d' 'paquetes_deshabilitados_d.txt'
Save-Shell 'pm list packages -e' 'paquetes_habilitados_e.txt'
Save-Shell 'pm list packages -3' 'paquetes_usuario_3.txt'
Save-Shell 'pm list packages -s' 'paquetes_sistema_s.txt'
Save-Shell 'pm list packages' 'paquetes_instalados.txt'
Save-Shell 'settings list global' 'settings_global.txt'
Save-Shell 'settings list system' 'settings_system.txt'
Save-Shell 'settings list secure' 'settings_secure.txt'
Save-Shell 'dumpsys appops' 'appops.txt'
# Sin comillas anidadas: Windows PowerShell 5.1 / adb pueden romper 'sh -c "..."' (fallo visto en getprops.txt).
Save-Shell 'for k in window_animation_scale transition_animation_scale animator_duration_scale; do echo $k=$(settings get global $k); done' 'animaciones.txt'
Save-Shell 'for p in ro.product.model ro.build.version.release ro.mi.os.version.name ro.mi.os.version.incremental ro.build.version.incremental ro.build.version.security_patch ro.crypto.state ro.crypto.type; do echo $p=$(getprop $p); done' 'getprops.txt'

# estado por app (BUG-02): apps de usuario + paquetes citados en mejoras_config.json
$estadoPkgs = New-Object System.Collections.Generic.List[string]
foreach ($l in ((Invoke-AdbShell $Adb $Serial 'pm list packages -3').Out -split "`n")) { $l = $l.Trim(); if ($l -like 'package:*') { $estadoPkgs.Add(($l -replace '^package:', '')) } }
$cfgPath = Join-Path $KitDir 'mejoras_config.json'
if (Test-Path -LiteralPath $cfgPath) {
  try {
    $cfgM = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($mj in @($cfgM.mejoras)) {
      foreach ($x in @($mj.paquetes)) { if ($x -and -not $estadoPkgs.Contains([string]$x)) { $estadoPkgs.Add([string]$x) } }
      foreach ($it in @($mj.items)) { if ($it.paquete -and -not $estadoPkgs.Contains([string]$it.paquete)) { $estadoPkgs.Add([string]$it.paquete) } }
    }
  } catch { }
}
$permMap = Get-GrantedPermsMap ((Invoke-AdbShell $Adb $Serial 'dumpsys package packages').Out)
$estadoApps = [ordered]@{}
foreach ($pk in $estadoPkgs) {
  if (-not (Test-SafeArg $pk)) { continue }
  $bk = ((Invoke-AdbShell $Adb $Serial "am get-standby-bucket $pk").Out).Trim()
  $ao = (Invoke-AdbShell $Adb $Serial "cmd appops get $pk RUN_ANY_IN_BACKGROUND").Out
  $mo = [regex]::Match($ao, 'RUN_ANY_IN_BACKGROUND:\s*(\w+)')
  $estadoApps[$pk] = [ordered]@{
    standby_bucket = $bk
    run_any_in_background = $(if ($mo.Success) { $mo.Groups[1].Value } else { 'default' })
    permisos_concedidos = $(if ($permMap.ContainsKey($pk)) { @($permMap[$pk]) } else { @() })
  }
}
Write-JsonFile (Join-Path $Dir 'estado_apps.json') ([ordered]@{ tipo = 'redmi-estado-apps'; v = '3.0'; apps = $estadoApps })
Write-Output ("  guardado: estado_apps.json ({0} apps)" -f $estadoApps.Count)

# medios (opcional) mediante adb-rclone-sync.ps1
$medios = [ordered]@{ solicitado = [bool]$IncluirMedios; modo = ''; resultado = 'no solicitado' }
if ($IncluirMedios) {
  $sync = Join-Path (Split-Path -Parent $KitDir) 'adb-rclone-sync.ps1'
  if (-not (Test-Path -LiteralPath $sync)) {
    $medios.resultado = "no encontrado: $sync"
  } else {
    $psExe = (Get-Process -Id $PID).Path
    # BUG-13: no reasignar la variable automática $args
    $syncArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $sync, '-Serial', $Serial, '-Mode', $MediosMode, '-SkipRclone')
    if (-not $MediosReal) { $syncArgs += '-DryRun'; $medios.modo = 'DryRun (no copia)' } else { $medios.modo = 'real (copia desde el móvil)' }
    $log = & $psExe @syncArgs 2>&1 | ForEach-Object { "$_" }
    Write-TextFile (Join-Path $Dir 'medios_adb_rclone_sync.txt') (($log -join "`n") + "`n")
    $medios.resultado = "código $LASTEXITCODE"
  }
  Write-Output ("  medios: {0} · {1}" -f $medios.modo, $medios.resultado)
}

$meta = [ordered]@{
  tipo = 'redmi-respaldo'
  v = '3.0'
  ts = Get-NowIso
  autoria = 'Autoría: Lázaro López Paz (con asistencia de IA)'
  serial = $Serial
  carpeta = $Dir
  solo_lectura_en_movil = $true
  adb_backup_usado = $false
  nota_adb_backup = "adb backup está obsoleto (adb 37.0.3 muestra 'adb backup is deprecated') y Android 12+ excluye datos de apps con target API 31+."
  medios = $medios
  errores = @($Errores)
}
Write-JsonFile (Join-Path $Dir 'respaldo.json') $meta
Write-Sha256Sums $Dir
Write-Output "Respaldo: $Dir"
Write-Output "SHA256SUMS generado."
if ($Errores.Count) { Write-Output ("Errores: " + ($Errores -join '; ')); exit 2 }
exit 0
