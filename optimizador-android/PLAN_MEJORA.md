# PLAN DE MEJORA · Xiaomi Redmi Note 14 Pro+ 5G (HyperOS) por ADB — optimizador-android (Android USB Backup Optimizer v1.0, actualizado en v3.0)

**Autoría: Lázaro López Paz (con asistencia de IA)** · Documentos: CC BY 4.0 · Código (`.ps1`, `.json`): MIT
Fecha: 2026-12-10 (hora Madrid)

## 0. Reglas de seguridad (obligatorias)
1. **Nada se aplica sin tu confirmación explícita.** Todos los scripts de cambio son **simulación por defecto**; solo actúan con `-Confirmar`.
2. **Respaldo primero.** `aplicar_mejoras.ps1 -Confirmar` se niega (código 6) si no hay un respaldo de `respaldo_redmi.ps1` de menos de 24 h para ese serial.
3. **Verificar antes de implementar.** Primero `diagnostico_redmi.ps1` (solo lectura) y revisar el plan en simulación.
4. **Todo reversible.** Cada cambio guarda su comando inverso en el manifiesto `cambios_<serial>_<ts>.json`; `revertir_mejoras.ps1` lo usa (o el respaldo).
5. **Sin root.** Solo comandos ADB de usuario (`pm ... --user 0`, `settings`, `appops`, `am set-standby-bucket`).

## 1. Escala de evidencia
| Nivel | Significado |
|---|---|
| E0 | Supuesto sin evidencia |
| E1 | Referencia indirecta |
| E2 | Fuente secundaria (blogs, foros, XDA, listas comunitarias como UAD-ng) |
| E3 | Documentación oficial (Android Developers, Xiaomi Support) |
| E4 | Comprobado en una computadora de pruebas, sin el móvil |
| E5 | Probado con ADB simulado (mock) |
| E6 | Verificado directamente en tu Redmi real |

Lo que no está comprobado se marca **PENDIENTE DE VERIFICACIÓN**.

> **Nota v3.0 (escala unificada del kit, ver README «Escala de evidencia»):** los resultados del kit con ADB simulado o en CI son **E2 / E3_software**; una sola ejecución con un móvil real es **E4**; **E5/E6** quedan reservados para replicación sostenida. Las marcas «E5» (ADB simulado) de las tablas de este plan, conservadas por historial, equivalen a **E2 / E3_software** en la escala unificada, y nada de este plan está verificado aún en un Redmi real (**PENDIENTE DE VERIFICACIÓN**).

## 2. Versión de sistema del modelo (verificada en web, fuentes secundarias)
| Etapa | Versión | Evidencia |
|---|---|---|
| Lanzamiento global (ene-2025) | HyperOS 1 / Android 14 | E2 |
| Actualización 2025 | HyperOS 2 / Android 15 (Global OS2.0.2.0.VOPMIXM, EEA OS2.0.4.0.VOPEUXM) | E2 |
| Última estable (dic-2026) | HyperOS 3 / Android 16 — Europa OS3.0.307.0.WOPEUXM (13-nov-2026), Global OS3.0.307.0.WOPMIXM (20-sep-2026) | E2 |

➡️ **El móvil puede estar en Android 16 / HyperOS 3**, no solo 14/15. La versión real: **PENDIENTE DE VERIFICACIÓN** → la lee `diagnostico_redmi.ps1` (`ro.build.version.release`, `ro.mi.os.version.name`, `ro.build.version.incremental`).
Fuentes: https://www.xiaomiplanet.com/rom/redmi-note-14-pro-plus-5g/ · https://miuirom.org/phones/redmi-note-14-pro-plus-5g · https://www.notebookcheck.net/Xiaomi-begins-HyperOS-3-rollout-for-the-Redmi-Note-14-lineup-starting-with-the-Pro-Plus-5G.1164086.0.html

