# Android USB Backup Optimizer

**Respaldo y sincronización por USB de móviles Android con ADB y rclone, más diagnóstico y optimización reversible para Xiaomi/Redmi (HyperOS) y, desde la v3.0, perfiles multi-OEM (Samsung One UI, Google Pixel/AOSP, Android genérico), adaptador iOS de solo respaldo y núcleo multiplataforma `aubo_core` (Windows/Linux/macOS); desde la v3.1, WiFi ADB, detección Bluetooth de solo lectura, USBMonitor e integración opcional con adbtop.**

**Autoría: Lázaro López Paz (con asistencia de IA)** · Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA · ORCID [0000-0001-8601-1963](https://orcid.org/0000-0001-8601-1963)
Código: [MIT](LICENSE) · Documentación: [CC BY 4.0](LICENSE-DOCS.md) · Versión pública 3.1 (sucede a la 3.0 y a la 1.0; mismos nombres de scripts y opciones, compatible hacia atrás)

> **Proyecto de GrokIA.** Android USB Backup Optimizer es un proyecto de GrokIA, desarrollado por Lázaro López Paz con asistencia de GrokIA. Es software libre y queda abierto para seguir mejorándolo junto con la comunidad y GrokIA.

## Qué hace
- **Detecta** los móviles Android conectados por USB-C y autorizados por ADB (número de serie, modelo, versión de Android, batería, almacenamiento).
- **Respalda** de forma incremental las carpetas del móvil (fotos, descargas, documentos) en la PC con `adb pull`. **Nunca borra ni modifica nada en el móvil.**
- **Sube** la copia local a Google Drive (u otro destino de rclone) con 3 modos: `copy` (seguro, por defecto), `incremental` (no pisa archivos de Drive más nuevos) y `sync` (espejo: **borra** en Drive lo que no esté en local; exige `-Force`).
- **Diagnostica** un Xiaomi/Redmi con HyperOS (solo lectura): batería, almacenamiento, memoria, paquetes, permisos sensibles, seguridad.
- **Optimiza** de forma **reversible y sin root**: animaciones, segundo plano, debloat de apps de anuncios/telemetría, etc. Todo es **simulación por defecto**, exige un respaldo de menos de 24 h y respeta una lista de paquetes **NO TOCAR**.
- **v3.0 · Multi-OEM:** el diagnóstico detecta el perfil del fabricante (`xiaomi_hyperos`, `samsung_oneui`, `pixel_aosp`, `generic_android`) y la lista NO TOCAR protege también lanzadores y servicios críticos de Samsung y Pixel (`aubo_core/profiles/oem_profiles.json`).
- **v3.0 · iOS (solo respaldo):** adaptador `aubo_core` para iPhone/iPad con libimobiledevice (y pymobiledevice3 como alternativa). Sin optimización ni debloat en iOS (ver «iOS: alcance y límites»).
- **v3.0 · Núcleo multiplataforma:** `aubo.sh` / `aubo.ps1` → `python -m aubo_core.cli` (Python 3.10+, solo biblioteca estándar), con salida LLP JSON compacto y la misma regla de seguridad: simulación por defecto, `--confirmar` explícito y respaldo < 24 h antes de cualquier cambio.
- **v3.1 · WiFi ADB:** `adb tcpip <puerto>` + `adb connect IP:puerto` (puerto 5555 por defecto) en `backup_sync.ps1`/`.sh`, `adb-rclone-sync.ps1`, `diagnostico_redmi.ps1` y `aubo_core` (`conectar_wifi`, `aubo wifi-connect`, `--wifi`, perfil `wireless`). Validación estricta de IP/host y puerto; `-DryRun` solo informa los comandos.
- **v3.1 · Bluetooth:** Bluetooth **NO** tiene ADB nativo estándar; el método inalámbrico principal es WiFi ADB. `aubo bt-detect` solo lista los dispositivos emparejados (solo lectura, sin transferir datos).
- **v3.1 · USBMonitor y adbtop:** `aubo monitor` emite eventos LLP `connect`/`disconnect` (sondeo con biblioteca estándar; `pyudev` opcional en Linux). `adbtop` (opcional) se usa en el diagnóstico si está instalado; si no, se informa `disponible: false` con una sugerencia de instalación.

## Requisitos
| Requisito | Obligatorio | Notas |
|---|---|---|
| Windows con Windows PowerShell 5.1 o PowerShell 7+ | Sí (scripts `.ps1`) | Linux/macOS: scripts `.sh` para verificar y respaldar; los `.ps1` también corren en `pwsh` |
| Android SDK Platform-Tools (`adb`) | Sí | https://developer.android.com/tools/releases/platform-tools · ver [GUIA_VINCULACION.md](GUIA_VINCULACION.md) |
| Depuración USB activada en el móvil y aviso RSA aceptado | Sí | [GUIA_VINCULACION.md](GUIA_VINCULACION.md) |
| `rclone` + remoto configurado (p. ej. `gdrive`) | No (solo para subir a la nube) | [GDRIVE_RCLONE.md](GDRIVE_RCLONE.md) |
| `python3` (3.10+) | Solo para `backup_sync.sh`, `aubo.sh`/`aubo.ps1` (`aubo_core`) y las pruebas `tests/` | Los `.ps1` clásicos no lo necesitan |
| libimobiledevice o pymobiledevice3 | No (solo iOS) | `idevice_id`, `ideviceinfo`, `idevicepair`, `idevicebackup2`; en Windows además Apple Mobile Device Support (iTunes/Dispositivos Apple) |

## Contenido del repositorio
| Archivo | Qué hace |
|---|---|
| `verificar_entorno.ps1` / `.sh` | Detecta `adb`/`fastboot`, lista los móviles y escribe `estado_usb_<fecha_hora>_<pid>.json` (solo lectura) |
| `backup_sync.ps1` / `.sh` | Respaldo incremental según `config_sync.json` → `AndroidUSB_Dispositivos/<modelo>_<serial>/<categoria>/` + `manifest_<fecha_hora>_<pid>.json`; subida opcional con `rclone copy` |
| `config_sync.json`, `config_sync.example.json` | Carpetas de origen en el móvil, destino local y opción rclone (desactivada por defecto) |
| `adb-rclone-sync.ps1` | (Windows) Respaldo ADB de `/sdcard/DCIM/Camera`, `/sdcard/Download`, `/sdcard/Documents` → `C:\AndroidUSBToolkit\Dispositivos\<modelo>_<serial>\`, manifiesto con SHA256 por archivo, subida con rclone (`-Mode copy\|sync\|incremental`, `-Profile auto\|small\|large\|slow`), `-Setup`, `-DryRun`, `-SkipRclone` |
| `instalar.ps1` | Prepara `C:\AndroidUSBToolkit` (o `-Root <carpeta>`), copia el kit, comprueba adb/rclone/remoto; `-RegisterTask` registra la tarea diaria (pide la contraseña de Windows) |
| `optimizador-android/diagnostico_redmi.ps1` | Diagnóstico SOLO LECTURA → `C:\AndroidUSBToolkit\diagnosticos\diagnostico_<serial>_<ts>.json` |
| `optimizador-android/respaldo_redmi.ps1` | Respaldo de configuración (paquetes, settings, appops, animaciones, propiedades) + `SHA256SUMS` → `C:\AndroidUSBToolkit\respaldos\` |
| `optimizador-android/aplicar_mejoras.ps1` | Aplica las mejoras habilitadas en `mejoras_config.json`. **Simulación por defecto**; `-Confirmar` para aplicar; se niega sin respaldo < 24 h; respeta NO TOCAR; aborta si falta la config |
| `optimizador-android/revertir_mejoras.ps1` | Revierte desde el manifiesto de cambios o desde un respaldo (`-DesdeRespaldo`). Simulación por defecto |
| `optimizador-android/mejoras_config.json`, `.example.json` | Perfil de mejoras (todas `enabled: false`, listas de paquetes vacías) |
| `optimizador-android/redmi_comun.ps1` | Funciones comunes y lista dura NO TOCAR |
| `optimizador-android/PLAN_MEJORA.md` | Plan por áreas, riesgos, reversión y limitaciones |
| `GUIA_VINCULACION.md` | Depuración USB, Platform-Tools, driver USB en Windows, autorización RSA |
| `GDRIVE_RCLONE.md` | rclone + Google Drive, modos y perfiles |
| `TAREA_PROGRAMADA.md` | Programar el respaldo diario en Windows (opcional) |
| `LICENSE`, `LICENSE-DOCS.md`, `.gitignore` | Licencias y exclusiones para no subir tus respaldos/diagnósticos |
| `aubo.sh` / `aubo.ps1` | (v3.0) Envoltorios Linux/macOS y Windows del CLI multiplataforma `python -m aubo_core.cli` |
| `aubo_core/` | (v3.0) Núcleo Python: `cli.py`, `runner.py` (ejecución con tiempo límite), `paths.py` (nombres sin colisiones), `incremental.py` (plan tamaño / tamaño+fecha), `oem.py` + `profiles/oem_profiles.json` (perfiles multi-OEM y NO TOCAR), `safety.py` (puerta DryRun/`--confirmar`/respaldo < 24 h), `llp.py` (validador LLP JSON compacto, sin null), `scheduler.py` (tarea programada Windows/systemd/launchd, solo plan), `adapters/` (`android_adb.py`, `ios_imobile.py`) |
| `tests/` | (v3.0) Pruebas simuladas: `run_kit_tests.py` (batería del kit con mocks), `test_aubo_core.py` (unitarias), `run_all_tests.py`, `kit_fixtures.py`, `mocks/` (`adb_mock.py`, `rclone_mock.py`, `ios_mock.py`; v3.1 `bt_mock.py`: bluetoothctl/system_profiler/Get-PnpDevice/adbtop simulados) |
| `aubo_core/wifi.py` | (v3.1) WiFi ADB: `validar_host`, `validar_puerto`, `plan_wifi`, `conectar_wifi(ip, puerto=5555)` |
| `aubo_core/bluetooth_detect.py` | (v3.1) Emparejados Bluetooth (Linux `bluetoothctl`, macOS `system_profiler`, Windows `Get-PnpDevice`), solo lectura, MAC enmascarada |
| `aubo_core/usb_monitor.py` | (v3.1) `USBMonitor`: eventos `connect`/`disconnect`/`cambio_estado` de adb, iOS y USB (sysfs / `system_profiler` / `Get-PnpDevice`), `pyudev` opcional |
| `aubo_core/adbtop.py` | (v3.1) Integración opcional con adbtop (solo `adbtop devices` y `adbtop snapshot -p`) |
| `.github/workflows/ci.yml` | (v3.0) Integración continua (Linux/Windows/macOS × Python 3.10/3.12); evidencia E2/E3_software |

## Guía rápida (Windows, PowerShell)
Descomprimí el repositorio, por ejemplo en `C:\AndroidUSBToolkit\kit`, y abrí PowerShell en esa carpeta.

```powershell
# 1. Comprobar el entorno (solo lectura)
powershell -NoProfile -ExecutionPolicy Bypass -File .\verificar_entorno.ps1

# 2. Respaldo incremental: primero simular, después hacer
powershell -NoProfile -ExecutionPolicy Bypass -File .\backup_sync.ps1 -DryRun
powershell -NoProfile -ExecutionPolicy Bypass -File .\backup_sync.ps1

# 3. (Opcional) Instalar en C:\AndroidUSBToolkit
powershell -NoProfile -ExecutionPolicy Bypass -File .\instalar.ps1 -DryRun
powershell -NoProfile -ExecutionPolicy Bypass -File .\instalar.ps1

# 4. (Opcional) Respaldo + subida a Drive
powershell -NoProfile -ExecutionPolicy Bypass -File .\adb-rclone-sync.ps1 -DryRun
powershell -NoProfile -ExecutionPolicy Bypass -File .\adb-rclone-sync.ps1 -Mode copy
```

### Linux / macOS (bash)
```bash
chmod +x *.sh
./verificar_entorno.sh
./backup_sync.sh -n     # simula, no copia
./backup_sync.sh
```
Opciones: `-s SERIAL` (un solo móvil) · `-c config_sync.json` (otra config) · `-n`/`-DryRun` (simulación) · `-m tamano|tamano_mtime` (v3.0, modo incremental).
`verificar_entorno.sh`: `-o CARPETA` (salida) · `-r REMOTO` (v3.0, remoto rclone a comprobar).

### Núcleo multiplataforma `aubo_core` (v3.0, Windows / Linux / macOS)
```bash
./aubo.sh dispositivos                       # Android (adb) + iOS (libimobiledevice), solo lectura
./aubo.sh perfiles                           # perfiles OEM y listas NO TOCAR
./aubo.sh plan-backup --id SERIAL --origen /sdcard/DCIM --destino ~/copias --modo tamano_mtime   # SIMULACIÓN
./aubo.sh plan-backup --id SERIAL --origen /sdcard/DCIM --destino ~/copias --confirmar           # copia real
./aubo.sh respaldo-ios --id UDID --destino ~/ios                                               # SIMULACIÓN
./aubo.sh programar --so linux               # plan de tarea (systemd/cron, launchd o Programador de tareas); no instala nada
./aubo.sh wifi-connect --ip 192.0.2.10                          # v3.1 · SIMULACIÓN: comandos WiFi ADB previstos
./aubo.sh wifi-connect --ip 192.0.2.10 --puerto 5555 --confirmar   # v3.1 · adb tcpip 5555 + adb connect
./aubo.sh plan-backup --wifi 192.0.2.10:5555 --origen /sdcard/DCIM --destino ~/copias   # v3.1 · también --profile wireless --config config_sync.json
./aubo.sh diag --adbtop --adbtop-paquete com.example.app        # v3.1 · diagnóstico + adbtop opcional
./aubo.sh bt-detect                                             # v3.1 · emparejados Bluetooth, solo lectura
./aubo.sh monitor --once                                        # v3.1 · también --cycles N --interval S
```
(`192.0.2.10` es una dirección de documentación, RFC 5737; usá la IP de tu móvil.)
En Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File .\aubo.ps1 dispositivos` (mismos argumentos).

## WiFi ADB (v3.1)
Requisitos: el móvil y la PC en la **misma red WiFi**, Depuración USB activada y la PC ya autorizada (aviso RSA) por USB.
```powershell
# Windows: primero simular (solo informa 'adb tcpip 5555' y 'adb connect IP:5555'), después hacer
powershell -NoProfile -ExecutionPolicy Bypass -File .\backup_sync.ps1 -Wifi -WifiIp 192.0.2.10 -DryRun
powershell -NoProfile -ExecutionPolicy Bypass -File .\backup_sync.ps1 -Wifi -WifiIp 192.0.2.10 -WifiPuerto 5555
powershell -NoProfile -ExecutionPolicy Bypass -File .\adb-rclone-sync.ps1 -Wifi -WifiIp 192.0.2.10 -DryRun
.\optimizador-android\diagnostico_redmi.ps1 -Wifi -WifiIp 192.0.2.10 -Adbtop
```
```bash
./backup_sync.sh --wifi --wifi-ip 192.0.2.10 -n          # Linux/macOS: simulación
./backup_sync.sh --wifi --wifi-ip 192.0.2.10 --wifi-puerto 5555
```
- **Config (LLP, sin `null`):** `"perfil_transporte": "usb"` (o `"wireless"`), `"wifi_ip": ""`, `"wifi_puerto": 5555` en `config_sync.json`. Con `"wireless"` y `wifi_ip` relleno no hace falta `-Wifi`; `-PerfilTransporte usb` / `--perfil-transporte usb` lo anula. El kit se publica con `wifi_ip` vacío: no guarda ninguna IP privada.
- **Comandos:** `adb -s <USB> tcpip <puerto>` (si hay un móvil por USB; con `-WifiSinTcpip`/`--wifi-sin-tcpip` se omite, p. ej. si ya está en modo TCP) + `adb connect IP:puerto` (3 intentos). En modo `wireless` solo se respalda el móvil `IP:puerto` (no se duplica el mismo móvil por USB y por WiFi). El manifiesto JSON incluye la clave `transporte` (`perfil`, `objetivo`, `comandos`, `ejecutado`, `conectado`, `resultado`, `error`).
- **Validación:** IPv4 estricta (0–255 por octeto) o nombre de host RFC 1123; puerto 1–65535. Cualquier otra cosa (`;`, `$( )`, espacios, `-s`…) se rechaza sin llamar a `adb` (exit 1 en los scripts de respaldo, 2 en el diagnóstico y en `aubo`).
- **Seguridad:** `-DryRun` / `--dry-run` no ejecuta nada (solo informa). Las guardias del optimizador no cambian con WiFi: simulación por defecto, `-Confirmar` explícito, respaldo < 24 h y NO TOCAR.
- `adb tcpip` cambia el modo de `adbd` del móvil hasta el siguiente reinicio (no toca datos). Para volver a modo USB: `adb -s IP:puerto usb`; `adb disconnect IP:puerto` solo cierra la conexión de la PC. La conexión de `adb tcpip` + `adb connect` no va cifrada: usala solo en redes de confianza y desactivá la depuración al terminar.
- Android 11+ también admite «Depuración inalámbrica» con `adb pair IP:puerto` + código de 6 dígitos; es interactiva y **no** se automatiza (después de emparejar, `-WifiSinTcpip` con la IP y el puerto que muestra el móvil).
- Hardware real por WiFi: **PENDIENTE DE VERIFICACIÓN** (probado solo con `adb` simulado, E2).

## Bluetooth (v3.1)
- **Bluetooth NO tiene ADB nativo estándar.** El método inalámbrico principal y recomendado es **WiFi ADB**.
- `aubo bt-detect` lista los dispositivos **emparejados** (Linux `bluetoothctl devices Paired`, macOS `system_profiler SPBluetoothDataType -json`, Windows `Get-PnpDevice -Class Bluetooth`). Solo lectura: no conecta, no empareja y **no transfiere datos**. Las direcciones MAC se enmascaran (`XX:XX:XX:XX:ab:cd`) salvo `--mostrar-direcciones`.
- Sin herramienta disponible devuelve `dispositivos: []`, `evidencia: "E2"` y `PENDIENTE DE VERIFICACIÓN` (exit 0).

## USBMonitor y adbtop (v3.1)
- `aubo monitor` (`aubo_core/usb_monitor.py`, clase `USBMonitor`): sondeo con biblioteca estándar de `adb devices`, iOS (`idevice_id -l`) y el bus USB (Linux `/sys/bus/usb/devices`, macOS `system_profiler SPUSBDataType`, Windows `Get-PnpDevice -PresentOnly`). Emite una línea LLP JSON por evento (`connect`, `disconnect`, `cambio_estado`) y un resumen. `--once`, `--cycles N`/`--ciclos N`, `--interval S`/`--intervalo S`, `--fuentes adb,ios,usb`. En Linux usa `pyudev` si está instalado (`--sin-pyudev` para desactivarlo). En Windows la clave USB es VID/PID + hash corto (no se guardan números de serie).
- **adbtop** (https://github.com/aabolfazl/adbtop, MIT, opcional): `diagnostico_redmi.ps1 -Adbtop [-AdbtopPaquete PKG]` y `aubo diag --adbtop` ejecutan solo `adbtop devices` y `adbtop snapshot -p PKG` (sin interfaz interactiva ni `agent install`), con `ANDROID_SERIAL` del móvil y tiempo límite de 30 s; con `-DryRun` solo informan la invocación prevista. Si no está instalado: `adbtop.disponible: false` + sugerencia (`brew install aabolfazl/tap/adbtop`, `cargo install adbtop`, `pacman -S adbtop` o el script de las releases; Windows: PENDIENTE DE VERIFICACIÓN), sin fallar. `verificar_entorno` solo detecta si está presente.

## Optimización reversible del Xiaomi/Redmi (Windows, PowerShell)
```powershell
cd optimizador-android
.\diagnostico_redmi.ps1                          # 1) solo lectura
.\respaldo_redmi.ps1                             # 2) respaldo de configuración
# 3) editá mejoras_config.json: "enabled": true SOLO en lo que quieras y completá las listas de paquetes
.\aplicar_mejoras.ps1                            # 4) SIMULACIÓN: revisá los comandos exactos
.\aplicar_mejoras.ps1 -Confirmar                 # 5) aplicar (bajo tu responsabilidad)
.\revertir_mejoras.ps1                           # 6) SIMULACIÓN de la reversión
.\revertir_mejoras.ps1 -Confirmar                # 7) revertir de verdad
```
Si hay varios móviles conectados, indicá uno con `-Serial <SERIAL>`. Las carpetas de salida se cambian con `-Salida`, `-Respaldos`, `-Cambios`, `-LogDir`.

**Seguridad**
- Los scripts de cambio nunca actúan sin `-Confirmar`.
- `aplicar_mejoras.ps1 -Confirmar` se niega (código 6) si no hay un respaldo de menos de 24 h de ese móvil.
- Los paquetes críticos (teléfono, ajustes, lanzador, servicios de Google, seguridad Xiaomi, etc.) están en una lista NO TOCAR que no se puede editar desde la config.
- Debloat = `pm uninstall -k --user 0 <paquete>` (quita la app solo para el usuario; se restaura con `cmd package install-existing --user 0 <paquete>`).
- v3.0: NO TOCAR incluye además lanzadores y servicios críticos de Samsung (`com.sec.android.app.launcher`, Knox, asistente de configuración…) y Pixel (`com.google.android.apps.nexuslauncher`, `setupwizard`, `ext.services`…), y la regla de overlays ya no bloquea por error paquetes que solo contienen «rro» (p. ej. `com.carrot.app`).
- v3.0: al revocar permisos, solo se revocan (y luego se vuelven a conceder) los que **estaban concedidos antes**; la reversión no concede permisos de más.
- v3.0: `revertir_mejoras.ps1 -DesdeRespaldo` reinstala solo las apps que estaban instaladas en el respaldo (`paquetes_instalados.txt`) y restaura standby buckets, `RUN_ANY_IN_BACKGROUND` y permisos de ejecución (`estado_apps.json`).
- Cuando termines, desactivá la **Depuración USB** en el móvil.

## Cómo decide qué copiar
1. Lista los archivos del móvil con su tamaño.
2. Si ya existe en la PC **con el mismo tamaño** → lo omite.
3. Si existe con **otro tamaño** → vuelve a copiar y reemplaza la **copia local**.
4. Si no existe → lo copia (`adb pull -a`, conserva la fecha).
5. Modo por defecto `tamano` (igual que la 1.0): si un archivo cambió en el móvil pero conserva el mismo tamaño, no se vuelve a copiar. **v3.0:** con el modo `tamano_mtime` (`-m tamano_mtime` en `.sh`, `-Modo tamano_mtime` en `backup_sync.ps1`, `-ModoIncremental tamano_mtime` en `adb-rclone-sync.ps1`, o `"modo_incremental": "tamano_mtime"` en `config_sync.json`) también se compara la fecha de modificación (tolerancia ±2 s) y se detectan ediciones de igual tamaño.
6. Nombres no válidos en Windows (carpetas o archivos que terminan en espacio o punto, caracteres `< > : " | ? *`, nombres reservados como `CON`): la copia local usa `_` en su lugar y lo avisa.
7. **v3.0 · sin colisiones:** si dos archivos del móvil acabarían con el mismo nombre local (p. ej. `colision.` y `colision ` → `colision_`, o `Foto.jpg` y `foto.jpg` en Windows), el primero en orden que no necesitó adaptación conserva su nombre y los demás reciben un sufijo determinista `~<6 primeros hex de SHA-256 de la ruta original>` antes de la extensión. La misma regla se aplica en `backup_sync.sh`, `backup_sync.ps1`, `adb-rclone-sync.ps1` y `aubo_core`.

## Rutas por defecto
- Windows: `C:\AndroidUSBToolkit\` (`Dispositivos`, `Dispositivos\_manifiestos`, `logs`, `kit`, `diagnosticos`, `respaldos`, `cambios`). Cambiable con `-Root`, `-LocalRoot`, `-LogDir`, etc.
- `backup_sync` en Windows: carpeta `AndroidUSB_Dispositivos` junto al script (configurable en `config_sync.json`; una ruta absoluta se usa tal cual).
- **v3.0 · Linux/macOS: nunca se escribe dentro de la carpeta del kit.** Las rutas `C:\...` por defecto y los destinos relativos se resuelven en la carpeta de datos del usuario:
  `$AUBO_DATA_DIR` si está definida; si no, macOS `~/Library/Application Support/AndroidUSBToolkit`; si no, `${XDG_DATA_HOME:-~/.local/share}/AndroidUSBToolkit` (subcarpetas `Dispositivos`, `logs`, `estados`, `diagnosticos`, `respaldos`, `cambios`, `AndroidUSB_Dispositivos`).
- `-DryRun` no crea carpetas nuevas (el log se escribe solo si la carpeta de logs ya existe).

## Códigos de salida
- `adb-rclone-sync.ps1`: 0 ok · 1 sin adb (o, v3.1, parámetros WiFi no válidos) · 2 errores de copia ADB · 3 rclone o remoto ausente, o (v3.0) ningún móvil autorizado · 4 error de rclone · 5 `-Mode sync` sin `-Force`.
- `backup_sync.ps1` / `.sh` (v3.0): 0 ok · 1 entorno/config (sin adb, config inexistente o inválida; v3.1: IP/puerto WiFi no válidos o perfil `wireless` sin IP) · 2 error ADB al listar o copiar · 3 ningún móvil autorizado · 4 error de rclone · (`.sh`) 2 también para opción desconocida.
- `verificar_entorno.*`: 0 (solo lectura; el resultado va en el JSON) · `.sh` 2 opción desconocida.
- `aubo_core` (`aubo.sh`/`aubo.ps1`): 0 ok · 2 error de origen/argumentos (v3.1: IP/puerto WiFi no válidos) · 3 sin dispositivos (v3.1: o `wifi-connect --confirmar` / perfil `wireless` sin conexión).
- `diagnostico_redmi.ps1` (v3.1): 2 también para IP/puerto WiFi no válidos; con `-Wifi -DryRun` no conecta, y si el móvil WiFi no figura ya en `adb devices` devuelve 1.
- Optimizador: 0 OK · 1 adb/móvil no disponible o varios móviles sin `-Serial` · 2 error de config/fuente/comando · 6 `-Confirmar` rechazado por falta de respaldo < 24 h.

## Tus datos
El kit no incluye datos de ningún dispositivo. Los archivos que genera en tu PC (respaldos, diagnósticos, manifiestos, logs) contienen números de serie y listas de apps: **no los subas a repositorios públicos**. El `.gitignore` los excluye.
v3.0: el estado de `verificar_entorno` ya no incluye el nombre del PC (`host.nombre` vacío) y ningún JSON contiene `null` (regla LLP: `""` o `[]` cuando no hay dato).

## Perfiles multi-OEM (v3.0)
| Perfil | Detección (getprop) | Notas |
|---|---|---|
| `xiaomi_hyperos` | `ro.mi.os.version.name` (HyperOS) o `ro.miui.ui.version.name` (MIUI) presentes | Perfil original del optimizador |
| `samsung_oneui` | `ro.build.version.oneui` presente o fabricante `samsung` | Lanzador, Knox y asistente protegidos |
| `pixel_aosp` | fabricante `google` | Lanzador Pixel, asistente y servicios protegidos |
| `generic_android` | cualquier otro | Solo núcleo AOSP/Google en NO TOCAR; revisar el plan con más cuidado |
Todos los perfiles: **PENDIENTE DE VERIFICACIÓN** en hardware real de cada marca.

## iOS: alcance y límites (v3.0)
- **Sí (vía libimobiledevice):** listar (`idevice_id`), información (`ideviceinfo`), emparejamiento/«Confiar» (`idevicepair`), respaldo completo con el protocolo de copia de Apple (`idevicebackup2`), copia de fotos DCIM (AFC/`ifuse`). Simulación por defecto; `--confirmar` para ejecutar.
- **No:** debloat, ajustes del sistema, permisos por app, datos internos de apps (sandbox) ni ninguna modificación sin jailbreak. El optimizador Android no se aplica a iOS.
- **Hoja de ruta:** `pymobiledevice3` como backend alternativo (Windows/macOS/Linux sin compilar libimobiledevice); respaldos cifrados con contraseña gestionada por el usuario; verificación del respaldo con `idevicebackup2 info`. Todo **PENDIENTE DE VERIFICACIÓN** con un iPhone real.

## Escala de evidencia (LLP E0–E6)
| Código | Significado en este kit |
|---|---|
| E0 | Sin `adb` (no se puede comprobar nada) |
| E1 | Solo entorno: `adb` presente pero ningún móvil autorizado |
| E2 | Simulación: `adb`/rclone/iOS simulados (mocks) — todas las pruebas de `tests/` |
| E3_software | Pruebas de software repetibles en CI (sin hardware USB) |
| E4 | Una única ejecución con un móvil real (los scripts la asignan cuando el `adb` no es simulado) |
| E5 / E6 | Reservados para replicación sostenida (varios equipos, marcas y fechas); los scripts **nunca** los asignan |
Simulación ≠ experimento real: cualquier resultado sin hardware real es E2/E3_software y el uso con hardware real queda **PENDIENTE DE VERIFICACIÓN**.

## Pruebas (v3.0 / v3.1)
```bash
python3 tests/run_all_tests.py          # batería del kit (mocks adb/rclone, pwsh) + unitarias de aubo_core
python3 tests/run_kit_tests.py          # solo la batería del kit; exit 1 con cualquier FAIL o SKIPPED
python3 -m unittest discover -s tests -p "test_*.py" -v
```
Las pruebas no escriben en el repositorio (salida en `$AUBO_WORK`, por defecto una carpeta temporal) y comprueban que el SHA-256 de todos los archivos del kit no cambia.

## Estado de verificación
- Sintaxis de todos los `.ps1` validada con el analizador de PowerShell (pwsh 7.7.1 en Linux) y JSON válidos.
- Scripts ejecutados en Linux con pwsh 7.7.1 y un `adb` simulado.
- Ajustes de la versión pública (nombres no válidos en Windows, `getprops`, config inexistente, `du` de `/sdcard`): probados con simulación en Linux → **PENDIENTE DE VERIFICACIÓN** en Windows PowerShell 5.1 real y con móviles reales.
- Subida a Google Drive con rclone: **PENDIENTE DE VERIFICACIÓN**.
- **v3.0 (2026-12-11, Linux, pwsh 7.4.6, mocks; evidencia E2/E3_software):** batería del kit 182 casos PASS / 0 FAIL / 0 SKIPPED (la línea base v2 tenía 162 casos: 122 PASS / 40 FAIL; los 40 hallazgos BUG-01..BUG-13 están corregidos), 29 pruebas unitarias de `aubo_core` OK, análisis AST de los 10 `.ps1` sin errores, `bash -n` de los 3 `.sh`, 5 JSON válidos, todos los `.py` compilan, 0 `null` en los JSON generados.
- **v3.1 (2026-12-11, Linux, pwsh 7.4.6, mocks; evidencia E2/E3_software):** batería del kit 220 casos PASS / 0 FAIL / 0 SKIPPED (v3.0: 182), 56 pruebas unitarias de `aubo_core` OK (v3.0: 29). Nuevas: WiFi ADB (normal, puerto personalizado, DryRun, IP/puerto no válidos, perfil `wireless` desde config, guardias con serial WiFi), Bluetooth (salidas Linux/macOS/Windows, sin herramienta, solo lectura), USBMonitor (reconexión, estados vacíos) y adbtop (presente, ausente, DryRun).
- WiFi ADB, Bluetooth, USBMonitor y adbtop con hardware y redes reales: **PENDIENTE DE VERIFICACIÓN**.
- Hardware real (móviles Android de cada marca, iPhone, Windows PowerShell 5.1, macOS) y CI en GitHub: **PENDIENTE DE VERIFICACIÓN**.

## Licencias y autoría
- Código (`.ps1`, `.sh`, `.json`): MIT — © 2026 Lázaro López Paz.
- Documentación (`.md`): CC BY 4.0 — Lázaro López Paz (con asistencia de IA).
- ORCID: 0000-0001-8601-1963
- Proyecto de GrokIA: desarrollado por Lázaro López Paz con asistencia de GrokIA.
- Autoría completa: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA.
- Código nuevo de la v3.0 (`aubo_core/`, `tests/`, `aubo.sh`, `aubo.ps1`, `.github/workflows/ci.yml`): MIT · documentación nueva: CC BY 4.0.
- Código nuevo de la v3.1 (`aubo_core/wifi.py`, `bluetooth_detect.py`, `usb_monitor.py`, `adbtop.py`, `tests/mocks/bt_mock.py`): MIT · documentación: CC BY 4.0. adbtop es un proyecto de terceros (MIT) que no se incluye: solo se invoca si el usuario lo instala.
