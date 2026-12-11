# Monitor diario 09:00 · adb-rclone-sync.ps1 (Windows)

**Autoría: Lázaro López Paz (con asistencia de IA)** · Licencia: CC BY 4.0

Tarea: diaria a las **09:00**, ejecuta
`powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\AndroidUSBToolkit\adb-rclone-sync.ps1 -Mode incremental -Profile auto`
- `-Mode incremental` = `rclone copy --update` + `--checksum`: sube nuevos/cambiados y **no** sobrescribe archivos de Drive más nuevos.
- `-Profile auto` = elige small/large según los archivos (o los flags base si no hay archivos).
Estado: comandos **no probados en Windows real** → PENDIENTE DE VERIFICACIÓN.

## 0. Preparar C:\AndroidUSBToolkit (una vez)
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\instalar.ps1
```
Crea `C:\AndroidUSBToolkit\{Dispositivos, Dispositivos\_manifiestos, logs, kit}`, copia el kit y comprueba adb / rclone / remoto `gdrive`.
Para registrar la tarea en el mismo paso: agregá `-RegisterTask`.

Probá a mano antes de programar:
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File C:\AndroidUSBToolkit\adb-rclone-sync.ps1 -Mode incremental -Profile auto -DryRun
```

## Opción A · Interfaz gráfica (Programador de tareas)
1. `Win + R` → `taskschd.msc` → Enter.
2. Panel derecho → **Crear tarea…**
3. **General**: nombre `AndroidUSBToolkit-adb-rclone-sync`; marcá **Ejecutar tanto si el usuario inició sesión como si no**.
4. **Desencadenadores** → **Nuevo…** → **Según una programación** → **Diariamente** → **09:00:00**.
5. **Acciones** → **Nueva…** → **Iniciar un programa**:
   - Programa: `powershell.exe`
   - Argumentos: `-NoProfile -ExecutionPolicy Bypass -File "C:\AndroidUSBToolkit\adb-rclone-sync.ps1" -Mode incremental -Profile auto`
   - Iniciar en: `C:\AndroidUSBToolkit`
6. **Condiciones**: en portátil, desmarcá "solo si está conectado a la corriente".
7. **Configuración**: marcá "Ejecutar la tarea lo antes posible si se omitió un inicio programado".
8. **Aceptar** → Windows pide la contraseña de tu usuario.

## Opción B · `schtasks`
```bat
schtasks /Create /TN "AndroidUSBToolkit\adb-rclone-sync" /SC DAILY /ST 09:00 /RU "%USERDOMAIN%\%USERNAME%" /RP * /TR "powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\AndroidUSBToolkit\adb-rclone-sync.ps1 -Mode incremental -Profile auto" /F
```
`/RP *` pide la contraseña de forma interactiva. `/RU` + `/RP` = "ejecutar tanto si el usuario inició sesión como si no" (E3 Microsoft Learn schtasks /create; E2 foros).

## Opción C · PowerShell `Register-ScheduledTask`
```powershell
$accion  = New-ScheduledTaskAction -Execute "powershell.exe" `
  -Argument '-NoProfile -ExecutionPolicy Bypass -File "C:\AndroidUSBToolkit\adb-rclone-sync.ps1" -Mode incremental -Profile auto' `
  -WorkingDirectory "C:\AndroidUSBToolkit"
$disparo = New-ScheduledTaskTrigger -Daily -At "09:00"
$ajustes = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
$cred    = Get-Credential -UserName "$env:USERDOMAIN\$env:USERNAME" -Message "Contraseña de Windows para la tarea AndroidUSBToolkit"
Register-ScheduledTask -TaskName "AndroidUSBToolkit-adb-rclone-sync" -Action $accion -Trigger $disparo -Settings $ajustes `
  -User $cred.UserName -Password $cred.GetNetworkCredential().Password
```

## Monitor diario: qué revisar
- Log del día: `C:\AndroidUSBToolkit\logs\adb-rclone-sync_<fecha_hora>_<pid>.log` → buscá `[ERROR]`, `resultado [` y `Perfil auto ->`.
- v3.0: si a la hora de la tarea no hay ningún móvil autorizado conectado, el script termina con código **3** (antes 0), así el Programador de tareas muestra «Último resultado 0x3» y se distingue de un respaldo correcto (0). Códigos: 0 ok · 1 sin adb · 2 error ADB · 3 sin móvil / rclone o remoto ausente · 4 error rclone · 5 sync sin -Force.
- v3.0: `-Profile` sigue funcionando igual (ahora es un alias de `-RcloneProfile`). Para detectar ediciones de igual tamaño, añadí `-ModoIncremental tamano_mtime`.
- Manifiesto: `C:\AndroidUSBToolkit\Dispositivos\_manifiestos\manifest_adb_rclone_<fecha_hora>_<pid>.json` → `modo_rclone`, `perfil` por dispositivo, SHA256 por archivo, `rclone.estado`.
- Último resultado de la tarea: `schtasks /Query /TN "AndroidUSBToolkit\adb-rclone-sync" /V /FO LIST`
- Ejecutar ya: `schtasks /Run /TN "AndroidUSBToolkit\adb-rclone-sync"` · Borrar: `schtasks /Delete /TN "AndroidUSBToolkit\adb-rclone-sync" /F`
- Códigos de salida del script: 0 ok · 1 sin adb · 2 errores copia ADB · 3 rclone o remoto `gdrive` ausente · 4 error rclone · 5 sync sin -Force.

## Advertencias
- Sin sesión iniciada la tarea corre en segundo plano (sesión 0): que ADB vea el móvil y que rclone encuentre su config en ese modo → PENDIENTE DE VERIFICACIÓN.
- Los móviles deben estar conectados por USB-C y autorizados a las 09:00.
- v3.1: la tarea puede respaldar por WiFi ADB con `-Wifi -WifiIp <IP>` (o `"perfil_transporte": "wireless"` + `"wifi_ip"` en la config); el móvil debe estar ya en modo TCP o conectado por USB para `adb tcpip`. Si no conecta, termina con código 3. Con hardware real: PENDIENTE DE VERIFICACIÓN.
