# Guía de conexión · PC ↔ móvil Android / Xiaomi HyperOS por USB-C

**Autoría: Lázaro López Paz (con asistencia de IA)** · Licencia: CC BY 4.0

> Niveles de evidencia: **E0** supuesto sin evidencia · **E1** referencia indirecta · **E2** fuente secundaria (guías de terceros) · **E3** documentación oficial (Google/Xiaomi) · **E4** comprobado en una computadora de pruebas, sin el móvil · **E5** prueba con simulacro de adb · **E6** verificado directamente en tu dispositivo.
> Todo lo que no se pudo comprobar en tu móvil o tu PC figura como **PENDIENTE DE VERIFICACIÓN**.

## 0. Antes de empezar
- Usá un **cable USB-C de datos** (hay cables que solo cargan). E3/E2: Xiaomi recomienda el cable original.
- Conectá los móviles **de a uno** o los dos a la vez: los scripts distinguen cada móvil por su número de serie.

## 1. Activar la depuración USB en el Redmi (HyperOS)
1. **Ajustes → Sobre el teléfono** (en español de España suele decir **«Acerca del teléfono»**). E2/E3.
2. Tocá **7 veces** la entrada de versión del sistema. El nombre exacto varía según la versión:
   - HyperOS: **«Versión de OS»** / **«Versión del sistema operativo»** (E2) · **«Versión de HyperOS»** (PENDIENTE DE VERIFICACIÓN en tu móvil).
   - MIUI: **«Versión de MIUI»** (E3, FAQ oficial de Xiaomi España).
   - En Xiaomi **no** sirve «Número de compilación» como en otras marcas (E2).
   - El móvil avisa «Ya eres desarrollador» (puede pedir tu PIN/patrón).
3. Volvé a **Ajustes → Ajustes adicionales → Opciones de desarrollador**. E3 (FAQ Xiaomi España).
4. Activá **Depuración USB** y aceptá el aviso. E3.
5. **Opcionales Xiaomi** (NO hacen falta para copiar archivos con `adb pull`):
   - **Instalar vía USB**: solo para `adb install` (instalar apps desde la PC). E2.
   - **Depuración USB (Ajustes de seguridad)**: solo para controlar la pantalla (toques/teclado) desde la PC. E2.
   - Estas dos pueden pedir **cuenta Mi** iniciada y **SIM** insertada mientras se activan (E2). Desactivalas cuando termines.

## 2. Instalar Android SDK Platform-Tools (adb y fastboot) en la PC
Página oficial (E3, enlace comprobado el 2026-12-10): https://developer.android.com/tools/releases/platform-tools
Aceptá los términos y descargá según tu sistema (enlaces directos, responden HTTP 206 el 2026-12-10, E4):

| Sistema | Descarga directa |
|---|---|
| Windows | https://dl.google.com/android/repository/platform-tools-latest-windows.zip |
| macOS | https://dl.google.com/android/repository/platform-tools-latest-darwin.zip |
| Linux | https://dl.google.com/android/repository/platform-tools-latest-linux.zip |

- **Windows**: descomprimí en `C:\platform-tools` (los scripts también buscan en `%LOCALAPPDATA%\Android\Sdk\platform-tools`).
- **macOS**: descomprimí en `~/platform-tools`. En Terminal: `cd ~/platform-tools && ./adb version`.
- **Linux**: descomprimí en `~/platform-tools`, o instalá el paquete de tu distribución (`sudo apt install adb`). Si `adb devices` muestra `no permissions`: instalá `android-sdk-platform-tools-common` (reglas udev) o agregá tu usuario al grupo `plugdev`.