## 3. Orden de uso recomendado (en tu PC Windows, PowerShell)
```powershell
cd optimizador-android          # o la carpeta donde copies optimizador-android
.\diagnostico_redmi.ps1 -Serial <SERIAL>          # 1) solo lectura
.\respaldo_redmi.ps1    -Serial <SERIAL>          # 2) respaldo de configuración (+ -IncluirMedios para simular copia de medios)
# 3) editá mejoras_config.json: poné "enabled": true SOLO en lo que quieras y completá las listas de paquetes
.\aplicar_mejoras.ps1   -Serial <SERIAL>          # 4) SIMULACIÓN: revisá los comandos exactos
.\aplicar_mejoras.ps1   -Serial <SERIAL> -Confirmar   # 5) aplicar (solo tras tu confirmación)
.\revertir_mejoras.ps1  -Serial <SERIAL>          # 6) SIMULACIÓN de reversión
.\revertir_mejoras.ps1  -Serial <SERIAL> -Confirmar   # 7) revertir de verdad
.\revertir_mejoras.ps1  -DesdeRespaldo C:\AndroidUSBToolkit\respaldos\respaldo_<SERIAL>_<ts>   # alternativa: volver al estado del respaldo
```
Salidas por defecto: `C:\AndroidUSBToolkit\diagnosticos\`, `C:\AndroidUSBToolkit\respaldos\`, `C:\AndroidUSBToolkit\cambios\<serial>\`, logs en `C:\AndroidUSBToolkit\logs\`.
(En Linux/macOS, `C:\AndroidUSBToolkit\...` se reemplaza por la carpeta de datos del usuario — `$AUBO_DATA_DIR`, `~/Library/Application Support/AndroidUSBToolkit` o `~/.local/share/AndroidUSBToolkit` —, nunca por la carpeta del kit; v3.0.)
Si hay **dos móviles** conectados, indicá `-Serial` (si no, el script se detiene y te lo pide).

## 4. Cambios propuestos por área

### 4.1 Rendimiento / fluidez
| id | Cambio | Comando ADB | Beneficio esperado | Riesgo | Reversión | Evidencia |
|---|---|---|---|---|---|---|
| perf_animaciones_05 | Animaciones de ventana, transición y animator a 0,5x | `settings put global window_animation_scale 0.5` (ídem `transition_animation_scale`, `animator_duration_scale`) | Sensación de mayor fluidez (las animaciones duran la mitad). **No aumenta la potencia real.** | bajo | Restaura el valor anterior guardado en el manifiesto (normalmente 1.0) | E2 |
| (no incluido) | Límite de procesos en segundo plano (Opciones de desarrollador) | — | Ninguno fiable | — | — | E2 |

**Por qué NO recomendamos el límite de procesos en segundo plano:** solo vacía apps en caché; al volver a ellas arrancan «en frío» (más lentas, se pierde su estado) y consume más CPU/batería; puede cortar sincronización, música o navegación. Dejar «Límite estándar». Fuentes: https://www.digitbin.com/limit-background-processes-android/ · https://android.stackexchange.com/questions/62387/are-there-any-downsides-or-risks-to-limiting-background-processes
Animaciones: https://drfone.wondershare.com/android-xiaomi/speed-up-miui-hyperos-animation-ui-responsiveness.html · https://www.androidpolice.com/how-to-speed-up-animations-on-your-android-phone/

**MANUAL (ajustes HyperOS, sin ADB):** Ajustes > Ajustes adicionales > Opciones de desarrollador > sección Dibujo > «Escala de animación de ventana», «Escala de animación de transición», «Escala de duración de animator» → 0,5x. (Opciones de desarrollador se activan tocando 7 veces «Versión de OS» en Acerca del teléfono.) E2.

### 4.2 Batería
| id | Cambio | Comando ADB | Beneficio esperado | Riesgo | Reversión | Evidencia |
|---|---|---|---|---|---|---|
| bat_standby_restricted | Apps **elegidas por vos** al bucket «restricted» de App Standby | `am set-standby-bucket <pkg> restricted` | Menos trabajo y red en segundo plano | medio: notificaciones retrasadas; abrir la app puede sacarla del bucket | `am set-standby-bucket <pkg> <bucket anterior>` (leído antes con `am get-standby-bucket`) | E3 (comando) / E1 (beneficio real en HyperOS) |
| bat_restringir_segundo_plano | appops `RUN_ANY_IN_BACKGROUND = ignore` para apps **elegidas** | `cmd appops set <pkg> RUN_ANY_IN_BACKGROUND ignore` | Restringe ejecución en segundo plano | medio: puede afectar notificaciones/sincronización | `cmd appops set <pkg> RUN_ANY_IN_BACKGROUND <modo anterior>` | E2/E3 |

Las listas `paquetes` vienen **vacías**: las completás vos. El kit no elige apps por su cuenta.
Fuente buckets: https://developer.android.com/topic/performance/appstandby · https://developer.android.com/about/versions/12/behavior-changes-all

**MANUAL (ajustes HyperOS, sin ADB):** Ajustes > Aplicaciones > Administrar aplicaciones > <app> > Ahorro de batería → «Ahorro de batería» o «Restringir actividad en segundo plano»; y revisar «Inicio automático en segundo plano». Modo global: Ajustes > Batería > modo actual → Ahorro / Ultra ahorro. E3 (Xiaomi FAQ): https://www.mi.com/global/support/faq/details/KA-507611/ · https://www.mi.com/global/support/faq/details/KA-526422/

### 4.3 Almacenamiento / limpieza
| id | Cambio | Comando ADB | Beneficio esperado | Riesgo | Reversión | Evidencia |
|---|---|---|---|---|---|---|
| alm_trim_caches | Pedir a Android liberar cachés de apps | `pm trim-caches 999G` | Espacio de cachés recuperado (variable) | bajo (las apps pueden tardar un poco más la primera vez) | No reversible; las cachés se regeneran solas. No borra archivos del usuario. | E2 |
| alm_informe_archivos | **INFORME** de archivos grandes (>100 MB) y posibles duplicados (mismo tamaño + mismo nombre) en /sdcard | `find /sdcard ... stat` | Saber qué ocupa espacio | bajo (solo lectura) | — | E1 |

**Nunca se borran archivos del usuario automáticamente.** Los duplicados son heurística (no compara contenido).
**MANUAL (ajustes HyperOS, sin ADB):** app Seguridad > Limpiador (revisá lo que propone antes de «Limpiar»); Seguridad > Limpieza profunda para archivos grandes; Ajustes > Acerca del teléfono > Almacenamiento. E3: https://www.mi.com/global/support/faq/details/KA-569684/

### 4.4 Privacidad + quitar apps preinstaladas (debloat)
| id | Cambio | Comando ADB | Beneficio esperado | Riesgo | Reversión | Evidencia |
|---|---|---|---|---|---|---|
| priv_revocar_permisos | Revocar permisos **elegidos** (ubicación, cámara, micrófono…) a apps **elegidas** | `pm revoke --user 0 <pkg> <permiso>` | Menos acceso a datos sensibles | medio: la app puede dejar de funcionar bien hasta volver a concederlo | `pm grant --user 0 <pkg> <permiso>` | E3 |
| priv_debloat_anuncios_telemetria | Quitar para el usuario 0 apps de anuncios/telemetría Xiaomi **elegidas** | `pm uninstall -k --user 0 <pkg>` | Menos anuncios y telemetría del sistema | bajo–medio | `cmd package install-existing --user 0 <pkg>` | E2 |
| debloat_preinstaladas | Quitar para el usuario 0 apps preinstaladas **elegidas** | `pm uninstall -k --user 0 <pkg>` | Menos procesos y espacio ocupado por apps que no usás | bajo–medio | `cmd package install-existing --user 0 <pkg>` | E2 |

**Método de debloat:** HyperOS bloquea `pm disable-user` en apps del sistema («SecurityException: Cannot disable system packages»). Por eso el método por defecto es `pm uninstall -k --user 0` (quita la app solo para el usuario 0; el APK sigue en la partición del sistema). Hay una alternativa `metodo_debloat: "deshabilitar"` que prueba `disable-user` e informa si HyperOS la bloquea. E2: https://github.com/brevent/Brevent/issues/902 · https://github.com/DoAideAi/DoAide-Debloat/issues/3. Alguna fuente menciona que HyperOS 4 podría bloquear también la desinstalación por usuario → **PENDIENTE DE VERIFICACIÓN** en tus móviles (hacé primero una prueba con una sola app de bajo riesgo).

**Candidatos sugeridos (no se aplican solos; copialos a `paquetes` si querés):**
| Paquete | Qué es | Riesgo | UAD-ng | Evidencia |
|---|---|---|---|---|
| com.miui.analytics | Xiaomi Analytics (telemetría) | bajo | Recommended | E2 |
| com.miui.msa.global | MSA, anuncios del sistema | medio | Recommended | E2 |
| com.miui.daemon | MIUI Daemon (recolección de datos; otras fuentes aconsejan conservarlo) | medio | Recommended | E2 |
| com.miui.android.fashiongallery | Carrusel de fondos | bajo | Recommended | E2 |
| com.facebook.appmanager / com.facebook.system / com.facebook.services | Servicios de Facebook preinstalados | bajo | Recommended | E2 |
| com.xiaomi.mipicks | GetApps (tienda Xiaomi) | medio | Recommended | E2 |
| com.miui.bugreport | Mi Feedback | bajo | Recommended | E2 |
| com.miui.player / com.miui.videoplayer | Mi Música / Mi Video | bajo | Recommended | E2 |

Lista UAD-ng (consultada 2026-12-10): https://github.com/Universal-Debloater-Alliance/universal-android-debloater-next-generation · JSON: https://raw.githubusercontent.com/Universal-Debloater-Alliance/universal-android-debloater-next-generation/main/resources/assets/uad_lists.json
Que un paquete exista en **tu** Redmi con HyperOS 3: **PENDIENTE DE VERIFICACIÓN** (el diagnóstico lista todos los paquetes).

**MANUAL (ajustes HyperOS, sin ADB) — preferible antes que quitar paquetes:** buscar en Ajustes «Autorización y revocación» → revocar **msa** (y MiuiDaemon si aparece); Ajustes > Privacidad > Servicios de anuncios → desactivar anuncios personalizados; en Seguridad/Limpiador/Navegador desactivar «Recibir recomendaciones». E2: https://www.xiaomiplanet.com/thanks-these-settings-completely-turn-off-ads-in-system-hyperos-2/

### 4.5 Seguridad + respaldo
| id | Cambio | Comando ADB | Beneficio | Riesgo | Reversión | Evidencia |
|---|---|---|---|---|---|---|
| seg_informe | **INFORME**: parche de seguridad, cifrado (`ro.crypto.state`/`type`), Depuración USB (`adb_enabled`), orígenes desconocidos, arranque verificado | `getprop`, `settings get` | Saber el estado | bajo (solo lectura) | — | E3 |
| respaldo_redmi.ps1 | Respaldo de listas de paquetes (`pm list packages -f -u`, `-d`, `-e`, `-3`, `-s`), `settings list global/system/secure`, `dumpsys appops`, escalas de animación, getprops + SHA256SUMS | solo lectura | Permite revertir | bajo | — | E5 |

- **`adb backup` está obsoleto**: el binario de adb avisa «adb backup is deprecated», y desde Android 12 excluye los datos de apps que apuntan a API 31+. Por eso el kit **no lo usa**. E3: https://developer.android.com/about/versions/12/behavior-changes-12
- Copia de medios (fotos/documentos): opcional con `-IncluirMedios`, que llama a `../adb-rclone-sync.ps1` **en DryRun por defecto**; con `-MediosReal` copia de verdad desde el móvil (nunca borra en el móvil).
- **Recomendación:** al terminar, desactivá Depuración USB: Ajustes > Ajustes adicionales > Opciones de desarrollador > Depuración USB. E3 (FAQ Xiaomi).

## 5. Lista NO TOCAR (bloqueada por código en `redmi_comun.ps1`, no editable desde la config)
| Paquete | Motivo | UAD-ng |
|---|---|---|
| android | Núcleo del sistema | — |
| com.android.systemui (+ prefijo com.miui.systemui) | Interfaz del sistema | Unsafe |
| com.android.settings, com.xiaomi.misettings | Ajustes | Unsafe |
| com.android.phone | Teléfono/llamadas (UAD: romper actualizaciones) | Expert |
| com.android.providers.* (telephony, settings, contacts, media, downloads) | Proveedores de datos | — |
| com.android.server.telecom, com.android.incallui, com.android.contacts, com.android.mms | Llamadas y mensajes | — |
| com.android.permissioncontroller / com.google.android.permissioncontroller | Gestor de permisos | — |
| com.lbe.security.miui | Gestor de permisos Xiaomi | Unsafe |
| com.android.packageinstaller / com.google.android.packageinstaller | Instalador | — |
| com.android.shell, com.android.keychain, com.android.location.fused, com.android.bluetooth, com.android.nfc | Servicios base | — |
| com.android.networkstack (+ prefijo com.google.android.networkstack, .tethering) | Red | — |
| com.android.externalstorage, com.android.se, com.android.dynsystem | Almacenamiento / seguridad | — |
| com.google.android.gms, com.google.android.gsf, com.android.vending | Servicios de Google Play / Play Store | Expert |
| com.google.android.webview | WebView | — |
| com.miui.securitycenter, com.miui.securityadd | Seguridad Xiaomi (securityadd: posible bootloop) | Expert |
| com.xiaomi.finddevice | Buscar dispositivo | Expert |
| com.miui.home | Lanzador (pantalla de inicio) | Expert |
| com.miui.system, com.miui.rom | Núcleo MIUI/HyperOS | Unsafe |
| com.xiaomi.xmsf | Xiaomi Service Framework | Expert |
| com.miui.powerkeeper, com.xiaomi.joyose | Gestión de energía / rendimiento | Expert |
| com.xiaomi.micloud.sdk | Dependencia de Mi Cloud | Unsafe |
| com.android.updater | Actualizador (UAD: bootloop si se quita) | Expert |
| paquetes `*.overlay` / que contengan `rro` | Superposiciones de recursos | — |

El bloqueo aplica a debloat, standby, appops y revocación de permisos, tanto al aplicar como al revertir (en la reversión desde respaldo, si un paquete NO TOCAR aparece quitado, se informa y no se toca).

## 6. Códigos de salida
| Código | Significado |
|---|---|
| 0 | OK |
| 1 | adb no encontrado / ningún móvil / varios móviles sin `-Serial` |
| 2 | Error de config, fuente de reversión inválida o algún comando falló |
| 6 | `aplicar_mejoras.ps1 -Confirmar` rechazado: no hay respaldo < 24 h para ese serial |

## 7. Limitaciones conocidas
- Reversión desde **manifiesto**: revierte exactamente lo que aplicó el kit (excepto `pm trim-caches`, no reversible).
- Reversión desde **respaldo** (v3.0): restaura `settings` global/system/secure que difieran, reinstala para el usuario 0 **solo** los paquetes que estaban instalados en el respaldo (`paquetes_instalados.txt`; los que ya estaban quitados antes del respaldo siguen quitados), rehabilita paquetes deshabilitados y restaura, desde `estado_apps.json`, buckets de standby, `RUN_ANY_IN_BACKGROUND` y permisos de ejecución de las apps de usuario y de las listadas en `mejoras_config.json`. Respaldos de la v1.0 (sin esos archivos): se usa el comportamiento anterior y se avisa.
- Revocación de permisos (v3.0): solo se revoca un permiso que estaba **concedido**; el manifiesto lo marca `concedido_antes: true` y la reversión solo vuelve a conceder esos. Los manifiestos v1.0 sin esa marca se omiten con aviso (revisalos a mano).
- Duplicados = mismo tamaño + mismo nombre (heurística).
- Probado solo con ADB simulado en Linux con pwsh 7.7.1 (v1.0) y pwsh 7.4.6 (v3.0): evidencia **E2 / E3_software**. Windows PowerShell 5.1 y Redmi reales: **PENDIENTE DE VERIFICACIÓN**.

## 8. PENDIENTE DE VERIFICACIÓN
- Versión exacta de HyperOS/Android y parche de seguridad de tu móvil.
- Si HyperOS 3 en este modelo permite `pm uninstall -k --user 0` para apps del sistema (o si lo bloquea como algunas fuentes indican para HyperOS 4).
- Presencia real de los paquetes candidatos (msa, analytics, daemon, mipicks…).
- Nombres exactos de menús de HyperOS 3 (pueden variar respecto a HyperOS 1/2).
- Ejecución en Windows PowerShell 5.1 real de esta versión pública.
