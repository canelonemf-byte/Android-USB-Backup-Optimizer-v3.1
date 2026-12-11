# Manual de usuario · Android USB Backup Optimizer v3.1.0

**Guía paso a paso, sin tecnicismos, para conectar tu móvil al ordenador, copiar tus archivos, sincronizar con la nube y cuidar tu teléfono.**

| Dato | Valor |
|---|---|
| Software | `android-usb-backup-optimizer` (carpeta del kit de 52 archivos) |
| Versión que describe este manual | **3.1.0** (compatible hacia atrás con 3.0 y 1.0: mismos nombres de scripts y opciones) |
| Autoría | **Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA** |
| ORCID | [0000-0001-8601-1963](https://orcid.org/0000-0001-8601-1963) |
| Licencia de este manual | **CC BY 4.0** (https://creativecommons.org/licenses/by/4.0/deed.es) |
| Licencia del código del kit | **MIT** |
| Fecha del manual | 2026-12-11 (hora de Madrid) |
| Idioma | Español (con voseo rioplatense, como el resto de la documentación del kit) |

> **Transparencia sobre lo verificado (leelo antes de empezar).**
> Todo lo que describe este manual fue comprobado **leyendo el código y la documentación reales** de la versión 3.1.0, y el propio kit fue probado **solo con simulaciones** (evidencia **E2 / E3_software**): **220/220** casos de la batería del kit y **56/56** pruebas unitarias de `aubo_core`, en Linux con PowerShell 7 y un `adb` simulado.
> **Todavía no se probó con hardware real.** Siguen como **PENDIENTE DE VERIFICACIÓN**: Windows PowerShell 5.1 real, móviles Android reales de cada marca (Xiaomi/HyperOS, Samsung, Pixel, otros), un iPhone real, equipos macOS y Windows físicos, WiFi ADB / Bluetooth / USBMonitor / adbtop con hardware real, la subida real a Google Drive y la ejecución del CI en GitHub. Más detalle en la [sección 8](#8-autoría-licencias-y-estado-de-verificación).
> **Por eso: probá siempre primero en modo simulación (`-DryRun`) y no confíes en este software como tu única copia de seguridad.**

---

## Tabla de contenidos

1. [¿Qué es y para qué sirve?](#1-qué-es-y-para-qué-sirve-android-usb-backup-optimizer)
2. [Requisitos previos e instalación (Windows, Linux y macOS)](#2-requisitos-previos-e-instalación-windows-linux-y-macos)
3. [Cómo conectar tu móvil al ordenador, paso a paso](#3-cómo-conectar-tu-móvil-al-ordenador-paso-a-paso)
   - [Opción A: Android por cable USB](#opción-a-android-por-cable-usb)
   - [Opción B: Android por WiFi, sin cable (WiFi ADB)](#opción-b-android-por-wifi-sin-cable-wifi-adb)
   - [Opción C: Bluetooth (qué puede y qué NO puede hacer)](#opción-c-bluetooth-qué-puede-y-qué-no-puede-hacer)
   - [Opción D: iPhone / iOS](#opción-d-iphone--ios)
4. [Guía paso a paso de todas las funciones](#4-guía-paso-a-paso-de-todas-las-funciones)
   - [4.1 Comprobar el entorno](#41-comprobar-el-entorno)
   - [4.2 Copia de seguridad local del móvil al ordenador](#42-copia-de-seguridad-local-del-móvil-al-ordenador)
   - [4.3 Sincronización con la nube (Google Drive y otros remotos vía rclone)](#43-sincronización-con-la-nube-google-drive-y-otros-remotos-vía-rclone)
   - [4.4 Diagnóstico completo del móvil](#44-diagnóstico-completo-del-móvil)
   - [4.5 Respaldo de configuración del sistema](#45-respaldo-de-configuración-del-sistema)
   - [4.6 Optimización segura y reversible de Android](#46-optimización-segura-y-reversible-de-android)
   - [4.7 Deshacer cambios y restaurar el móvil](#47-deshacer-cambios-y-restaurar-el-móvil)
   - [4.8 Monitoreo de conexión y desconexión USB](#48-monitoreo-de-conexión-y-desconexión-usb)
   - [4.9 Automatización con tareas programadas](#49-automatización-con-tareas-programadas)
   - [4.10 Configuración: `config_sync.json` y `mejoras_config.json`](#410-configuración-config_syncjson-y-mejoras_configjson)
5. [Tabla de códigos de salida](#5-tabla-de-códigos-de-salida)
6. [Solución de problemas frecuentes (FAQ)](#6-solución-de-problemas-frecuentes-faq)
7. [Buenas prácticas de seguridad y privacidad](#7-buenas-prácticas-de-seguridad-y-privacidad)
8. [Autoría, licencias y estado de verificación](#8-autoría-licencias-y-estado-de-verificación)
9. [Anexos: glosario, chuleta de comandos y mapa de archivos](#9-anexos-glosario-chuleta-de-comandos-y-mapa-de-archivos)

---

## Cómo leer este manual

- 🟢 **Seguro / solo lectura**: no cambia nada ni en tu móvil ni en tu ordenador (salvo guardar un informe).
- 🟡 **Copia archivos a tu ordenador**: crea o reemplaza archivos **en el ordenador**; nunca borra ni modifica nada en el móvil.
- 🔴 **Cambia el móvil o borra en la nube**: requiere confirmación explícita (`-Confirmar`, `--confirmar` o `-Force`).
- Lo que está entre `< >` (por ejemplo `<SERIAL>` o `<IP_DEL_MOVIL>`) es un **marcador**: reemplazalo por tu dato real. No copies los `< >`.
- Las IP de los ejemplos (`198.51.100.10`) son **direcciones de documentación** (RFC 5737): no pertenecen a nadie. Usá la IP real de tu móvil.
- Las palabras **PENDIENTE DE VERIFICACIÓN** marcan cosas que nadie comprobó todavía en un equipo o móvil real.
- **Convención `aubo`:** en este manual, `aubo` es un atajo para escribir menos. No es un programa instalado en el sistema. Se ejecuta así:
  - **Linux / macOS:** `./aubo.sh …`
  - **Windows:** `powershell -NoProfile -ExecutionPolicy Bypass -File .\aubo.ps1 …`
  - Ejemplo: donde el manual dice `aubo dispositivos`, en Linux/macOS escribís `./aubo.sh dispositivos`.

---

## 1. ¿Qué es y para qué sirve `android-usb-backup-optimizer`?

### 1.1 En una frase

Es una **caja de herramientas gratuita y de código abierto** que conecta tu móvil Android (y, de forma limitada, un iPhone) a tu ordenador para **copiar tus fotos, descargas y documentos**, **subirlos opcionalmente a la nube**, **revisar el estado del teléfono** y, si querés, **optimizarlo de forma reversible y sin root**.

### 1.2 ¿Para quién es?

- Para **cualquier persona** que quiera tener una copia de sus fotos y archivos en el ordenador sin depender de aplicaciones de terceros.
- Para quien quiere **mantener el móvil ordenado** (revisar batería, almacenamiento, permisos) sin ser experto.
- Para quien tiene **varios móviles** y quiere copiarlos todos con el mismo método.
- Para quien quiere **automatizar** una copia diaria.

No hace falta saber programar. Sí hace falta seguir los pasos en orden y **probar siempre primero en simulación**.

### 1.3 Todo lo que puede hacer

| Función | Qué hace en lenguaje simple | Script principal | Sección |
|---|---|---|---|
| Comprobar el entorno | Mira si el ordenador tiene lo necesario y qué móviles ve (solo lectura) | `verificar_entorno.ps1` / `.sh` | [4.1](#41-comprobar-el-entorno) |
| Copia local | Copia fotos, descargas y documentos del móvil al ordenador, solo lo nuevo o cambiado | `backup_sync.ps1` / `.sh`, `adb-rclone-sync.ps1` | [4.2](#42-copia-de-seguridad-local-del-móvil-al-ordenador) |
| Nube | Sube esa copia a Google Drive u otro destino de `rclone` | `adb-rclone-sync.ps1`, `backup_sync.*` | [4.3](#43-sincronización-con-la-nube-google-drive-y-otros-remotos-vía-rclone) |
| Diagnóstico | Informe del móvil: batería, almacenamiento, memoria, apps, permisos, seguridad | `diagnostico_redmi.ps1` | [4.4](#44-diagnóstico-completo-del-móvil) |
| Respaldo de configuración | Guarda la lista de apps y los ajustes para poder volver atrás | `respaldo_redmi.ps1` | [4.5](#45-respaldo-de-configuración-del-sistema) |
| Optimización reversible | Animaciones, segundo plano, permisos, quitar apps de anuncios (solo las que elijas) | `aplicar_mejoras.ps1` | [4.6](#46-optimización-segura-y-reversible-de-android) |
| Deshacer | Revierte lo aplicado, o restaura desde un respaldo | `revertir_mejoras.ps1` | [4.7](#47-deshacer-cambios-y-restaurar-el-móvil) |
| Monitor USB | Avisa cuando conectás o desconectás un móvil | `aubo monitor` | [4.8](#48-monitoreo-de-conexión-y-desconexión-usb) |
| Tareas programadas | Genera la definición de una copia diaria | `instalar.ps1`, `aubo programar` | [4.9](#49-automatización-con-tareas-programadas) |
| Conexión inalámbrica | WiFi ADB (sin cable). Bluetooth solo para detectar emparejados | `-Wifi`, `aubo wifi-connect`, `aubo bt-detect` | [3B](#opción-b-android-por-wifi-sin-cable-wifi-adb), [3C](#opción-c-bluetooth-qué-puede-y-qué-no-puede-hacer) |
| iPhone / iPad | Solo respaldo completo y diagnóstico básico (sin optimizar) | `aubo respaldo-ios` | [3D](#opción-d-iphone--ios) |

### 1.4 Garantías de seguridad (lo que el kit **siempre** hace)

1. **Nunca borra ni modifica nada en tu móvil al copiar.** La copia usa solo lecturas (`adb shell find/stat`) y `adb pull`. Los manifiestos que genera incluyen `borrado_en_movil: false`.
2. **Simulación primero (DryRun).** Los scripts que cambian cosas (`aplicar_mejoras.ps1`, `revertir_mejoras.ps1`) son **simulación por defecto**; solo actúan con `-Confirmar`. En las copias, `-DryRun` te muestra qué haría sin copiar.
3. **Respaldo obligatorio de menos de 24 horas.** `aplicar_mejoras.ps1 -Confirmar` **se niega** (código 6) si no hay un respaldo de configuración de ese móvil con menos de 24 h.
4. **Lista `NO TOCAR`.** Hay una lista de paquetes críticos (teléfono, ajustes, lanzador, servicios de Google, seguridad del fabricante…) que el kit **nunca** modifica y que **no se puede editar** desde la configuración.
5. **Reversible y sin root.** Cada cambio guarda su comando inverso. No se usa root ni se desbloquea nada.
6. **Nada de borrados en la nube sin permiso.** El modo `sync` (espejo) **borra en Drive** lo que no esté en tu copia local, así que exige `-Force`.
7. **Entradas validadas.** IP, puertos y nombres de paquetes se validan de forma estricta para impedir que un dato mal escrito se convierta en un comando peligroso.

> ⚠️ **Lo que NO garantiza:** que el software esté libre de errores en tu equipo concreto (aún no se probó con hardware real), ni que una app de terceros que quitaste "para el usuario" no te haga falta. Por eso existen la simulación, el respaldo y la reversión.

### 1.5 Receta ultrarrápida (10 minutos, Windows)

Si solo querés copiar tus fotos y archivos al ordenador:

1. Instalá `adb` (sección [2](#2-requisitos-previos-e-instalación-windows-linux-y-macos)) y activá la **Depuración USB** en el móvil ([3A](#opción-a-android-por-cable-usb)).
2. Conectá el móvil con un cable **de datos**, elegí «Transferencia de archivos» y tocá **Permitir** en el aviso del móvil.
3. Abrí PowerShell en la carpeta del kit y ejecutá:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\verificar_entorno.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\backup_sync.ps1 -DryRun
powershell -NoProfile -ExecutionPolicy Bypass -File .\backup_sync.ps1
```

4. Cuando termines, **desactivá la Depuración USB** en el móvil.

---

## 2. Requisitos previos e instalación (Windows, Linux y macOS)

### 2.1 Resumen de lo que necesitás

| Requisito | ¿Obligatorio? | Para qué sirve |
|---|---|---|
| **Android SDK Platform-Tools (`adb`)** | **Sí** | Es el "puente" que habla con el móvil |
| **Depuración USB** activada en el móvil y aviso RSA aceptado | **Sí** | Permite que el ordenador hable con el móvil |
| **Windows PowerShell 5.1 o PowerShell 7+** | Sí en Windows (scripts `.ps1`) | Ejecuta los scripts. En Linux/macOS los `.ps1` corren con `pwsh` (PowerShell 7) |
| **Python 3.10 o superior** | Solo para `backup_sync.sh`, `aubo.sh`/`aubo.ps1` (`aubo_core`) y las pruebas | Los `.ps1` clásicos **no** lo necesitan |
| **`rclone`** + un remoto configurado (por ejemplo `gdrive`) | No (solo para subir a la nube) | Sube la copia a Google Drive u otros |
| **libimobiledevice** o **pymobiledevice3** | No (solo iPhone/iPad) | `idevice_id`, `ideviceinfo`, `idevicepair`, `idevicebackup2` |
| **`adbtop`** | No (opcional) | Diagnóstico avanzado en tiempo real |

### 2.2 Instalar `adb` (Android SDK Platform-Tools)

Página oficial: https://developer.android.com/tools/releases/platform-tools (aceptá los términos y descargá). Enlaces directos de Google:

| Sistema | Descarga |
|---|---|
| Windows | https://dl.google.com/android/repository/platform-tools-latest-windows.zip |
| macOS | https://dl.google.com/android/repository/platform-tools-latest-darwin.zip |
| Linux | https://dl.google.com/android/repository/platform-tools-latest-linux.zip |

**Windows**

1. Descomprimí el `.zip` en **`C:\platform-tools`** (así los scripts lo encuentran solos; también buscan en `%LOCALAPPDATA%\Android\Sdk\platform-tools` y en `%USERPROFILE%\platform-tools`).
2. Comprobá: abrí PowerShell y escribí:
   ```powershell
   C:\platform-tools\adb.exe version
   ```
   Si ves un número de versión, está bien.
3. *(Opcional)* Agregá `C:\platform-tools` a la variable `Path` de Windows para poder escribir solo `adb`. Los scripts del kit **no lo necesitan**: lo buscan en esas carpetas aunque no esté en el `Path`.

**macOS**

1. Descomprimí en `~/platform-tools`.
2. Comprobá en Terminal: `cd ~/platform-tools && ./adb version`.
3. Los scripts también buscan en `~/Library/Android/sdk/platform-tools`, `~/Android/Sdk/platform-tools` y `/opt/platform-tools`.

**Linux**

1. Opción fácil (distribuciones con apt): `sudo apt install adb`. O descomprimí el `.zip` en `~/platform-tools`.
2. Comprobá: `adb version`.
3. Si más adelante `adb devices` muestra `no permissions`: instalá `android-sdk-platform-tools-common` (reglas udev) o agregá tu usuario al grupo `plugdev`.

### 2.3 Instalar Python 3.10+ (solo si vas a usar `aubo` o los `.sh`)

- **Windows:** descargá Python desde https://www.python.org/downloads/ y, al instalar, marcá «Add python.exe to PATH». `aubo.ps1` busca `python3`, `python` y `py`.
- **Linux / macOS:** suele venir instalado. Comprobá con `python3 --version` (necesitás 3.10 o más).
- El núcleo `aubo_core` **solo usa la biblioteca estándar de Python**: no hay que instalar paquetes con `pip`.

### 2.4 Instalar PowerShell 7 (solo Linux/macOS, para los `.ps1`)

Los scripts de diagnóstico, respaldo de configuración y optimización (`optimizador-android/*.ps1`) y `adb-rclone-sync.ps1` son de PowerShell. En Linux y macOS se ejecutan con `pwsh` (PowerShell 7+), descargable desde el sitio oficial de Microsoft. En Linux/macOS, para **copiar archivos** tenés además el equivalente en bash: `backup_sync.sh`.

### 2.5 Instalar `rclone` (opcional, para la nube)

- **Windows:** descargá el `.zip` desde https://rclone.org/downloads/ y poné `rclone.exe` en una carpeta del `Path` (por ejemplo `C:\rclone`), o usá `winget install Rclone.Rclone`.
- Comprobá: `rclone version`.
- La configuración del remoto está en la [sección 4.3](#43-sincronización-con-la-nube-google-drive-y-otros-remotos-vía-rclone).

### 2.6 Instalar libimobiledevice (opcional, solo iPhone/iPad)

El kit usa estas herramientas: `idevice_id`, `ideviceinfo`, `idevicepair`, `idevicebackup2` (y `ifuse` para fotos, solo Linux/macOS). Instalalas con el gestor de paquetes de tu sistema siguiendo la documentación oficial de libimobiledevice (https://libimobiledevice.org/). En Windows hace falta además **Apple Mobile Device Support** (viene con iTunes / la app Dispositivos Apple). Los nombres exactos de paquetes por sistema **no están comprobados por el kit**: PENDIENTE DE VERIFICACIÓN. Detalles y límites en [3D](#opción-d-iphone--ios).

### 2.7 Instalar `adbtop` (opcional)

`adbtop` es una herramienta de terceros (https://github.com/aabolfazl/adbtop, licencia MIT) que **no** se incluye en el kit. Solo se usa si vos la instalás. Según su documentación: macOS `brew install aabolfazl/tap/adbtop`; Linux/macOS con el script de sus *releases*; `cargo install adbtop`; Arch `pacman -S adbtop`. **Windows: PENDIENTE DE VERIFICACIÓN.** Si no la tenés, el kit funciona igual: simplemente informa `disponible: false` y una sugerencia.

### 2.8 Obtener el kit y (opcional) instalarlo con `instalar.ps1`

1. Descomprimí el kit en una carpeta, por ejemplo **`C:\AndroidUSBToolkit\kit`** (Windows) o `~/android-usb-backup-optimizer` (Linux/macOS).
2. **Windows (opcional):** `instalar.ps1` **prepara carpetas y copia el kit; no instala `adb`, `rclone` ni Python**. Primero simulá:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\instalar.ps1 -DryRun
powershell -NoProfile -ExecutionPolicy Bypass -File .\instalar.ps1
```

Qué hace `instalar.ps1` (es repetible sin duplicar nada):

| Paso | Detalle |
|---|---|
| 1 | Crea `C:\AndroidUSBToolkit\{Dispositivos, Dispositivos\_manifiestos, logs, kit}` y copia el kit a `C:\AndroidUSBToolkit\kit` (y `adb-rclone-sync.ps1` e `instalar.ps1` a `C:\AndroidUSBToolkit\`) |
| 2 | Comprueba `adb`, `rclone` y el remoto `gdrive` y te dice qué falta |
| 3 | Con `-RegisterTask`, registra la tarea diaria de las 09:00 (pide tu contraseña de Windows). **Sin ese parámetro solo te muestra el comando** |

Parámetros de `instalar.ps1`: `-Root <carpeta>` (por defecto `C:\AndroidUSBToolkit`), `-RegisterTask`, `-TaskTime` (por defecto `09:00`), `-TaskName` (por defecto `AndroidUSBToolkit\adb-rclone-sync`), `-RemoteName` (por defecto `gdrive`), `-DryRun`. Códigos de salida: `0` correcto, `2` falló la preparación de carpetas, `3` no se pudo registrar la tarea ([sección 5](#5-tabla-de-códigos-de-salida)).

En **Linux/macOS** no hace falta instalar nada: ejecutá los `.sh` desde la carpeta del kit (primero `chmod +x *.sh`).

### 2.9 Cómo ejecutar scripts en Windows (y el aviso de «ejecución de scripts deshabilitada»)

Windows puede bloquear los `.ps1`. La forma que usa toda la documentación del kit es **permitir solo esa ejecución**:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\nombre_del_script.ps1 <opciones>
```

En los ejemplos de este manual escribo a veces solo `.\nombre_del_script.ps1 <opciones>` para acortar. Si Windows te muestra «la ejecución de scripts está deshabilitada», usá la forma larga de arriba.

### 2.10 Comprobar que todo está bien

| Sistema | Comando |
|---|---|
| Windows | `powershell -NoProfile -ExecutionPolicy Bypass -File .\verificar_entorno.ps1` |
| Linux / macOS | `./verificar_entorno.sh` |
| Windows (núcleo Python) | `powershell -NoProfile -ExecutionPolicy Bypass -File .\aubo.ps1 dispositivos` |
| Linux / macOS (núcleo Python) | `./aubo.sh dispositivos` |

Más detalle en [4.1](#41-comprobar-el-entorno). *Nota:* el kit **no tiene** un comando `aubo doctor`; el equivalente real es `aubo dispositivos` (qué móviles ve) junto con `verificar_entorno`.

### 2.11 ¿Dónde se guardan los datos y los registros?

Los archivos que genera el kit (copias, informes, manifiestos, registros) **contienen números de serie y listas de apps**: tratalos como información personal ([sección 7](#7-buenas-prácticas-de-seguridad-y-privacidad)).

**Windows** (carpeta base `C:\AndroidUSBToolkit\`, cambiable con `-Root`, `-LocalRoot`, `-LogDir`, `-Salida`, `-Respaldos`, `-Cambios`):

| Qué | Dónde |
|---|---|
| Copias de `adb-rclone-sync.ps1` | `C:\AndroidUSBToolkit\Dispositivos\<modelo>_<serial>\<categoria>\` |
| Manifiestos de `adb-rclone-sync.ps1` | `C:\AndroidUSBToolkit\Dispositivos\_manifiestos\manifest_adb_rclone_<fecha_hora>_<pid>.json` |
| Registros (logs) | `C:\AndroidUSBToolkit\logs\` |
| Copia de `backup_sync.ps1` | Carpeta `AndroidUSB_Dispositivos` **junto al script** (o la ruta absoluta que pongas en `destino_local`) |
| Estado de `verificar_entorno.ps1` | Carpeta del script (cambiable con `-Salida`) → `estado_usb_<fecha_hora>_<pid>.json` |
| Diagnósticos | `C:\AndroidUSBToolkit\diagnosticos\` |
| Respaldos de configuración | `C:\AndroidUSBToolkit\respaldos\` |
| Manifiestos de cambios y reversiones | `C:\AndroidUSBToolkit\cambios\<serial>\` |
| Copia del kit (por `instalar.ps1`) | `C:\AndroidUSBToolkit\kit\` |

**Linux y macOS** (desde la v3.0 **nunca** se escribe dentro de la carpeta del kit). La carpeta base es, por orden:

1. `$AUBO_DATA_DIR` si la definiste;
2. si no, en **macOS**: `~/Library/Application Support/AndroidUSBToolkit`;
3. si no (Linux): `${XDG_DATA_HOME:-~/.local/share}/AndroidUSBToolkit`.

Dentro hay subcarpetas: `Dispositivos`, `logs`, `estados`, `diagnosticos`, `respaldos`, `cambios` y `AndroidUSB_Dispositivos`. Para elegir tu propia carpeta:

```bash
export AUBO_DATA_DIR=~/MisCopiasAUBO     # solo para esta terminal
./backup_sync.sh -n
```

> ℹ️ En **Windows** las variables `AUBO_DATA_DIR` y similares **no se usan**: la base es siempre `C:\AndroidUSBToolkit` y la cambiás con los parámetros indicados arriba. El comando `aubo` (Python) escribe únicamente en la carpeta que le indiques con `--destino`.
> ℹ️ Con `-DryRun`, `adb-rclone-sync.ps1` no crea carpetas nuevas ni escribe manifiesto (el registro se escribe solo si la carpeta de logs ya existe). `backup_sync` en simulación no copia archivos, pero sí puede crear la carpeta raíz de destino y guardar su manifiesto con `dry_run: true`.

---

## 3. Cómo conectar tu móvil al ordenador, paso a paso

Elegí **una** de las opciones. La **A (cable USB)** es la más sencilla y es la base de las demás.

| Opción | Cuándo usarla | ¿Necesita cable? | Estado de verificación |
|---|---|---|---|
| **A. USB** | Siempre; es el método principal | Sí | Simulado (E2/E3); móvil real PENDIENTE DE VERIFICACIÓN |
| **B. WiFi ADB** | Querés copiar sin cable (PC y móvil en la misma red) | Solo para el primer paso | Simulado; hardware real PENDIENTE DE VERIFICACIÓN |
| **C. Bluetooth** | Solo para *detectar* móviles emparejados | No | **No sirve para copiar**; detección simulada |
| **D. iPhone** | Respaldo completo de iPhone/iPad | Sí | Simulado; iPhone real PENDIENTE DE VERIFICACIÓN |

### Opción A: Android por cable USB

#### A.1 Antes de empezar

- Usá un cable USB **de datos** (hay cables que solo cargan). Si podés, el original del móvil.
- Podés conectar **uno o varios** móviles: los scripts los distinguen por su número de serie.

#### A.2 Activar las Opciones de desarrollador

1. Abrí **Ajustes → Sobre el teléfono** (en español de España suele decir **«Acerca del teléfono»**).
2. Tocá **7 veces seguidas** la entrada de la versión del sistema. El móvil avisará «Ya eres desarrollador» (puede pedir tu PIN o patrón).
   - **Xiaomi / Redmi (HyperOS):** tocá **«Versión de OS»** / «Versión del sistema operativo» (puede llamarse «Versión de HyperOS»; el nombre exacto: PENDIENTE DE VERIFICACIÓN en tu móvil). En MIUI: **«Versión de MIUI»**. En Xiaomi **no** sirve «Número de compilación».
   - **Otras marcas (Samsung, Pixel, etc.):** lo habitual es tocar 7 veces **«Número de compilación»** (dentro de «Información del software» en Samsung). Es práctica general de Android; los nombres de menú exactos de cada marca **no están comprobados por el kit** (PENDIENTE DE VERIFICACIÓN).

#### A.3 Activar la Depuración USB

1. Volvé a **Ajustes → Ajustes adicionales → Opciones de desarrollador** (en otras marcas la ruta cambia; buscá «Opciones de desarrollador» en el buscador de Ajustes).
2. Activá **Depuración USB** y aceptá el aviso.
3. *(Xiaomi, opcional y **no necesario** para copiar archivos)*: «Instalar vía USB» y «Depuración USB (Ajustes de seguridad)». Pueden pedir cuenta Mi y SIM. **No las actives si no las necesitás.**

#### A.4 Conectar y aceptar la huella RSA

1. Conectá el móvil al ordenador con el cable.
2. En el móvil, bajá el panel de notificaciones, tocá la notificación de USB y elegí **«Transferencia de archivos»** (puede aparecer como «Transferencia de archivos / Android Auto»).
3. En la pantalla del móvil aparece **«¿Permitir depuración USB?»** con la **huella RSA** del ordenador. Marcá «Permitir siempre desde este equipo» **solo si es tu ordenador** y tocá **Permitir**. *(El texto exacto del aviso depende del móvil: PENDIENTE DE VERIFICACIÓN.)*

#### A.5 Comprobar que aparece como `device`

En el ordenador, abrí una terminal en la carpeta de `platform-tools` y escribí:

```powershell
.\adb.exe devices        # Windows (PowerShell)
```
```bash
./adb devices            # macOS / Linux (en la carpeta platform-tools)
adb devices              # si adb está en el PATH
```

Resultado esperado (el número de serie será el de tu móvil):

```
List of devices attached
<SERIAL>    device
```

| Lo que ves | Qué significa | Qué hacer |
|---|---|---|
| `<SERIAL>    device` | ✅ Autorizado y listo | Seguí adelante |
| `<SERIAL>    unauthorized` | Falta aceptar el aviso RSA | Desbloqueá el móvil y tocá **Permitir**. Si no aparece: desconectá, reconectá y/o apagá y encendé la Depuración USB |
| Lista vacía | El ordenador no ve el móvil | Cable solo de carga, modo USB no es «Transferencia de archivos», Depuración USB apagada o falta el driver (Windows) |
| `no permissions` (Linux) | Faltan reglas del sistema | `android-sdk-platform-tools-common` o grupo `plugdev` |
| `offline` | Conexión colgada | Desconectá y reconectá el cable; reiniciá adb: `adb kill-server` y luego `adb devices` |

#### A.6 Driver USB en Windows (solo si el móvil no aparece)

- Para **transferir archivos (MTP)** Windows usa su driver integrado.
- Para **ADB**, si no aparece: Google publica una tabla de drivers de fabricantes en https://developer.android.com/studio/run/oem-usb (el enlace de Xiaomi lleva a un foro; el archivo directo del driver Xiaomi: PENDIENTE DE VERIFICACIÓN).
- El «Google USB Driver» está pensado para dispositivos Google y **no incluye Xiaomi** en su `.inf` original; no lo toques salvo que sepas lo que hacés.
- macOS y Linux **no** necesitan driver USB.

#### A.7 Varios móviles a la vez

Si conectás más de uno, indicá cuál con `-Serial <SERIAL>` (scripts `.ps1`) o `-s <SERIAL>` (`.sh`). Si no lo indicás, los scripts de optimización **se detienen y te lo piden**; los scripts de copia respaldan **todos** los autorizados.

### Opción B: Android por WiFi, sin cable (WiFi ADB)

**Idea:** primero el móvil se conecta **una vez por cable** y se le dice que acepte conexiones por red; después ya podés desconectar el cable. Es el **método inalámbrico principal** del kit (el Bluetooth no sirve para esto: ver [3C](#opción-c-bluetooth-qué-puede-y-qué-no-puede-hacer)).

> ⚠️ **Seguridad:** la conexión de `adb tcpip` + `adb connect` **no va cifrada**. Usala **solo en redes de confianza** (tu casa, no un WiFi público) y desactivá la depuración al terminar. Hardware real por WiFi: **PENDIENTE DE VERIFICACIÓN** (solo se probó con `adb` simulado, E2).

#### B.1 Requisitos

- Móvil y ordenador en la **misma red WiFi**.
- **Depuración USB** activada y el ordenador ya autorizado (aviso RSA) por cable (Opción A).

#### B.2 Averiguar la IP del móvil

- En el móvil: **Ajustes → WiFi →** tocá tu red conectada y buscá «Dirección IP» (es un número con cuatro grupos separados por puntos).
- O con el móvil conectado por USB: `adb shell ip addr show wlan0`.

En los ejemplos uso `198.51.100.10` (documentación). **Reemplazala por la de tu móvil.**

#### B.3 Paso 1 · Simular (no ejecuta nada)

| Qué querés usar | Comando de simulación |
|---|---|
| Copia (Windows) | `.\backup_sync.ps1 -Wifi -WifiIp 198.51.100.10 -DryRun` |
| Copia a nube (Windows) | `.\adb-rclone-sync.ps1 -Wifi -WifiIp 198.51.100.10 -DryRun` |
| Copia (Linux/macOS) | `./backup_sync.sh --wifi --wifi-ip 198.51.100.10 -n` |
| Solo conectar (cualquier SO) | `aubo wifi-connect --ip 198.51.100.10` |

La simulación **solo muestra** los dos comandos previstos:

```
adb tcpip 5555
adb connect 198.51.100.10:5555
```

> ℹ️ En simulación **no se conecta nada**. Por eso, si el móvil todavía no figura en `adb devices` como `198.51.100.10:5555`, `backup_sync` termina con código **3** («ningún móvil autorizado») y `aubo plan-backup` también con código **3**, avisando que «simulación: no se conectó». Es normal: la simulación sirve para **ver los comandos**.

#### B.4 Paso 2 · Conectar de verdad

Con el móvil **todavía conectado por USB**:

```powershell
# Windows: respalda por WiFi (hace adb tcpip + adb connect y luego copia)
.\backup_sync.ps1 -Wifi -WifiIp 198.51.100.10 -WifiPuerto 5555
```
```bash
# Linux / macOS
./backup_sync.sh --wifi --wifi-ip 198.51.100.10 --wifi-puerto 5555
```
```bash
# Solo conectar (con el núcleo aubo): sin --confirmar es simulación
aubo wifi-connect --ip 198.51.100.10 --puerto 5555 --confirmar
```

Qué hace por dentro: `adb -s <SERIAL_USB> tcpip <puerto>` (si hay un móvil por USB; **no toca datos**: solo cambia el modo de `adbd` del móvil hasta que se reinicie), espera 2 segundos y ejecuta `adb connect IP:puerto` (hasta **3 intentos**).

#### B.5 Paso 3 · Verificar

Ya podés **desconectar el cable**. Comprobá:

```
adb devices
List of devices attached
198.51.100.10:5555    device
```

#### B.6 Opciones útiles de WiFi (cada script usa su propio nombre de parámetro)

| Qué querés | `.ps1` (Windows) | `.sh` (Linux/macOS) | `aubo` |
|---|---|---|---|
| Activar WiFi | `-Wifi` | `--wifi` (o `-w`) | `wifi-connect --ip …` o `--wifi IP[:PUERTO]` |
| IP del móvil | `-WifiIp <IP>` | `--wifi-ip <IP>` | `--ip <IP>` / `--wifi IP:PUERTO` |
| Puerto (defecto 5555) | `-WifiPuerto <N>` | `--wifi-puerto <N>` | `--puerto <N>` |
| No hacer `adb tcpip` (el móvil ya está en modo TCP) | `-WifiSinTcpip` | `--wifi-sin-tcpip` | `--sin-tcpip` (solo en `wifi-connect`) |
| Elegir el móvil USB para `tcpip` | `-Serial <SERIAL>` | `-s <SERIAL>` | `--serial <SERIAL>` (solo en `wifi-connect`) |
| Perfil de transporte | `-PerfilTransporte usb\|wireless` | `--perfil-transporte usb\|wireless` | `--transporte` o `--profile usb\|wireless` |
| Simulación | `-DryRun` | `-n` / `--dry-run` | sin `--confirmar` (wifi-connect y plan-backup) o `--dry-run` |

> 💡 `aubo dispositivos`, `aubo info` y `aubo diag` con `--wifi` **sí ejecutan** la conexión (son de lectura) salvo que agregues `--dry-run`. En `aubo plan-backup --wifi …` la conexión solo se ejecuta con `--confirmar`, y siempre hace `adb tcpip` (no tiene `--sin-tcpip`). Si necesitás evitar `tcpip`, conectá antes con `aubo wifi-connect --ip <IP_DEL_MOVIL> --sin-tcpip --confirmar` y después usá `aubo plan-backup --id <IP_DEL_MOVIL>:5555 …`.

Disponible en: `backup_sync.ps1/.sh`, `adb-rclone-sync.ps1`, `diagnostico_redmi.ps1` y `aubo`. **No** tienen opciones WiFi `respaldo_redmi.ps1`, `aplicar_mejoras.ps1` ni `revertir_mejoras.ps1`: para ellos conectate por WiFi antes y usá `-Serial <IP_DEL_MOVIL>:5555`, que es como aparece en `adb devices`.

Ejemplos:

```powershell
.\diagnostico_redmi.ps1 -Wifi -WifiIp 198.51.100.10 -Adbtop     # diagnóstico por WiFi
aubo plan-backup --wifi 198.51.100.10:5555 --origen /sdcard/DCIM --destino ~/copias
```

#### B.7 Guardar tu IP preferida en `config_sync.json`

Para no escribir la IP cada vez, editá estas claves de `config_sync.json` (en la raíz del kit):

```json
"perfil_transporte": "wireless",
"wifi_ip": "198.51.100.10",
"wifi_puerto": 5555
```

- Con `"perfil_transporte": "wireless"` y `wifi_ip` relleno **no hace falta** escribir `-Wifi`.
- `-PerfilTransporte usb` (o `--perfil-transporte usb`) lo anula para esa ejecución.
- El kit se publica con `wifi_ip` **vacío**: no guarda ninguna IP. Si la completás, **no compartas ese archivo**.
- En modo `wireless` solo se respalda el móvil `IP:puerto` (no se duplica el mismo móvil por USB y por WiFi).

#### B.8 Volver a modo USB

```
adb -s 198.51.100.10:5555 usb
```

- `adb disconnect 198.51.100.10:5555` **solo cierra la conexión desde el ordenador**; el móvil sigue en modo TCP.
- El modo TCP también se desactiva **al reiniciar el móvil**.

#### B.9 Android 11 o superior: «Depuración inalámbrica» (sin cable)

Android 11+ ofrece **Opciones de desarrollador → Depuración inalámbrica**, que permite emparejar con `adb pair <IP>:<puerto>` y un **código de 6 dígitos**, sin cable. Es **interactivo y el kit no lo automatiza**. Después de emparejar, usá `-WifiSinTcpip` (o `--wifi-sin-tcpip` / `--sin-tcpip`) con la IP **y el puerto que muestra el móvil** (suele ser distinto de 5555). El texto exacto de los menús en HyperOS: PENDIENTE DE VERIFICACIÓN.

#### B.10 Validaciones y errores de WiFi

IP: IPv4 estricta (0–255 en cada grupo) o nombre de host válido; puerto: 1–65535. Cualquier otra cosa (`;`, `$( )`, espacios, `-s`…) se **rechaza sin llamar a `adb`**: exit **1** en los scripts de respaldo, **2** en el diagnóstico y en `aubo`.

### Opción C: Bluetooth (qué puede y qué NO puede hacer)

> 🔵 **Resumen claro:** **Bluetooth NO tiene ADB nativo estándar.** El kit **no puede** copiar archivos ni diagnosticar tu móvil por Bluetooth. Para trabajar sin cable usá **WiFi ADB** (Opción B), que es el método inalámbrico principal y recomendado.

**¿Por qué?** `adb` solo se comunica por **USB** o por **red TCP/IP (WiFi)**. No existe un modo estándar de `adb` sobre Bluetooth, así que el kit no inventa uno.

**¿Para qué sirve entonces `aubo bt-detect`?** Solo para **listar los dispositivos Bluetooth emparejados con tu ordenador**. Es **solo lectura**:

- no se conecta, no empareja y **no transfiere datos**;
- las direcciones MAC se muestran **enmascaradas** (`XX:XX:XX:XX:ab:cd`) salvo que uses `--mostrar-direcciones`.

```bash
aubo bt-detect
aubo bt-detect --so windows                  # forzar el sistema (linux | macos | windows)
aubo bt-detect --mostrar-direcciones         # mostrar las MAC completas (privacidad: no las compartas)
```

Qué herramienta usa cada sistema:

| Sistema | Comando interno |
|---|---|
| Linux | `bluetoothctl devices Paired` (si no, `bluetoothctl paired-devices`) |
| macOS | `system_profiler SPBluetoothDataType -json` |
| Windows | `Get-PnpDevice -Class Bluetooth` (aproximado: puede incluir el adaptador y servicios) |

Si no hay herramienta o adaptador, devuelve `dispositivos: []`, `disponible: false` y la nota **PENDIENTE DE VERIFICACIÓN**, con código de salida `0`. Con hardware real: PENDIENTE DE VERIFICACIÓN.

### Opción D: iPhone / iOS

> 🍎 **Alcance real:** con un iPhone/iPad el kit puede **listar, mostrar información básica y hacer un respaldo completo**. **No** puede optimizar, quitar apps, cambiar ajustes ni tocar permisos. Todo en iPhone real: **PENDIENTE DE VERIFICACIÓN**.

#### D.1 Qué instalar

- **libimobiledevice** (`idevice_id`, `ideviceinfo`, `idevicepair`, `idevicebackup2`) es el backend **soportado y recomendado**.
- En **Windows**, además, Apple Mobile Device Support (viene con iTunes / Dispositivos Apple).
- `pymobiledevice3` figura como **hoja de ruta** (alternativa para Windows/macOS/Linux sin compilar libimobiledevice): hoy el kit solo puede **armar el comando de respaldo** con él, pero **no lista dispositivos** con ese backend. Si tenés libimobiledevice, el kit lo prefiere.

#### D.2 Emparejar («Confiar en este ordenador»)

1. Conectá el iPhone con un cable.
2. **Desbloqueá** el iPhone.
3. Cuando aparezca **«¿Confiar en este ordenador?»**, tocá **Confiar** e ingresá tu código.
4. Comprobá: `aubo dispositivos`. Si ves el estado `listo` → emparejado. Si ves `no_autorizado` → desbloqueá el iPhone y tocá «Confiar» (el kit lo comprueba con `idevicepair -u <UDID> validate`). El comando estándar de libimobiledevice para emparejar es `idevicepair pair` (el kit solo usa `validate`).

#### D.3 Qué se puede hacer

```bash
aubo dispositivos                                   # lista Android e iOS (solo lectura)
aubo info --id <UDID>                               # modelo, versión de iOS, nombre, si el respaldo es cifrado
aubo respaldo-ios --id <UDID> --destino ~/ios       # SIMULACIÓN: muestra el comando
aubo respaldo-ios --id <UDID> --destino ~/ios --confirmar   # respaldo real
```

El respaldo real ejecuta: `idevicebackup2 -u <UDID> backup --full <destino>`. Puede tardar y ocupar mucho espacio: asegurate de tener disco libre.

#### D.4 Limitaciones reales de iOS frente a Android

| Función | Android (ADB) | iPhone (kit) |
|---|---|---|
| Listar y ver información | ✅ | ✅ |
| Copia incremental de carpetas con `adb pull` | ✅ | ❌ No: iOS no expone carpetas así |
| Respaldo completo del sistema/apps | ❌ (`adb backup` está obsoleto) | ✅ con `idevicebackup2` |
| Copiar fotos DCIM | ✅ | Solo con `ifuse` (Linux/macOS), **sin comando propio en el CLI actual**; no disponible en Windows |
| Debloat, ajustes del sistema, permisos por app | ✅ (sin root) | ❌ **Imposible** por USB sin jailbreak |
| Acceso a datos internos de las apps | Limitado | ❌ (sandbox) |
| Respaldo cifrado | — | Depende del iPhone. Si es cifrado, la contraseña la gestionás **vos**; el kit **no la guarda** |

Verificar un respaldo con `idevicebackup2 info` y la gestión de respaldos cifrados figuran como hoja de ruta (PENDIENTE DE VERIFICACIÓN).

---

## 4. Guía paso a paso de todas las funciones

### Cómo leer el campo `evidencia` de los informes

Casi todos los informes JSON del kit incluyen un campo `evidencia` con el nivel de confianza (escala LLP E0–E6). En este kit significa:

| Código | Qué significa |
|---|---|
| **E0** | No hay `adb`: no se puede comprobar nada |
| **E1** | Solo se comprobó el entorno: hay `adb` pero ningún móvil autorizado |
| **E2** | **Simulación**: `adb`/`rclone`/iOS simulados (mocks). Es lo que usan todas las pruebas del kit |
| **E3_software** | Pruebas de software repetibles en integración continua (sin hardware USB) |
| **E4** | **Una** ejecución con un móvil real (los scripts lo asignan solos cuando el `adb` no es simulado) |
| **E5 / E6** | Reservados para replicación sostenida (varios equipos, marcas y fechas). **Los scripts nunca los asignan** |

> **Simulación ≠ experimento real.** Cualquier resultado sin hardware real es E2/E3_software.
> (Algunos documentos antiguos del kit, como `GUIA_VINCULACION.md` y `PLAN_MEJORA.md`, conservan una escala histórica distinta; la vigente es la de esta tabla, la del `README.md`.)

---

### 4.1 Comprobar el entorno

🟢 **Solo lectura.** Es el primer paso de todo: detecta `adb`, `fastboot`, `rclone`, `adbtop` (solo si está presente), las herramientas MTP y los móviles conectados.

**Windows**

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\verificar_entorno.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File .\verificar_entorno.ps1 -Salida C:\AndroidUSBToolkit\estados -Remoto gdrive
```

**Linux / macOS**

```bash
chmod +x *.sh                 # solo la primera vez
./verificar_entorno.sh
./verificar_entorno.sh -o ~/estados -r gdrive
```

| Opción `.ps1` | Opción `.sh` | Qué hace |
|---|---|---|
| `-Salida <carpeta>` | `-o` / `--salida <carpeta>` | Dónde guardar el JSON (en Windows, por defecto la carpeta del script) |
| `-Remoto <nombre>` | `-r` / `--remoto <nombre>` | Remoto de `rclone` a comprobar (por defecto el de `config_sync.json`, o `gdrive`) |
| — | `-h` / `--help` | Ayuda |

**Qué verás:** un resumen en pantalla (host, `rclone`, `adb`, `fastboot`, cuántos móviles detectados y autorizados, herramientas MTP, evidencia y lista de *pendientes*) y un archivo **`estado_usb_<AAAAMMDD_HHMMSS>_<pid>.json`** en formato LLP compacto (sin `null`; sin el nombre de tu PC).

**Con el núcleo `aubo` (Python):**

```bash
aubo dispositivos        # Android (adb) + iOS (libimobiledevice), solo lectura
aubo info --id <SERIAL_O_UDID>
aubo perfiles            # perfiles de fabricante (xiaomi_hyperos, samsung_oneui, pixel_aosp, generic_android)
```

`aubo dispositivos` muestra el estado de cada móvil: `listo` (autorizado), `no_autorizado`, `sin_permisos` o `desconectado`. Si no encuentra ningún móvil, termina con código **3** y la nota «PENDIENTE DE VERIFICACIÓN con hardware real» (no es un error del programa: simplemente no hay móvil).

**Códigos de salida:** `verificar_entorno.*` termina en `0` aunque no haya móvil (el resultado va dentro del JSON). En `.sh`, `2` si la opción es desconocida y `1` si no puede crear la carpeta de salida.

---

### 4.2 Copia de seguridad local del móvil al ordenador

🟡 **Copia archivos al ordenador. Nunca borra ni modifica nada en el móvil.**

Hay tres formas de hacerlo; elegí la que te quede cómoda:

| Herramienta | Sistema | Para quién | Cómo elige qué copiar |
|---|---|---|---|
| `backup_sync.ps1` / `backup_sync.sh` | Windows / Linux y macOS | Quien quiere elegir **sus** carpetas | Lee `config_sync.json` (origenes) |
| `adb-rclone-sync.ps1` | Windows (y `pwsh`) | Quien quiere copia **+ subida a Drive** con SHA256 por archivo | Carpetas fijas: `/sdcard/DCIM/Camera`, `/sdcard/Download`, `/sdcard/Documents` |
| `aubo plan-backup` | Windows / Linux / macOS | Una carpeta a la vez, con plan visible | `--origen` en cada ejecución |

#### 4.2.1 `backup_sync` (según `config_sync.json`)

**Paso 1 · Simular (recomendado siempre primero):**

```powershell
.\backup_sync.ps1 -DryRun            # Windows
```
```bash
./backup_sync.sh -n                  # Linux / macOS  (también --dry-run)
```

Verás líneas como `[DCIM] (dry-run) copiar: <archivo> (<bytes> bytes)` y los totales. No se copia ningún archivo.

**Paso 2 · Copiar de verdad:**

```powershell
.\backup_sync.ps1
```
```bash
./backup_sync.sh
```

**Opciones:**

| Opción `.ps1` | Opción `.sh` | Qué hace |
|---|---|---|
| `-Config <archivo>` | `-c` / `--config <archivo>` | Usar otra configuración (por defecto `config_sync.json` junto al script) |
| `-Serial <SERIAL>` | `-s` / `--serial <SERIAL>` | Copiar solo ese móvil |
| `-DryRun` | `-n` / `--dry-run` / `-DryRun` | Simulación |
| `-Modo tamano\|tamano_mtime` | `-m` / `--modo tamano\|tamano_mtime` | Modo incremental (ver más abajo) |
| `-Wifi`, `-WifiIp`, `-WifiPuerto`, `-WifiSinTcpip`, `-PerfilTransporte` | `--wifi`, `--wifi-ip`, `--wifi-puerto`, `--wifi-sin-tcpip`, `--perfil-transporte` | WiFi ADB ([Opción B](#opción-b-android-por-wifi-sin-cable-wifi-adb)) |

**Dónde queda la copia:** `<destino_local>/<modelo>_<serial>/<categoria>/…` y un manifiesto `manifest_<fecha_hora>_<pid>.json` con el resumen (copiados, omitidos, actualizados, errores, `borrado_en_movil: false`). Ubicación base: ver [2.11](#211-dónde-se-guardan-los-datos-y-los-registros).

**Cómo decide qué copiar (explicado fácil):**

1. Pide al móvil la lista de archivos con su tamaño.
2. Si el archivo **ya existe en el ordenador con el mismo tamaño** → **lo omite** (no lo vuelve a copiar).
3. Si existe con **otro tamaño** → lo vuelve a copiar y **reemplaza la copia local** (nunca el móvil).
4. Si **no existe** → lo copia con `adb pull -a` (conserva la fecha del archivo).
5. Si la copia de un archivo **nuevo** falla a mitad, borra **solo ese archivo local incompleto** para no dejar una copia rota (nunca toca el móvil).

**Primera, segunda y tercera copia:** la primera copia todo; la segunda omite todo lo que no cambió (muy rápida); la tercera copia solo lo nuevo o modificado.

**Modos incrementales:**

| Modo | Cómo decide si ya lo tiene | Cuándo conviene |
|---|---|---|
| `tamano` (**por defecto** en `backup_sync` y `adb-rclone-sync.ps1`) | Mismo tamaño ⇒ omitir | Rápido. **No detecta** ediciones que no cambien el tamaño |
| `tamano_mtime` | Mismo tamaño **y** misma fecha de modificación (tolerancia ±2 s) ⇒ omitir | Detecta ediciones de igual tamaño (recomendado si editás archivos en el móvil) |

Cómo activarlo: `-Modo tamano_mtime` (`backup_sync.ps1`), `-m tamano_mtime` (`backup_sync.sh`), `-ModoIncremental tamano_mtime` (`adb-rclone-sync.ps1`), `--modo tamano_mtime` (`aubo plan-backup`, donde **ya es el valor por defecto**), o `"modo_incremental": "tamano_mtime"` en `config_sync.json`. Lo que escribas en la línea de comandos **gana** sobre la configuración.

**Nombres de archivo y carpetas (sanitización automática sin colisiones):** Android admite nombres que Windows no. Para que la copia funcione en cualquier sistema, el kit adapta los nombres **solo de la copia local** (el móvil no se toca) y te avisa con `AVISO nombre adaptado`:

| En el móvil | Copia local |
|---|---|
| `punto final.` (termina en punto) | `punto final_` |
| `espacio final ` (termina en espacio) | `espacio final_` |
| `bad:name?.txt` (caracteres `< > : " \| ? *`) | `bad_name_.txt` |
| `CON.txt` (nombre reservado de Windows) | `_CON.txt` |

**¿Y si dos nombres acabarían iguales?** (por ejemplo `colision.` y `colision ` → ambos `colision_`, o `Foto.jpg` y `foto.jpg` en Windows, que no distingue mayúsculas). El **primero** que no necesitó adaptación conserva su nombre y los demás reciben un sufijo fijo **`~` + 6 caracteres** (los primeros 6 hexadecimales del SHA-256 de la ruta original), antes de la extensión. Por ejemplo `foto~a1b2c3.jpg` (esos 6 caracteres dependen de la ruta). Siempre sale el mismo resultado para la misma entrada y **ninguna copia pisa a otra**. La misma regla se aplica en `backup_sync.sh`, `backup_sync.ps1`, `adb-rclone-sync.ps1` y `aubo_core`.

#### 4.2.2 `adb-rclone-sync.ps1` (copia con manifiesto SHA256, y subida a Drive opcional)

```powershell
.\adb-rclone-sync.ps1 -DryRun -SkipRclone       # simula la copia, sin tocar la nube
.\adb-rclone-sync.ps1 -SkipRclone               # copia solo local
.\adb-rclone-sync.ps1 -Setup                    # solo prepara C:\AndroidUSBToolkit y copia el kit (no hace backup)
```

- Carpetas del móvil: `/sdcard/DCIM/Camera`, `/sdcard/Download`, `/sdcard/Documents`.
- Destino: `C:\AndroidUSBToolkit\Dispositivos\<modelo>_<serial>\<categoria>\` (cambiable con `-LocalRoot`).
- Escribe un **manifiesto** con el **SHA256 de cada archivo** en `Dispositivos\_manifiestos\`. Con `-DryRun` **no** lo escribe.
- Opciones de copia: `-Serial`, `-ModoIncremental tamano|tamano_mtime`, `-LogDir`, `-SkipRclone`, `-Setup` (con `-Root` para elegir la carpeta base), y las de WiFi (`-Wifi`, `-WifiIp`, `-WifiPuerto`, `-WifiSinTcpip`, `-PerfilTransporte`). Las de la nube están en la [4.3](#43-sincronización-con-la-nube-google-drive-y-otros-remotos-vía-rclone).
- Si no pasás `-SkipRclone` y no tenés `rclone` o el remoto `gdrive`, **la copia local igual se hace**, pero el script termina con código **3** y te muestra los pasos para configurar `rclone`.

#### 4.2.3 `aubo plan-backup` (plan visible, una carpeta por vez)

```bash
# 1) Simulación (por defecto): muestra el plan, no copia nada
aubo plan-backup --id <SERIAL> --origen /sdcard/DCIM --destino ~/copias --modo tamano_mtime

# 2) Copia real: solo con --confirmar
aubo plan-backup --id <SERIAL> --origen /sdcard/DCIM --destino ~/copias --confirmar
```

La copia queda en `<destino>/<modelo>_<id>/<última carpeta del origen>/…`. El resultado JSON incluye `plan.totales` (copiar / actualizar / omitir), `plan.colisiones` y `borrado_en_movil: false`. Sale con código `0` si todo fue bien, `2` si falló algún archivo o el origen no es válido, y `3` si no hay móviles (o falla la conexión WiFi). El `--id` es obligatorio (salvo que uses `--wifi IP[:PUERTO]`). `aubo` aplica siempre las reglas de nombres de Windows para que la copia sea portable.

> ⚠️ **Importante:** esta copia es una **copia de tus archivos** (fotos, descargas, documentos), **no** una imagen del sistema ni de las apps. Para el estado de las apps y los ajustes usá el respaldo de configuración ([4.5](#45-respaldo-de-configuración-del-sistema)).

---

### 4.3 Sincronización con la nube (Google Drive y otros remotos vía `rclone`)

🟡/🔴 Sube a la nube la copia que ya tenés en el ordenador (nunca desde el móvil directamente). `rclone` es opcional; el kit funciona sin él.

#### 4.3.1 Configurar `rclone` y el remoto `gdrive`

1. Instalá `rclone` ([2.5](#25-instalar-rclone-opcional-para-la-nube)) y comprobá: `rclone version`.
2. Ejecutá el asistente: `rclone config` y respondé así (según el asistente oficial):

| Pregunta | Respuesta |
|---|---|
| `n/s/q>` | `n` (New remote) |
| `name>` | `gdrive` |
| `Storage>` | `drive` (Google Drive) |
| `client_id>` / `client_secret>` | tu propio client_id (ver nota) |
| `scope>` | `1` (acceso completo) |
| `service_account_file>` | Enter (vacío) |
| `Edit advanced config?` | `n` |
| `Use web browser to automatically authenticate rclone with remote?` | `y` → se abre el navegador → iniciá sesión → **Permitir** |
| `Configure this as a Shared Drive (Team Drive)?` | `n` |
| `Keep this "gdrive" remote?` | `y` |

> **Nota sobre `client_id`:** rclone avisó que su `client_id` compartido «se retira y dejará de funcionar durante 2026» y que conviene crear uno propio (https://rclone.org/drive/#making-your-own-client-id). Si el compartido sigue funcionando hoy: PENDIENTE DE VERIFICACIÓN. La configuración en tu PC y la subida real a Drive: PENDIENTE DE VERIFICACIÓN.

3. Verificá: `rclone listremotes` (debe mostrar `gdrive:`) y `rclone lsd gdrive:` (lista tus carpetas de Drive).

> Si `gdrive:` no aparece, `adb-rclone-sync.ps1` lo detecta, **no sube nada** y muestra estos pasos en el registro.

#### 4.3.2 Los tres modos de subida (`adb-rclone-sync.ps1 -Mode`)

| Modo | Comando `rclone` | ¿Borra en Drive? | ¿Pisa un archivo de Drive más nuevo? |
|---|---|---|---|
| `copy` (**por defecto**, seguro) | `rclone copy` | **No** | Sí, si es distinto |
| `incremental` (inteligente) | `rclone copy --update` (+ `--checksum`) | **No** | **No** (conserva el de Drive si su fecha es más nueva) |
| `sync` (espejo) | `rclone sync` | 🔴 **Sí** (borra en Drive lo que no esté en tu copia local) | Sí |

**`copy` vs `sync`, en una frase:** `copy` solo **añade o actualiza** en Drive; `sync` deja Drive **idéntico** a tu carpeta local, **borrando** de Drive todo lo que no esté en local. Por eso `sync` **exige `-Force`**:

```powershell
.\adb-rclone-sync.ps1 -Mode sync -DryRun       # 1) simula (permitido sin -Force; no borra nada)
.\adb-rclone-sync.ps1 -Mode sync               # 2) SIN -Force: se rechaza con código 5 (no hace nada)
.\adb-rclone-sync.ps1 -Mode sync -Force        # 3) espejo real: BORRA en Drive lo que falte en local
```

> ⚠️ **Antes de usar `sync`:** si borraste una foto de tu copia local, `sync` la borrará también de Drive. Si dudás, usá `copy` o `incremental`.

#### 4.3.3 Perfiles de `rclone` (`-Profile` o `-RcloneProfile`)

`-Profile` es un alias de `-RcloneProfile`. Valores: `auto` (por defecto), `small`, `large`, `slow`.

| Perfil | Para qué | transfers | checkers | drive-chunk-size | buffer-size | tpslimit | RAM estimada* |
|---|---|---|---|---|---|---|---|
| base (flags del usuario; es lo que usa `auto` si no hay archivos) | — | 6 | 12 | 64M | 32M | 8 | ~576 MiB |
| `small` | Muchos archivos chicos | 12 | 24 | 16M | 16M | 8 | ~384 MiB |
| `large` | Videos grandes | 3 | 6 | 128M | 64M | 10 | ~576 MiB |
| `slow` | Conexión lenta o con datos limitados | 2 | 4 | 32M | 16M | 2 | ~96 MiB |

\* Estimación según la documentación de `rclone` (transfers × (chunk + buffer)); medición real: PENDIENTE DE VERIFICACIÓN.

Todos los perfiles añaden: `--fast-list --checksum --drive-stop-on-upload-limit --retries 5 --exclude *.tmp --exclude *.cache --exclude Thumbs.db` (y `--drive-pacer-burst`).

**`auto`** elige `large` si ≥ 50 % de los bytes están en archivos de más de 100 MB o si la mediana es ≥ 100 MB; si no, `small`; y si no hay archivos, usa los flags base.

#### 4.3.4 Límite de ancho de banda `-BwLimit`

Para no saturar tu conexión: `-BwLimit 1M` agrega `--bwlimit 1M` (1 MB/s, por ejemplo).

#### 4.3.5 Ejemplos listos para copiar

```powershell
.\adb-rclone-sync.ps1 -DryRun                                   # simula todo (copia + nube)
.\adb-rclone-sync.ps1 -Mode copy                                # copia + sube con rclone copy
.\adb-rclone-sync.ps1 -Mode incremental -Profile auto           # el de la tarea programada diaria
.\adb-rclone-sync.ps1 -Mode copy -Profile slow -BwLimit 1M      # conexión lenta, tope de 1 MB/s
.\adb-rclone-sync.ps1 -SkipRclone                               # solo copia local
```

Otros parámetros de nube: `-RemoteName` (por defecto `gdrive`) y `-RemoteDestBase` (por defecto `gdrive:AndroidUSB-Dispositivos`; cada móvil va a `…/<modelo>_<serial>`).

#### 4.3.6 Subir desde `backup_sync`

También podés subir con `backup_sync` activando `rclone` en `config_sync.json` (por defecto **desactivado**):

```json
"rclone": { "habilitado": true, "remoto": "gdrive", "carpeta_remota": "AndroidUSB-Backups" }
```

Usa siempre `rclone copy` (**no borra en Drive**) y excluye los `manifest_*.json`. Si `rclone` no está o el remoto no existe, lo anota como PENDIENTE DE VERIFICACIÓN. Si `rclone` falla, el código de salida es **4**. (Importante: el campo `remoto` viene como `NOMBRE_REMOTO` de ejemplo; hay que cambiarlo.)

> ⚠️ **Límite de la decisión de `incremental`:** se basa en **fechas de modificación**, no en «qué contenido es más nuevo». Si hay desfase de reloj, puede omitir o subir de más. Comportamiento real contra Google Drive: PENDIENTE DE VERIFICACIÓN.

---

### 4.4 Diagnóstico completo del móvil

🟢 **Solo lectura.** No cambia nada en el móvil: solo ejecuta consultas (`getprop`, `dumpsys`, `pm list`, `settings get`, `df`, `du`, `top`).

**Windows (o `pwsh` en Linux/macOS):**

```powershell
cd optimizador-android
.\diagnostico_redmi.ps1                                     # un solo móvil conectado
.\diagnostico_redmi.ps1 -Serial <SERIAL>                    # elegir móvil si hay varios
.\diagnostico_redmi.ps1 -Salida C:\AndroidUSBToolkit\diagnosticos -TopN 20
.\diagnostico_redmi.ps1 -Wifi -WifiIp 198.51.100.10 -Adbtop # por WiFi + adbtop opcional
```

| Opción | Qué hace |
|---|---|
| `-Serial` | Elige el móvil (obligatorio si hay varios autorizados) |
| `-Salida` | Carpeta de salida (por defecto `C:\AndroidUSBToolkit\diagnosticos`) |
| `-TopN` | Cuántas filas mostrar en los «top» (por defecto 15) |
| `-Wifi`, `-WifiIp`, `-WifiPuerto`, `-WifiSinTcpip`, `-PerfilTransporte` | WiFi ADB. Si no das IP, toma `wifi_ip`/`wifi_puerto` de `config_sync.json` |
| `-DryRun` | Con WiFi: solo informa los comandos de conexión (el diagnóstico en sí ya es de lectura) |
| `-Adbtop`, `-AdbtopPaquete <paquete>` | Informe opcional con `adbtop` (ver abajo) |

**Qué contiene el informe** (`diagnostico_<serial>_<fecha_hora>_<pid>.json` + carpeta `…_crudo` con los textos sin procesar): datos del dispositivo (fabricante, marca, modelo, versión de Android, HyperOS/MIUI/One UI, parche de seguridad), batería, almacenamiento (`df` y las carpetas más grandes de `/sdcard`), memoria y CPU, listas de paquetes (usuario, sistema, deshabilitados, desinstalados para el usuario), animaciones, **permisos sensibles concedidos** por app y seguridad (cifrado, depuración USB, orígenes desconocidos, arranque verificado).

**Detección multi-fabricante (perfil OEM):** el diagnóstico lee propiedades del móvil y asigna un perfil. No se limita a Xiaomi:

| Perfil | Cómo se detecta | Notas |
|---|---|---|
| `xiaomi_hyperos` | Existe `ro.mi.os.version.name` (HyperOS) o `ro.miui.ui.version.name` (MIUI) | Perfil original del optimizador |
| `samsung_oneui` | Existe `ro.build.version.oneui` o el fabricante es `samsung` | Protege lanzador, Knox y asistente de configuración |
| `pixel_aosp` | Fabricante `google` | Protege lanzador Pixel, asistente y servicios |
| `generic_android` | Cualquier otro | Perfil conservador: solo copia y diagnóstico; las mejoras solo con lista explícita tuya |

Todos los perfiles: **PENDIENTE DE VERIFICACIÓN** en hardware real de cada marca. Podés ver los perfiles con `aubo perfiles`.

**`adbtop` (opcional, diagnóstico avanzado):** con `-Adbtop` (o `aubo diag --adbtop`) el kit ejecuta **solo** `adbtop devices` y, si das `-AdbtopPaquete <com.ejemplo.app>`, `adbtop snapshot -p <paquete>`, con tiempo límite de 30 s y sin la interfaz interactiva ni `adbtop agent install`. Si `adbtop` no está instalado, el informe dice `disponible: false` con una sugerencia de instalación y **no falla**. Con `-DryRun` solo informa lo que ejecutaría. Uso real de `adbtop` (y por WiFi): PENDIENTE DE VERIFICACIÓN.

**Versión ligera con `aubo`:**

```bash
aubo diag --id <SERIAL>                                   # info del móvil + capacidades (solo lectura)
aubo diag --id <SERIAL> --adbtop --adbtop-paquete com.ejemplo.app
aubo diag --id <SERIAL> --adbtop --dry-run                # solo muestra lo que ejecutaría con adbtop
```

Termina en `3` si el móvil no está conectado o no está autorizado.

> 🔒 **Privacidad:** el JSON y los archivos «crudos» incluyen tu número de serie y la lista de tus apps. **No los compartas ni los subas a un repositorio público.**

**Códigos de salida de `diagnostico_redmi.ps1`:** `0` correcto, `1` sin `adb` o sin móvil utilizable (o hay varios y no indicaste `-Serial`), `2` perfil, IP o puerto WiFi no válidos.

---

### 4.5 Respaldo de configuración del sistema

🟢 **Solo lectura sobre el móvil.** Guarda en tu ordenador la lista de apps y los ajustes para poder volver atrás **antes de cualquier optimización**. Es el respaldo que exige la regla de las 24 horas.

```powershell
cd optimizador-android
.\respaldo_redmi.ps1
.\respaldo_redmi.ps1 -Serial <SERIAL>
.\respaldo_redmi.ps1 -Serial <SERIAL> -IncluirMedios            # además simula copiar fotos/documentos
.\respaldo_redmi.ps1 -Serial <SERIAL> -IncluirMedios -MediosReal   # y los copia de verdad (solo desde el móvil)
```

| Opción | Qué hace |
|---|---|
| `-Serial` | Elige el móvil |
| `-Respaldos` | Carpeta de salida (por defecto `C:\AndroidUSBToolkit\respaldos`) |
| `-IncluirMedios` | Llama a `adb-rclone-sync.ps1` con `-SkipRclone` y **en DryRun** (solo simula) |
| `-MediosReal` | Con `-IncluirMedios`, copia de verdad desde el móvil (nunca borra en el móvil) |
| `-MediosMode` | Modo que se le pasa a `adb-rclone-sync.ps1` (por defecto `copy`) |

**Qué guarda** en `respaldo_<serial>_<AAAAMMDD_HHMMSS>_<pid>\`:

| Archivo | Contenido |
|---|---|
| `paquetes_todos_u.txt`, `paquetes_deshabilitados_d.txt`, `paquetes_habilitados_e.txt`, `paquetes_usuario_3.txt`, `paquetes_sistema_s.txt`, `paquetes_instalados.txt` | Listas de apps (las usa la reversión) |
| `estado_apps.json` | Por app: standby bucket, `RUN_ANY_IN_BACKGROUND` y permisos concedidos (para revertir) |
| `settings_global.txt`, `settings_system.txt`, `settings_secure.txt` | Ajustes del sistema |
| `appops.txt`, `animaciones.txt`, `getprops.txt` | Operaciones de apps, escalas de animación, propiedades |
| `respaldo.json` | Resumen (`solo_lectura_en_movil: true`, `adb_backup_usado: false`) |
| `SHA256SUMS` | Huellas de integridad de todos los archivos |

> ℹ️ El kit **no usa `adb backup`**: está obsoleto y desde Android 12 excluye los datos de apps modernas. Este respaldo es de **configuración**, no de tus fotos (para eso, [4.2](#42-copia-de-seguridad-local-del-móvil-al-ordenador)).

**Comprobar la integridad con `SHA256SUMS`** (formato compatible con `sha256sum -c`):

```bash
# Linux / macOS, dentro de la carpeta del respaldo
sha256sum -c SHA256SUMS
```
```powershell
# Windows PowerShell, dentro de la carpeta del respaldo (ejemplo de este manual, no incluido en el kit)
Get-Content SHA256SUMS | ForEach-Object {
  $h, $f = $_ -split '  ', 2
  if ((Get-FileHash -LiteralPath $f -Algorithm SHA256).Hash.ToLower() -eq $h) { "OK     $f" } else { "FALLA  $f" }
}
```

**Códigos de salida:** `0` correcto, `1` sin `adb` o sin móvil utilizable, `2` algún comando de lectura falló (el respaldo se guarda igual, con los errores anotados).

---

### 4.6 Optimización segura y reversible de Android

🔴 **Cambia el móvil.** Todo es **simulación por defecto**, **reversible**, **sin root** y con **triple guardia**. Aplicar es una decisión tuya: hacelo con calma y de a poco.

#### 4.6.1 La triple guardia (cómo te protege)

| # | Guardia | Cómo funciona |
|---|---|---|
| 1 | **Simulación primero (`-DryRun`)** | Sin `-Confirmar`, `aplicar_mejoras.ps1` solo **imprime los comandos exactos** y no cambia nada. Si pasás `-DryRun` y `-Confirmar` a la vez, **gana la simulación** |
| 2 | **Respaldo de menos de 24 h** | Con `-Confirmar`, si no hay un respaldo de `respaldo_redmi.ps1` de ese móvil con menos de 24 h (con su `respaldo.json`), el script **se niega** y sale con código **6**. En simulación solo te avisa. Se puede ajustar con `-HorasRespaldo` (por defecto 24) |
| 3 | **`-Confirmar` explícito** | Solo con este parámetro (y sin `-DryRun`) se ejecutan los cambios |

Además: solo se procesan las mejoras con `"enabled": true` (todas vienen en `false`) y **nunca** se tocan los paquetes de la lista `NO TOCAR`.

#### 4.6.2 Paso a paso

```powershell
cd optimizador-android
.\diagnostico_redmi.ps1 -Serial <SERIAL>          # 1) solo lectura: mirá el estado
.\respaldo_redmi.ps1    -Serial <SERIAL>          # 2) respaldo de configuración (vale 24 h)
# 3) editá mejoras_config.json: "enabled": true SOLO en lo que quieras y completá las listas de paquetes
.\aplicar_mejoras.ps1   -Serial <SERIAL>          # 4) SIMULACIÓN: revisá los comandos exactos
.\aplicar_mejoras.ps1   -Serial <SERIAL> -Confirmar   # 5) aplicar (bajo tu responsabilidad)
.\revertir_mejoras.ps1  -Serial <SERIAL>          # 6) SIMULACIÓN de la reversión (para saber cómo volver)
```

Consejos:

- Empezá con **una sola mejora** de riesgo bajo (por ejemplo `perf_animaciones_05`) y, si querés quitar apps, probá primero con **una sola app de bajo riesgo**.
- En el paso 4 buscá líneas `BLOQUEADO`: son paquetes protegidos que el kit **no tocó**.
- Si no hay ninguna mejora con `enabled: true`, el script sale en `0` diciendo «Nada que hacer».
- Cada ejecución real guarda un **manifiesto de cambios** con el comando inverso de cada cosa: `C:\AndroidUSBToolkit\cambios\<serial>\cambios_<serial>_<fecha_hora>_<pid>.json`. En simulación **no** se escribe.

**Opciones de `aplicar_mejoras.ps1`:** `-Serial`, `-Config <archivo>` (por defecto `mejoras_config.json` junto al script; si el archivo no existe sale con código 2 sin hacer nada), `-Confirmar`, `-DryRun`, `-Respaldos`, `-Cambios`, `-LogDir`, `-HorasRespaldo`.

#### 4.6.3 Qué mejoras trae (`mejoras_config.json`)

| `id` | Qué hace | Riesgo | ¿Reversible? |
|---|---|---|---|
| `perf_animaciones_05` | Animaciones de ventana, transición y animator a 0,5× (más fluidez percibida; **no aumenta la potencia real**) | bajo | Sí (restaura el valor anterior) |
| `bat_standby_restricted` | Apps **que elijas** al bucket «restricted» de App Standby (menos trabajo en segundo plano; pueden retrasarse notificaciones) | medio | Sí (bucket anterior) |
| `bat_restringir_segundo_plano` | `RUN_ANY_IN_BACKGROUND = ignore` para apps **que elijas** | medio | Sí (modo anterior) |
| `alm_trim_caches` | Pide a Android liberar cachés de apps (`pm trim-caches 999G`). No borra archivos tuyos | bajo | **No** (las cachés se regeneran solas) |
| `alm_informe_archivos` | **Informe** de archivos grandes (>100 MB, ajustable con `umbral_mb`) y posibles duplicados (mismo tamaño + mismo nombre). **Nunca borra** | bajo | No aplica (solo lectura) |
| `priv_revocar_permisos` | Revoca permisos **que elijas** a apps **que elijas** | medio | Sí, y solo se vuelve a conceder lo que **estaba concedido antes** |
| `priv_debloat_anuncios_telemetria` | Quita para el usuario 0 apps de anuncios/telemetría **que elijas** | medio | Sí (`cmd package install-existing --user 0`) |
| `debloat_preinstaladas` | Quita para el usuario 0 apps preinstaladas **que elijas** | medio | Sí |
| `seg_informe` | **Informe** de seguridad: parche, cifrado, depuración USB, orígenes desconocidos | bajo | No aplica (solo lectura) |

Las listas `paquetes` e `items` **vienen vacías**: las completás vos. El kit **no elige apps por su cuenta**; los `candidatos_sugeridos` son solo ejemplos para copiar si querés. Que un paquete exista en **tu** móvil: PENDIENTE DE VERIFICACIÓN (el diagnóstico lista todos).

**Método de «quitar apps» (debloat):** por defecto `metodo_debloat: "desinstalar_usuario"` ejecuta `pm uninstall -k --user 0 <paquete>`: quita la app **solo para el usuario 0**; el APK queda en la partición del sistema y se restaura con `cmd package install-existing --user 0 <paquete>`. La alternativa `"deshabilitar"` prueba `pm disable-user` y, si HyperOS lo bloquea, se detiene e informa. Una fuente indica que HyperOS 4 podría bloquear también la desinstalación por usuario: PENDIENTE DE VERIFICACIÓN.

> 💡 **Preferible antes de quitar apps:** muchos anuncios y telemetría de Xiaomi se pueden desactivar desde Ajustes (por ejemplo «Autorización y revocación» y «Servicios de anuncios»). Mirá `optimizador-android/PLAN_MEJORA.md` (apartados «MANUAL»).

#### 4.6.4 La protección `NO TOCAR` (por fabricante)

Es una lista **dura, en el código**, que **no se puede editar desde la configuración**. Se aplica al quitar apps, cambiar buckets de standby, cambiar appops y revocar permisos, **tanto al aplicar como al revertir**. Está formada por:

1. **Lista base** (en `redmi_comun.ps1`): núcleo de Android (`android`, `com.android.systemui`, `com.android.settings`, `com.android.phone`, proveedores `com.android.providers.*`…), Google (`com.google.android.gms`, `com.android.vending`, WebView…) y núcleo de cada fabricante.
2. **Listas por fabricante** (`aubo_core/profiles/oem_profiles.json`), que se **suman**:

| Perfil | Ejemplos protegidos |
|---|---|
| **Xiaomi / HyperOS** (`xiaomi_hyperos`) | `com.miui.securitycenter`, `com.miui.home`, `com.xiaomi.xmsf`, `com.miui.powerkeeper`, `com.xiaomi.finddevice`, `com.android.updater`… |
| **Samsung One UI** (`samsung_oneui`) | `com.sec.android.app.launcher`, Knox (`com.samsung.android.knox.attestation`, `com.samsung.android.kgclient`), asistente de configuración… |
| **Pixel / AOSP** (`pixel_aosp`) | `com.google.android.apps.nexuslauncher`, `com.google.android.setupwizard`, `com.google.android.ext.services`… |
| **Genérico** (`generic_android`) | Solo el núcleo común (AOSP/Google); **revisá el plan con más cuidado** |

3. **Reglas por nombre:** prefijos (`com.android.providers.`, `com.android.systemui`, …) y **superposiciones/overlays** (segmentos `overlay` o `rro`). Desde la v3.0 la regla de `rro` ya no bloquea por error paquetes como `com.carrot.app`.

En la versión PowerShell se suman las listas de **todos** los fabricantes (más conservador). Con el núcleo Python podés consultar un paquete por perfil:

```bash
aubo protegido --paquete com.android.settings --perfil samsung_oneui
aubo protegido --paquete com.carrot.app
```

Devuelve `"protegido": true` o `false`. **Regla de oro:** ante la duda, **no lo quites**.

**Códigos de salida de `aplicar_mejoras.ps1`:** `0` correcto (o nada que hacer), `1` sin `adb`/móvil o varios móviles sin `-Serial`, `2` error de configuración o algún comando falló, **`6`** `-Confirmar` rechazado por falta de respaldo de menos de 24 h.

---

### 4.7 Deshacer cambios y restaurar el móvil

🔴 Misma filosofía: **simulación por defecto**; solo revierte con `-Confirmar`.

**Opción 1 · Revertir lo que aplicó el kit (la normal):**

```powershell
cd optimizador-android
.\revertir_mejoras.ps1 -Serial <SERIAL>                 # SIMULACIÓN: muestra los comandos inversos
.\revertir_mejoras.ps1 -Serial <SERIAL> -Confirmar      # revierte de verdad
.\revertir_mejoras.ps1 -Manifiesto C:\AndroidUSBToolkit\cambios\<serial>\cambios_<serial>_<fecha_hora>_<pid>.json -Confirmar
```

- Sin `-Manifiesto`, usa el **manifiesto aplicado más reciente que aún no se revirtió** (del móvil que indiques con `-Serial`, si lo pasaste).
- Revierte **en orden inverso** al que se aplicó.
- Solo vuelve a conceder un permiso si el manifiesto anota que **estaba concedido antes** (nunca concede de más).
- `pm trim-caches` **no se puede revertir** (las cachés se regeneran solas).
- Si el manifiesto es de otro móvil, **se rechaza** (código 2). Si es de una simulación, avisa «no hay nada que revertir».
- Al terminar guarda `reversion_<serial>_<fecha_hora>_<pid>.json` y marca el manifiesto como `revertido`.

**Opción 2 · Volver al estado de un respaldo (`-DesdeRespaldo`):**

```powershell
.\revertir_mejoras.ps1 -DesdeRespaldo C:\AndroidUSBToolkit\respaldos\respaldo_<serial>_<fecha_hora>_<pid>          # SIMULACIÓN
.\revertir_mejoras.ps1 -DesdeRespaldo C:\AndroidUSBToolkit\respaldos\respaldo_<serial>_<fecha_hora>_<pid> -Confirmar
```

Restaura los ajustes (`settings` global/system/secure) que difieran del respaldo, rehabilita paquetes deshabilitados, **reinstala para el usuario 0 solo las apps que estaban instaladas cuando hiciste el respaldo** (`paquetes_instalados.txt`; las que ya estaban quitadas siguen quitadas) y restaura standby buckets, `RUN_ANY_IN_BACKGROUND` y permisos desde `estado_apps.json`. Si un paquete `NO TOCAR` aparece quitado, **se informa y no se toca**. Los respaldos de la v1.0 (sin esos archivos) usan el comportamiento anterior y lo avisan. El respaldo debe ser del **mismo móvil**.

**Opciones de `revertir_mejoras.ps1`:** `-Serial`, `-Manifiesto`, `-DesdeRespaldo`, `-Confirmar`, `-DryRun`, `-Cambios`, `-LogDir`. **Códigos de salida:** `0` correcto, `1` sin `adb`/móvil, `2` fuente inválida, de otro móvil, o algún comando falló.

> ⚠️ Esto revierte **configuración y apps**. **No** restaura fotos ni archivos: para eso están tus copias de la sección [4.2](#42-copia-de-seguridad-local-del-móvil-al-ordenador).

---

### 4.8 Monitoreo de conexión y desconexión USB

🟢 **Solo lectura.** `aubo monitor` (clase `USBMonitor` en `aubo_core/usb_monitor.py`) te avisa cuando un móvil se **conecta**, se **desconecta** o **cambia de estado** (por ejemplo de `unauthorized` a `device`). Funciona en Windows, Linux y macOS usando solo la biblioteca estándar de Python.

```bash
aubo monitor --once                       # una sola lectura y termina
aubo monitor --ciclos 5 --intervalo 3     # 5 lecturas, una cada 3 s
aubo monitor                              # sin límite: corre hasta que pulses Ctrl+C
aubo monitor --once --fuentes adb         # solo móviles Android por adb (USB o WiFi)
```

| Opción | Qué hace |
|---|---|
| `--once` | Hace una sola lectura |
| `--ciclos N` (o `--cycles N`) | Hace N lecturas. Sin `--once` ni `--ciclos`, **corre sin fin** hasta `Ctrl+C` |
| `--intervalo S` (o `--interval S`) | Segundos entre lecturas (por defecto `2.0`) |
| `--fuentes adb,ios,usb` | Qué mirar: `adb` (Android), `ios` (`idevice_id -l`), `usb` (bus USB). Por defecto las tres |
| `--sin-pyudev` | En Linux, no usar `pyudev` aunque esté instalado |

**Cómo funciona:** compara «fotos» sucesivas de los dispositivos presentes. La **primera** foto se compara con una lista vacía, así que todo lo que ya está conectado aparece como `connect`. Cada evento es una línea JSON, por ejemplo (abreviada):

```json
{"tipo":"aubo-monitor-evento","fuente":"adb","id":"<SERIAL>","estado":"device","modelo":"<MODELO>","evento":"connect","ts":"<FECHA_HORA>"}
```

Al final emite un resumen `aubo-monitor-resumen` (`backend`, `fuentes`, `ciclos`, `eventos`, `solo_lectura: true`). El código de salida es `0`.

- **Linux:** si instalás `pyudev` (opcional), el monitor se despierta con los eventos del kernel (`backend: pyudev+sondeo`); si no, sondea cada `--intervalo` segundos (`backend: sondeo`).
- **Privacidad:** la fuente `usb` identifica por bus y `vendor:producto`, **no** por número de serie; en Windows usa VID/PID más un hash corto.
- **Evidencia:** probado con instantáneas simuladas (E2). Con hardware real: PENDIENTE DE VERIFICACIÓN.

**Uso desde Python** (para programadores; ejecutalo desde la carpeta del kit):

```python
from aubo_core.runner import Runner
from aubo_core.usb_monitor import USBMonitor

monitor = USBMonitor(Runner(), ["adb"], 2.0)    # (runner, fuentes, intervalo en segundos)
monitor.run(1, print)                           # 1 ciclo; cada evento se imprime
```

---

### 4.9 Automatización con tareas programadas

> ⚠️ Programar una tarea es un **cambio en tu equipo**. Hacelo solo cuando ya probaste la copia a mano con `-DryRun` y con ejecución real. El generador de `aubo` **no instala nada**; `instalar.ps1 -RegisterTask` **sí registra** la tarea (en Windows).

#### 4.9.1 Windows (Programador de tareas)

**La tarea que propone el kit:** todos los días a las **09:00** ejecuta

```
powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\AndroidUSBToolkit\adb-rclone-sync.ps1 -Mode incremental -Profile auto
```

Requisito: tener preparado `C:\AndroidUSBToolkit` (con `instalar.ps1`, ver [2.8](#28-obtener-el-kit-y-opcional-instalarlo-con-instalarps1)). **Probá antes a mano** con `-DryRun`:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File C:\AndroidUSBToolkit\adb-rclone-sync.ps1 -Mode incremental -Profile auto -DryRun
```

Tres formas de crearla (elegí una):

- **A · Con el instalador:** `instalar.ps1 -RegisterTask` (pide tu contraseña de Windows; con `-DryRun` solo muestra el comando).
- **B · Interfaz gráfica:** `Win + R` → `taskschd.msc` → **Crear tarea…** → nombre `AndroidUSBToolkit-adb-rclone-sync` → marcá «Ejecutar tanto si el usuario inició sesión como si no» → desencadenador **Diariamente 09:00** → acción **Iniciar un programa** (`powershell.exe`, argumentos `-NoProfile -ExecutionPolicy Bypass -File "C:\AndroidUSBToolkit\adb-rclone-sync.ps1" -Mode incremental -Profile auto`, iniciar en `C:\AndroidUSBToolkit`) → en portátil, desmarcá «solo si está conectado a la corriente» → marcá «Ejecutar la tarea lo antes posible si se omitió un inicio programado».
- **C · `schtasks`:**
  ```bat
  schtasks /Create /TN "AndroidUSBToolkit\adb-rclone-sync" /SC DAILY /ST 09:00 /RU "%USERDOMAIN%\%USERNAME%" /RP * /TR "powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\AndroidUSBToolkit\adb-rclone-sync.ps1 -Mode incremental -Profile auto" /F
  ```
  (`/RP *` pide la contraseña de forma interactiva.) El kit incluye también una variante con `Register-ScheduledTask` en `TAREA_PROGRAMADA.md`.

**Monitor diario: qué revisar**

```bat
schtasks /Query /TN "AndroidUSBToolkit\adb-rclone-sync" /V /FO LIST   :: último resultado
schtasks /Run   /TN "AndroidUSBToolkit\adb-rclone-sync"               :: ejecutar ahora
schtasks /Delete /TN "AndroidUSBToolkit\adb-rclone-sync" /F           :: borrar la tarea
```

- Registro del día: `C:\AndroidUSBToolkit\logs\adb-rclone-sync_<fecha_hora>_<pid>.log` (buscá `[ERROR]`, `resultado [` y `Perfil auto ->`).
- Manifiesto: `C:\AndroidUSBToolkit\Dispositivos\_manifiestos\manifest_adb_rclone_<fecha_hora>_<pid>.json`.
- **«Último resultado 0x3»** significa **código 3**: no había ningún móvil autorizado conectado a la hora de la tarea (o `rclone`/el remoto no existen). **No es un fallo del Programador**: es el aviso a propósito. `0x0` = copia correcta.
- Por WiFi: la tarea puede usar `-Wifi -WifiIp <IP_DEL_MOVIL>` (o `"perfil_transporte": "wireless"` en la configuración); el móvil debe estar ya en modo TCP o conectado por USB para `adb tcpip`. Si no conecta, termina con código 3.
- **Advertencias:** sin sesión iniciada la tarea corre en segundo plano (sesión 0): que ADB vea el móvil y que `rclone` encuentre su configuración en ese modo es **PENDIENTE DE VERIFICACIÓN**. Los comandos de la tarea **no están probados en Windows real**. El móvil debe estar conectado y autorizado a la hora de la tarea.

#### 4.9.2 Linux, macOS y Windows con `aubo programar` (solo genera, no instala)

```bash
aubo programar --so linux            # systemd --user (y alternativa cron)
aubo programar --so macos            # launchd (archivo .plist)
aubo programar --so windows --hora 21:30
```

`--so` por defecto es tu sistema y `--hora` por defecto es `09:00`. El comando **muestra en pantalla** la definición y una nota «Solo se genera; no se instala nada»:

| Sistema | Qué genera | Cómo se instalaría **a mano** (vos, cuando quieras) |
|---|---|---|
| **Linux** | Dos archivos: `~/.config/systemd/user/aubo-backup.service` y `aubo-backup.timer`; y una línea de **cron** alternativa | `systemctl --user daemon-reload && systemctl --user enable --now aubo-backup.timer` |
| **macOS** | `~/Library/LaunchAgents/es.llp.aubo-backup.plist` | `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/es.llp.aubo-backup.plist` |
| **Windows** | Un comando `schtasks /Create /TN "AUBO\aubo-backup" /SC DAILY /ST <hora> /TR "…" /F` | Ejecutar ese comando |

> ⚠️ **Antes de instalar lo generado, editalo:** el comando que incluye es `python3 -m aubo_core.cli plan-backup --id <SERIAL> --origen /sdcard/DCIM --destino <DESTINO> --confirmar`. Reemplazá `<SERIAL>` y `<DESTINO>`, y asegurate de que Python encuentre la carpeta del kit (carpeta de trabajo o `PYTHONPATH`), porque el kit no lo resuelve por vos. Lleva `--confirmar`, es decir, **copia de verdad**.

---

### 4.10 Configuración: `config_sync.json` y `mejoras_config.json`

Son archivos de texto en formato **JSON**. Editalos con un editor de texto (Bloc de notas, VS Code…). Reglas: respetá las **comillas** `" "`, las **comas** entre elementos y las **llaves** `{ }`/`[ ]`. Si el JSON queda mal escrito, los scripts se detienen (en `backup_sync`, código 1; en `aplicar_mejoras`, código 2). **Hacé una copia antes de editar.** En este kit no se usa `null`: para «sin dato» se escribe `""` o `[]`.

#### 4.10.1 `config_sync.json` (en la raíz del kit)

| Campo | Valor por defecto | Qué significa | Valor recomendado |
|---|---|---|---|
| `tipo`, `v`, `autoria`, `licencia` | `usb-sync-config`, `1.0`, … | Datos informativos | No tocar |
| `destino_local` | `AndroidUSB_Dispositivos` | Dónde se guarda la copia. **Relativa**: en Windows junto al script, en Linux/macOS dentro de la carpeta de datos. **Absoluta**: se usa tal cual | Una ruta absoluta en un disco con espacio, por ejemplo `D:\CopiasMovil` |
| `modo_incremental` | `tamano` | `tamano` o `tamano_mtime` (ver [4.2](#42-copia-de-seguridad-local-del-móvil-al-ordenador)) | `tamano_mtime` si editás archivos en el móvil |
| `perfil_transporte` | `usb` | `usb` o `wireless` (WiFi ADB) | `usb`; `wireless` solo si ya probaste WiFi |
| `wifi_ip` | `""` | IP del móvil para `wireless` | Vacío salvo que uses WiFi (no compartas el archivo con la IP) |
| `wifi_puerto` | `5555` | Puerto de WiFi ADB | `5555` |
| `origenes` | DCIM, Documents, Download | Lista de `{ "categoria": "<nombre de carpeta local>", "ruta": "<ruta en el móvil>" }` | Agregá o quitá carpetas según lo que quieras copiar (las rutas empiezan por `/sdcard/…`) |
| `rclone.habilitado` | `false` | Sube la copia con `rclone copy` al terminar | `true` solo tras configurar `rclone` |
| `rclone.remoto` | `NOMBRE_REMOTO` | Nombre del remoto de `rclone` | El tuyo (por ejemplo `gdrive`) |
| `rclone.carpeta_remota` | `AndroidUSB-Backups` | Carpeta de destino en la nube | Dejala o cambiala |
| `rclone.estado` | texto informativo | Nota para vos | No hace falta tocar |

Ejemplo de `origenes` con una carpeta extra:

```json
"origenes": [
  { "categoria": "DCIM",      "ruta": "/sdcard/DCIM" },
  { "categoria": "Documents", "ruta": "/sdcard/Documents" },
  { "categoria": "Download",  "ruta": "/sdcard/Download" },
  { "categoria": "Pictures",  "ruta": "/sdcard/Pictures" }
]
```

> ℹ️ `adb-rclone-sync.ps1` **no lee** `origenes`: usa siempre sus tres carpetas fijas. `aubo` solo lee de este archivo `perfil_transporte`, `wifi_ip` y `wifi_puerto`.

#### 4.10.2 `mejoras_config.json` (en `optimizador-android\`)

| Campo | Valor por defecto | Qué significa |
|---|---|---|
| `tipo`, `v`, `autoria`, `licencia`, `nota`, `nota_metodo_debloat` | informativos | No tocar |
| `metodo_debloat` | `desinstalar_usuario` | `desinstalar_usuario` (`pm uninstall -k --user 0`, reversible) o `deshabilitar` (`pm disable-user`) |
| `mejoras[]` | 9 mejoras, **todas** `enabled: false` | La lista de mejoras |

Cada mejora tiene estos campos:

| Campo | Qué es |
|---|---|
| `id`, `area`, `descripcion` | Identificador, área y descripción (informativos) |
| `tipo` | Qué clase de cambio es: `ajustes`, `standby_bucket`, `appops`, `trim_caches`, `informe_archivos`, `revocar_permiso`, `debloat`, `informe_seguridad` |
| `enabled` | **`false` = no se aplica; `true` = se procesa.** Es el interruptor principal |
| `riesgo`, `evidencia` | Informativos (bajo/medio; nivel E de la fuente del comando) |
| `paquetes` | Lista de paquetes (para `standby_bucket`, `appops`, `debloat`). **Vacía por defecto** |
| `bucket` | Para `standby_bucket`: `active`, `working_set`, `frequent`, `rare` o `restricted` |
| `op`, `modo` | Para `appops`: operación y modo (`allow`, `ignore`, `deny` o `default`) |
| `items` | Para `revocar_permiso`: lista de `{ "paquete": "…", "permiso": "android.permission.…" }` (**vacía por defecto**) |
| `ajustes` | Para `ajustes`: lista de `{ "namespace", "clave", "valor" }` |
| `umbral_mb` | Para `informe_archivos`: tamaño mínimo en MB (por defecto 100) |
| `candidatos_sugeridos`, `ejemplo_items` | **Solo ejemplos** para copiar a mano; **no se aplican** |

**Valores recomendados:** dejá todo en `false` salvo lo que entiendas; empezá por los dos informes (`alm_informe_archivos`, `seg_informe`), que no cambian nada, y después, si querés, `perf_animaciones_05` (riesgo bajo). Los nombres de paquetes solo admiten letras, números y `. _ : + / -`; cualquier otra cosa se **bloquea**.

---

## 5. Tabla de códigos de salida

Un **código de salida** es el número con el que termina un programa para decir cómo le fue. `0` siempre significa «bien». Cualquier otro número indica qué pasó. Podés verlo así:

- PowerShell: `$LASTEXITCODE` justo después de ejecutar el script.
- Linux / macOS: `echo $?`.
- Programador de tareas de Windows: columna «Último resultado» (en hexadecimal: `0x3` = código **3**).

### 5.1 Qué significa cada número en la práctica

| Código | En la práctica | Qué hacer |
|---|---|---|
| **0** | Todo fue bien (o la simulación terminó correctamente, o «no había nada que hacer») | Nada |
| **1** | **No se pudo ni empezar**: falta `adb`, la configuración no existe o está mal escrita, IP/puerto WiFi inválidos (en los scripts de respaldo), o no hay móvil / hay varios sin `-Serial` (optimizador) | Revisá instalación, `config_sync.json` y el mensaje en pantalla |
| **2** | **Hubo errores durante el trabajo**: falló `adb` al listar o copiar, falló algún comando, argumentos u origen no válidos (`aubo`), opción desconocida (`.sh`) | Mirá los mensajes de error y el manifiesto/registro |
| **3** | **No hay ningún móvil autorizado** conectado (o, en `adb-rclone-sync.ps1`, falta `rclone`/el remoto; en `aubo`, no se pudo conectar por WiFi) | Conectá el móvil, aceptá el aviso RSA, revisá el cable |
| **4** | En los scripts de copia: **error de `rclone`** al subir a la nube. En `aubo`: operación no soportada (por ejemplo debloat en iOS) | Revisá `rclone` / el remoto |
| **5** | `adb-rclone-sync.ps1 -Mode sync` **sin `-Force`**: el espejo se rechazó y **no se hizo nada** | Probá con `-DryRun`; si estás seguro, agregá `-Force` |
| **6** | `aplicar_mejoras.ps1 -Confirmar` **rechazado**: no hay respaldo de menos de 24 h | Ejecutá `respaldo_redmi.ps1` y reintentá |

### 5.2 Por programa

| Programa | 0 | 1 | 2 | 3 | 4 | 5 | 6 |
|---|---|---|---|---|---|---|---|
| `verificar_entorno.ps1` | siempre | — | — | — | — | — | — |
| `verificar_entorno.sh` | ok | no puede crear la carpeta de salida | opción desconocida | — | — | — | — |
| `backup_sync.ps1` / `.sh` | ok | sin `adb`, config inexistente o inválida, modo/perfil no válido, IP/puerto WiFi inválidos o perfil `wireless` sin IP | error ADB al listar o copiar (`.sh`: también opción desconocida) | ningún móvil autorizado | error de `rclone` | — | — |
| `adb-rclone-sync.ps1` | ok | sin `adb`, o parámetros WiFi no válidos | errores de copia ADB | ningún móvil autorizado, o `rclone`/remoto ausente | error de `rclone` | `-Mode sync` sin `-Force` | — |
| `instalar.ps1` | ok | — | falló la preparación (`-Setup`) | no se pudo registrar la tarea | — | — | — |
| `aubo` (`aubo_core`) | ok | `wifi-connect` sin `adb` (y `aubo.sh`/`aubo.ps1` sin Python) | origen/argumentos inválidos; IP o puerto WiFi no válidos; error de copia | sin dispositivos, o `wifi-connect --confirmar`/perfil `wireless` sin conexión; `diag` con móvil no conectado | operación no soportada (iOS debloat) | — | — |
| `diagnostico_redmi.ps1` | ok | sin `adb` / sin móvil utilizable / varios sin `-Serial` | perfil, IP o puerto WiFi no válidos | — | — | — | — |
| `respaldo_redmi.ps1` | ok | sin `adb` / sin móvil utilizable | algún comando de lectura falló | — | — | — | — |
| `aplicar_mejoras.ps1` | ok (o nada habilitado) | sin `adb` / sin móvil / varios sin `-Serial` | error de config o algún comando falló | — | — | — | **sin respaldo < 24 h** |
| `revertir_mejoras.ps1` | ok (o nada que revertir) | sin `adb` / sin móvil | fuente inválida, de otro móvil, o un comando falló | — | — | — | — |

### 5.3 ¿Por qué veo `0x3` en el Programador de tareas de Windows?

Desde la v3.0, si cuando se ejecuta la tarea **no hay ningún móvil autorizado conectado**, `adb-rclone-sync.ps1` termina con el **código 3** (antes terminaba con 0). El Programador de tareas muestra los códigos en hexadecimal, por eso aparece **«Último resultado 0x3»**. Así se distingue una copia correcta (`0x0`) de un día en que el móvil no estaba conectado. **No es un error de Windows**: conectá el móvil (autorizado) a la hora programada. La misma lógica vale para `backup_sync` (código 3).

> 🔄 **Cambio de comportamiento a tener en cuenta (v3.0):** antes, «sin móvil» devolvía 0; ahora devuelve 3. Si tenías alguna automatización que dependía del 0, ajustala.

---

## 6. Solución de problemas frecuentes (FAQ)

**1. `adb` no se reconoce como comando / «adb no encontrado» (código 1)**
- Los scripts buscan `adb` en el `Path` y en carpetas habituales (por ejemplo `C:\platform-tools`, `%LOCALAPPDATA%\Android\Sdk\platform-tools`, `%USERPROFILE%\platform-tools`; en Linux/macOS `~/platform-tools`, `~/Android/Sdk/platform-tools`…).
- Solución: descomprimí Platform-Tools en `C:\platform-tools` (Windows) o `~/platform-tools` ([2.2](#22-instalar-adb-android-sdk-platform-tools)). Para escribir `adb` a mano en la terminal, agregá esa carpeta al `Path` o usá la ruta completa (`C:\platform-tools\adb.exe devices`).

**2. El móvil sale como `unauthorized`**
- Desbloqueá el móvil y mirá si aparece «¿Permitir depuración USB?». Tocá **Permitir**.
- Si no aparece: desconectá y reconectá el cable; apagá y volvé a activar la Depuración USB; probá `adb kill-server` y luego `adb devices`.
- Los scripts te lo dicen: «aceptá el aviso RSA en el móvil».

**3. `adb devices` muestra la lista vacía / el ordenador no ve el móvil**
- **Cable solo de carga:** probá con otro cable, preferiblemente el original.
- En el móvil elegí **«Transferencia de archivos»** en la notificación de USB.
- Confirmá que la **Depuración USB** está activa.
- En Windows, puede faltar el driver ([A.6](#a6-driver-usb-en-windows-solo-si-el-móvil-no-aparece)).
- Probá otro puerto USB (mejor directo en el equipo, sin hub).

**4. `no permissions` (Linux)**
- Instalá `android-sdk-platform-tools-common` o agregá tu usuario al grupo `plugdev`; después reconectá el móvil.

**5. Termina con código 3 y dice «Ningún dispositivo autorizado»**
- Es el aviso normal de «no hay móvil»: seguí las soluciones 2 y 3. En el Programador de tareas se ve como `0x3` ([5.3](#53-por-qué-veo-0x3-en-el-programador-de-tareas-de-windows)).

**6. «la ejecución de scripts está deshabilitada en este sistema» (Windows)**
- Ejecutá con `powershell -NoProfile -ExecutionPolicy Bypass -File .\script.ps1` (permite solo esa ejecución).

**7. `rclone` sin remoto: «El remoto 'gdrive' NO existe en rclone» (código 3)**
- Ejecutá `rclone config` y creá el remoto `gdrive` ([4.3.1](#431-configurar-rclone-y-el-remoto-gdrive)); comprobá con `rclone listremotes`.
- La copia local **sí se hizo**; solo falló la subida. Para copiar sin nube: `-SkipRclone`.
- Si usás otro nombre de remoto: `-RemoteName` y `-RemoteDestBase`.
- En `backup_sync`, recordá cambiar `rclone.remoto` (viene como `NOMBRE_REMOTO`) y poner `habilitado: true`.

**8. `-Mode sync` termina con código 5 y «No se hizo nada»**
- Es la protección: `sync` borra en Drive. Probá antes con `-DryRun`; si estás seguro, agregá `-Force`. Si no querés borrados, usá `copy` o `incremental`.

**9. Error de respaldo > 24 h (código 6): «se exige un respaldo de menos de 24 h»**
- Ejecutá `respaldo_redmi.ps1 -Serial <SERIAL>` y volvé a lanzar `aplicar_mejoras.ps1 -Confirmar`. El respaldo debe ser **de ese mismo móvil** y tener su `respaldo.json`. Si necesitás más margen: `-HorasRespaldo <horas>`.

**10. Veo «BLOQUEADO: <paquete> (lista NO TOCAR)»**
- Es correcto y a propósito: ese paquete es crítico y **no se modifica**. Quitalo de tu lista en `mejoras_config.json`.

**11. «No hay mejoras habilitadas (enabled=true). Nada que hacer.»**
- Abrí `optimizador-android\mejoras_config.json` y poné `"enabled": true` en lo que quieras.

**12. Un debloat falla con `SecurityException` / `Cannot disable system packages`**
- HyperOS bloquea `pm disable-user` en apps del sistema. Usá el método por defecto `desinstalar_usuario` (`pm uninstall -k --user 0`). Si también falla, esa app no se puede quitar así en tu móvil: dejala.

**13. «Hay varios móviles autorizados: … Indicá uno con -Serial»**
- Agregá `-Serial <SERIAL>` (`.ps1`) o `-s <SERIAL>` (`.sh`). Los números de serie los ves con `adb devices`.

**14. WiFi: no conecta (código 3, «failed to connect» o similar)**
- Verificá que PC y móvil estén en la **misma red** (y que el router no aísle los dispositivos).
- Hacé el paso de `adb tcpip` con el móvil **por USB** (sin `-WifiSinTcpip`).
- Si ya lo habías puesto en modo TCP y el móvil se reinició, el modo TCP se perdió: repetí `tcpip` por USB.
- Probá con `-WifiSinTcpip` solo si el móvil **ya** está en modo TCP o emparejado con `adb pair`.
- Comprobá la IP (cambia si el router se la reasigna).

**15. «IP/host WiFi no válido» o «Puerto WiFi no válido»**
- La IP debe ser tipo `198.51.100.10` (cuatro números de 0 a 255) o un nombre de host válido, y el puerto un número de 1 a 65535. No uses espacios ni símbolos.

**16. Quiero volver a conectar por cable después del WiFi**
- `adb -s <IP_DEL_MOVIL>:5555 usb` o reiniciá el móvil ([B.8](#b8-volver-a-modo-usb)).

**17. Mi iPhone sale como `no_autorizado`**
- Desbloqueá el iPhone, tocá **Confiar** y reintentá `aubo dispositivos`. En Windows, comprobá que Apple Mobile Device Support esté instalado.

**18. `aubo bt-detect` devuelve `dispositivos: []`**
- Normal si no hay herramienta o adaptador Bluetooth (Linux: `bluetoothctl`), o nada emparejado. Recordá que Bluetooth **no** sirve para copiar archivos con este kit.

**19. Python no encontrado / «Se necesita Python 3.10+»**
- Instalá Python 3.10 o superior ([2.3](#23-instalar-python-310-solo-si-vas-a-usar-aubo-o-los-sh)). En Windows marcá «Add python.exe to PATH».

**20. Veo archivos con `~` y letras raras en el nombre (`foto~a1b2c3.jpg`)**
- Es la protección contra colisiones: había dos archivos que acababan con el mismo nombre local ([4.2.1](#421-backup_sync-según-config_syncjson)). Ninguno se pisó.

**21. Edité una foto en el móvil pero la copia no se actualizó**
- En modo `tamano` (por defecto) si el tamaño no cambia, se omite. Usá `tamano_mtime` ([4.2.1](#421-backup_sync-según-config_syncjson)).

**22. La copia se cortó a mitad (se desconectó el cable)**
- Volvé a ejecutarla: es incremental y continúa con lo que falta; el archivo incompleto se descartó.

**23. Tras cambiar `config_sync.json` dice «config_sync.json inválido»**
- Falta una coma, una comilla o una llave. Compará con `config_sync.example.json`, o copialo de nuevo.

**24. El Programador de tareas no copia cuando nadie inició sesión**
- La tarea corre en segundo plano (sesión 0): que ADB vea el móvil y `rclone` encuentre su configuración así es **PENDIENTE DE VERIFICACIÓN**. Probá marcando la ejecución solo con sesión iniciada.

**25. `adbtop` no aparece en el diagnóstico**
- Es opcional. Si no está instalado, el informe dice `disponible: false` y te sugiere cómo instalarlo; no es un error.

---

## 7. Buenas prácticas de seguridad y privacidad

1. **Simulá primero, siempre.** Usá `-DryRun` (copias), la simulación por defecto (optimizar/revertir) o `aubo` sin `--confirmar`. **Verificá el resultado antes de confirmar.**
2. **Mantené respaldos.** Antes de optimizar, hacé `respaldo_redmi.ps1`. Guardá además una **copia de tus archivos** en **otro lugar** (un segundo disco o la nube): una sola copia no es un respaldo. Revisá de vez en cuando que se pueda abrir.
3. **Desactivá la Depuración USB al terminar** (Ajustes → Ajustes adicionales → Opciones de desarrollador → Depuración USB). Si usaste WiFi ADB, volvé a USB (`adb -s <IP_DEL_MOVIL>:5555 usb`) o reiniciá el móvil, y desactivá también la depuración inalámbrica.
4. **No compartas tus copias, diagnósticos ni manifiestos**: contienen números de serie, listas de apps, permisos y a veces tus propios archivos. El `.gitignore` del kit ya los excluye si subís el repositorio; no lo desactives.
5. **No subas tus configuraciones con datos personales** (`config_sync.json` con tu IP, `mejoras_config.json` con tus apps) a repositorios públicos ni las mandes por chat.
6. **«Permitir siempre desde este equipo»** solo en **tu** ordenador. Si usás un equipo ajeno, no marques esa opción y revocá las autorizaciones (Opciones de desarrollador → «Revocar autorizaciones de depuración USB»).
7. **WiFi ADB solo en redes de confianza.** No está cifrado. Nunca en WiFi públicos.
8. **Cable de datos y puertos confiables.** Evitá cargar en puertos públicos con la depuración activa.
9. **Protegé tus copias en la nube:** usá tu propio `client_id` de `rclone` y una cuenta con verificación en dos pasos. Antes de `sync`, hacé siempre `-DryRun`.
10. **Cuidado con las apps que quitás.** Empezá con una sola, de bajo riesgo; no quites nada que no reconozcas; respetá el `NO TOCAR`. Preferí los ajustes manuales del sistema cuando existan.
11. **Respaldos cifrados de iPhone:** si los cifrás, **guardá bien la contraseña** (el kit no la guarda y sin ella no se puede restaurar).
12. **Programá con cuidado.** Una tarea automática ejecuta cosas sin preguntarte: probala a mano antes y revisá sus registros de vez en cuando.
13. **Actualizá** `adb` (Platform-Tools) y el kit; leé el `README.md` por si cambió algo.
14. **Este software es de código abierto y se ofrece tal cual.** Usalo bajo tu responsabilidad.

---

## 8. Autoría, licencias y estado de verificación

### 8.1 Autoría

- **Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA.**
- ORCID: [0000-0001-8601-1963](https://orcid.org/0000-0001-8601-1963).
- Proyecto de GrokIA: desarrollado por Lázaro López Paz con asistencia de GrokIA. Es software libre y queda abierto para seguir mejorándolo junto con la comunidad.

### 8.2 Licencias

| Parte | Licencia |
|---|---|
| Código del kit (`.ps1`, `.sh`, `.py`, `.json`) | **MIT** — © 2026 Lázaro López Paz (archivo `LICENSE`) |
| Documentación (`.md`), **incluido este manual** | **CC BY 4.0** — https://creativecommons.org/licenses/by/4.0/deed.es (archivo `LICENSE-DOCS.md`) |

Podés compartir y adaptar este manual para cualquier fin, incluso comercial, siempre que des el crédito a **Lázaro López Paz (con asistencia de IA)**, enlaces la licencia e indiques si hiciste cambios. `adbtop` es un proyecto de terceros (MIT) que **no** se incluye en el kit.

### 8.3 Qué se verificó y cómo

| Qué | Cómo | Nivel |
|---|---|---|
| Cada comando, parámetro, ruta por defecto, código de salida y clave de configuración de este manual | Se cotejó con el **código fuente y la documentación v3.1.0** (`README.md`, `GUIA_VINCULACION.md`, `GDRIVE_RCLONE.md`, `TAREA_PROGRAMADA.md`, `PLAN_MEJORA.md`, `config_sync.example.json`, `mejoras_config.example.json`, los scripts `.ps1`/`.sh` y `aubo_core/`) | Lectura de código |
| Subcomandos de `aubo` de solo lectura/simulación (`perfiles`, `protegido`, `programar`, `dispositivos`, `wifi-connect` sin `adb`, `bt-detect`) | Ejecutados en un Linux **sin móviles ni `adb`** | E2 (sin hardware) |
| Batería de pruebas del kit | **220/220** casos PASS, 0 FAIL, 0 omitidos (mocks de `adb`/`rclone`/iOS/Bluetooth/adbtop, Linux, PowerShell 7) | **E2 / E3_software** (simulación) |
| Pruebas unitarias de `aubo_core` | **56/56** OK | **E2 / E3_software** (simulación) |
| Análisis estático | Sintaxis de todos los `.ps1` (analizador de PowerShell), `bash -n` de los `.sh`, JSON válidos y `.py` compilables; **0 `null`** en los JSON generados | E3_software |

Para repetir las pruebas del kit (no escriben en el repositorio):

```bash
python3 tests/run_all_tests.py          # batería del kit + unitarias de aubo_core
python3 tests/run_kit_tests.py          # solo la batería del kit
python3 -m unittest discover -s tests -p "test_*.py" -v
```

> **Simulación ≠ experimento real.** Las pruebas simuladas demuestran que la lógica del kit hace lo que dice **con un `adb` falso**; no demuestran que funcione en tu móvil o en tu ordenador.

### 8.4 Qué sigue **PENDIENTE DE VERIFICACIÓN**

- **Windows PowerShell 5.1 real** (todo se probó con PowerShell 7 en Linux).
- **Móviles Android reales** de cada marca: Xiaomi/HyperOS (incluida la versión exacta de HyperOS y qué paquetes existen), Samsung One UI, Google Pixel y genéricos; el texto exacto de los menús del móvil.
- **iPhone real** con libimobiledevice y con pymobiledevice3 (backend en hoja de ruta).
- **Equipos físicos macOS y Windows** (y su driver USB/MTP).
- **WiFi ADB, Bluetooth (`bt-detect`), USBMonitor/`pyudev` y `adbtop`** con hardware y redes reales; `adb pair` (Android 11+), no automatizado.
- **Subida real a Google Drive** con `rclone` (y vigencia del `client_id` compartido).
- **Tareas programadas** en un sistema real (sesión 0 en Windows, systemd, launchd).
- **Ejecución real del CI** (`.github/workflows/ci.yml`) en GitHub.
- Este manual no fue probado con usuarios noveles ni revisado por un tercero.

Escala de evidencia que usa el kit: E0 (sin `adb`) · E1 (solo entorno) · E2 (simulación) · E3_software (CI/software) · **E4 (una ejecución con móvil real)** · E5/E6 (replicación sostenida; los scripts nunca los asignan). Ver [«Cómo leer el campo `evidencia`»](#cómo-leer-el-campo-evidencia-de-los-informes).

---

## 9. Anexos: glosario, chuleta de comandos y mapa de archivos

### 9.1 Glosario

| Término | Significa |
|---|---|
| **ADB** | *Android Debug Bridge*: programa de Google para hablar con un móvil Android desde el ordenador |
| **Platform-Tools** | Paquete oficial de Google que incluye `adb` y `fastboot` |
| **Depuración USB** | Opción del móvil que permite que el ordenador lo controle por ADB |
| **Huella RSA** | «Firma» de tu ordenador que el móvil te pide aceptar la primera vez |
| **DryRun / simulación** | Ejecutar «de mentira»: muestra qué haría sin hacerlo |
| **Manifiesto** | Archivo JSON que resume qué hizo una ejecución |
| **Incremental** | Copiar solo lo nuevo o cambiado |
| **`rclone`** | Programa que copia/sincroniza archivos con la nube |
| **Remoto** | Un destino configurado en `rclone` (por ejemplo `gdrive`) |
| **Debloat** | Quitar apps preinstaladas (aquí, solo para el usuario 0 y de forma reversible) |
| **NO TOCAR** | Lista de paquetes críticos que el kit nunca modifica |
| **Perfil OEM** | Reglas según el fabricante (`xiaomi_hyperos`, `samsung_oneui`, `pixel_aosp`, `generic_android`) |
| **LLP JSON compacto** | Formato de los informes del kit: claves en `snake_case` y **sin `null`** (`""` o `[]` si no hay dato) |
| **UDID** | Identificador único de un iPhone/iPad |
| **MTP** | Protocolo para ver archivos del móvil como una unidad (no hace falta para ADB) |

### 9.2 Chuleta de comandos (Windows · Linux/macOS)

| Quiero… | Windows (PowerShell) | Linux / macOS |
|---|---|---|
| Comprobar el entorno | `.\verificar_entorno.ps1` | `./verificar_entorno.sh` |
| Ver qué móviles hay | `.\aubo.ps1 dispositivos` | `./aubo.sh dispositivos` |
| Simular una copia | `.\backup_sync.ps1 -DryRun` | `./backup_sync.sh -n` |
| Copiar | `.\backup_sync.ps1` | `./backup_sync.sh` |
| Copiar (detectando ediciones) | `.\backup_sync.ps1 -Modo tamano_mtime` | `./backup_sync.sh -m tamano_mtime` |
| Copiar y subir a Drive (seguro) | `.\adb-rclone-sync.ps1 -Mode incremental -Profile auto` | (usar `pwsh` o `backup_sync.sh` con `rclone.habilitado`) |
| Simular todo (copia + nube) | `.\adb-rclone-sync.ps1 -DryRun` | `pwsh -File ./adb-rclone-sync.ps1 -DryRun` |
| Conectar por WiFi | `.\backup_sync.ps1 -Wifi -WifiIp <IP_DEL_MOVIL>` | `./backup_sync.sh --wifi --wifi-ip <IP_DEL_MOVIL>` |
| Diagnóstico | `.\optimizador-android\diagnostico_redmi.ps1` | `pwsh -File ./optimizador-android/diagnostico_redmi.ps1` |
| Respaldo de configuración | `.\optimizador-android\respaldo_redmi.ps1` | `pwsh -File ./optimizador-android/respaldo_redmi.ps1` |
| Simular mejoras | `.\optimizador-android\aplicar_mejoras.ps1` | `pwsh -File ./optimizador-android/aplicar_mejoras.ps1` |
| Aplicar mejoras | `… aplicar_mejoras.ps1 -Confirmar` | `… aplicar_mejoras.ps1 -Confirmar` |
| Deshacer (simulación / real) | `… revertir_mejoras.ps1` / `… -Confirmar` | igual con `pwsh -File` |
| Monitor USB | `.\aubo.ps1 monitor --once` | `./aubo.sh monitor --once` |
| Generar tarea programada | `.\aubo.ps1 programar --so windows` | `./aubo.sh programar --so linux` |

(En Windows, si hace falta, anteponé `powershell -NoProfile -ExecutionPolicy Bypass -File` como se explica en [2.9](#29-cómo-ejecutar-scripts-en-windows-y-el-aviso-de-ejecución-de-scripts-deshabilitada). En esta tabla, `…` abrevia `.\optimizador-android\` o `./optimizador-android/`.)

### 9.3 Todos los subcomandos de `aubo`

| Subcomando | Para qué | ¿Cambia algo? |
|---|---|---|
| `dispositivos` | Lista Android e iOS | No (lectura) |
| `info --id <ID>` | Información del móvil/iPhone | No |
| `plan-backup --id <ID> --origen <ruta_móvil> --destino <carpeta> [--modo tamano\|tamano_mtime] [--confirmar]` | Plan y copia incremental | Solo con `--confirmar` (copia al ordenador) |
| `diag --id <ID> [--adbtop] [--adbtop-paquete P]` | Diagnóstico ligero | No |
| `wifi-connect --ip <IP> [--puerto N] [--serial S] [--sin-tcpip] [--confirmar]` | WiFi ADB | Solo con `--confirmar` (cambia el modo de `adbd` hasta reiniciar) |
| `bt-detect [--so …] [--mostrar-direcciones]` | Bluetooth emparejados | No |
| `monitor [--once] [--ciclos N] [--intervalo S] [--fuentes …] [--sin-pyudev]` | Eventos connect/disconnect | No |
| `respaldo-ios --id <UDID> --destino <carpeta> [--confirmar]` | Respaldo completo iOS | Solo con `--confirmar` |
| `perfiles` | Lista perfiles OEM | No |
| `protegido --paquete <P> [--perfil <ID>]` | ¿Está en NO TOCAR? | No |
| `programar [--so …] [--hora HH:MM]` | Genera una tarea programada | No (solo imprime) |

Opciones de transporte para `dispositivos`, `info`, `plan-backup` y `diag`: `--wifi IP[:PUERTO]`, `--transporte` o `--profile usb|wireless`, `--config <config_sync.json>`, `--dry-run`.

### 9.4 Mapa de archivos que genera el kit

| Archivo / carpeta | Lo crea | Contenido sensible |
|---|---|---|
| `estado_usb_<fecha_hora>_<pid>.json` | `verificar_entorno.*` | Serial y modelo del móvil |
| `<destino>/<modelo>_<serial>/<categoria>/…` | `backup_sync.*`, `adb-rclone-sync.ps1`, `aubo plan-backup` | **Tus archivos personales** |
| `manifest_<fecha_hora>_<pid>.json` | `backup_sync.*` | Serial, rutas |
| `_manifiestos/manifest_adb_rclone_<fecha_hora>_<pid>.json` | `adb-rclone-sync.ps1` | Serial, rutas, SHA256 |
| `logs/…log` | varios | Rutas y serial |
| `diagnosticos/diagnostico_<serial>_<…>.json` y `…_crudo/` | `diagnostico_redmi.ps1` | Serial, apps, permisos |
| `respaldos/respaldo_<serial>_<…>/` | `respaldo_redmi.ps1` | Apps, ajustes, serial |
| `cambios/<serial>/cambios_…json`, `reversion_…json` | `aplicar_mejoras.ps1`, `revertir_mejoras.ps1` | Apps, serial |

### 9.5 Ficha LLP del manual (compacta)

```json
{"tipo":"manual-usuario","proyecto":"android-usb-backup-optimizer","version_kit":"3.1.0","idioma":"es","autoria":"Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA","orcid":"0000-0001-8601-1963","licencia_docs":"CC BY 4.0","licencia_codigo":"MIT","fecha":"2026-12-11","evidencia_kit":"E2_E3_software","pruebas_kit":"220/220","pruebas_unitarias":"56/56","hardware_real":"PENDIENTE DE VERIFICACIÓN","pendiente":["windows_powershell_5_1","android_multi_oem_real","iphone_real","macos_windows_fisicos","wifi_bluetooth_usbmonitor_adbtop_reales","drive_real","ci_github"]}
```

— Fin del manual —