## 3. Driver USB en Windows
- Para **transferir archivos (MTP)** Windows usa su driver integrado; no hace falta instalar nada. E2.
- Para **ADB**, si `adb devices` no muestra el móvil:
  - Google publica una tabla de drivers de fabricantes con enlace a **Xiaomi**: https://developer.android.com/studio/run/oem-usb (E3, comprobado el 2026-12-10). El enlace de Xiaomi lleva a un foro MIUI; el archivo directo del driver Xiaomi: PENDIENTE DE VERIFICACIÓN.
  - El **Google USB Driver** (https://developer.android.com/studio/run/win-usb) está pensado para dispositivos Google: su `android_winusb.inf` (rev. 13) solo lista VID_18D1 y **no** incluye Xiaomi (VID 2717) — comprobado en el box (E4). Solo serviría editando el .inf, algo que Google desaconseja.
- macOS y Linux no necesitan driver USB (E3, página OEM de Google).

## 4. Conectar y autorizar
1. Conectá el Redmi por USB-C.
2. En el móvil, bajá el panel de notificaciones → tocá la notificación de USB → elegí **«Transferencia de archivos»** (aparece como **«Transferencia de archivos/Android Auto»**, E3 guía oficial HyperOS en español).
3. En el móvil aparece el aviso **«¿Permitir depuración USB?»** con la huella RSA de la PC → marcá «Permitir siempre desde este equipo» solo si es tu PC → **Permitir**. (Texto exacto del aviso: PENDIENTE DE VERIFICACIÓN.)
4. En la PC, abrí una terminal en la carpeta de platform-tools:
   - Windows (PowerShell): `.\adb.exe devices`
   - macOS/Linux: `./adb devices`
5. Resultado esperado:
   ```
   List of devices attached
   XXXXXXXX    device
   ```
   - `unauthorized` → falta aceptar el aviso RSA en el móvil.
   - vacío → revisá cable, Depuración USB, driver (Windows) y modo USB.
6. Si tenés más de un móvil, repetí con cada uno (los scripts los distinguen por su número de serie; usá `-s`/`-Serial` para elegir uno).

## 5. Comprobar el entorno y hacer el backup
- Windows: `powershell -ExecutionPolicy Bypass -File .\verificar_entorno.ps1`
- macOS/Linux: `./verificar_entorno.sh`
- Después: `backup_sync.ps1` / `backup_sync.sh` (ver README.md).

## 6. Conexión inalámbrica (v3.1)
- **WiFi ADB (método inalámbrico principal).** Con el móvil conectado y autorizado por USB, y PC y móvil en la misma red WiFi:
  1. Averiguá la IP del móvil (Ajustes → WiFi → tu red; o `adb shell ip addr show wlan0`).
  2. Simulá: `backup_sync.ps1 -Wifi -WifiIp <IP> -DryRun` (o `./backup_sync.sh --wifi --wifi-ip <IP> -n`, o `./aubo.sh wifi-connect --ip <IP>`). Solo muestra `adb tcpip 5555` y `adb connect <IP>:5555`.
  3. Ejecutá sin `-DryRun` (o `aubo wifi-connect --ip <IP> --confirmar`). Ya podés desconectar el cable; `adb devices` mostrará `<IP>:5555    device`.
  4. Para volver a modo USB: `adb -s <IP>:5555 usb` (`adb disconnect <IP>:5555` solo cierra la conexión de la PC); el modo TCP también se desactiva al reiniciar el móvil.
  - Android 11+: «Opciones de desarrollador → Depuración inalámbrica» permite `adb pair <IP>:<puerto>` con un código de 6 dígitos sin cable. Es interactivo y el kit no lo automatiza; después usá `-WifiSinTcpip` con la IP y el puerto que muestra el móvil.
  - Solo en redes de confianza; desactivá la depuración al terminar. Texto exacto de los menús en HyperOS y prueba con hardware real: PENDIENTE DE VERIFICACIÓN.
- **Bluetooth: NO tiene ADB nativo estándar.** No sirve para respaldar ni diagnosticar con ADB. `aubo bt-detect` solo lista los dispositivos emparejados (solo lectura, sin transferir datos, MAC enmascarada).
