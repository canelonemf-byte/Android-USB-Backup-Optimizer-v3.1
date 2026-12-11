# rclone + Google Drive · remoto `gdrive`

**Autoría: Lázaro López Paz (con asistencia de IA)** · Licencia: CC BY 4.0

Fuente: documentación oficial de rclone para Google Drive, https://rclone.org/drive/ (consultada el 2026-12-10, E3). Configuración en tu PC: PENDIENTE DE VERIFICACIÓN.

## 1. Instalar rclone
- Windows: descargá el zip desde https://rclone.org/downloads/, descomprimí y poné `rclone.exe` en una carpeta del PATH (p. ej. `C:\rclone`), o `winget install Rclone.Rclone`.
- Comprobá: `rclone version`.

## 2. Crear el remoto `gdrive`
```powershell
rclone config
```
Respuestas (según el asistente oficial):
| Pregunta | Respuesta |
|---|---|
| `n/s/q>` | `n` (New remote) |
| `name>` | `gdrive` |
| `Storage>` | `drive` (Google Drive) |
| `client_id>` / `client_secret>` | tu propio client_id (ver nota) |
| `scope>` | `1` (drive, acceso completo) |
| `service_account_file>` | Enter (vacío) |
| `Edit advanced config?` | `n` |
| `Use web browser to automatically authenticate rclone with remote?` | `y` → se abre el navegador → iniciá sesión con tu cuenta Google → **Permitir** |
| `Configure this as a Shared Drive (Team Drive)?` | `n` |
| `Keep this "gdrive" remote?` | `y` |

**Nota client_id:** rclone avisa que su client_id compartido "se retira y dejará de funcionar durante 2026" y que crear uno propio es necesario (E3). Cómo crear uno: https://rclone.org/drive/#making-your-own-client-id. Si el compartido sigue funcionando hoy: PENDIENTE DE VERIFICACIÓN.

## 3. Verificar
```powershell
rclone listremotes        # debe mostrar: gdrive:
rclone lsd gdrive:        # lista carpetas de tu Drive
```
Si `gdrive:` no aparece, `adb-rclone-sync.ps1` lo detecta, no sube nada y muestra estos pasos en el log.

## 4. Modos de subida (`adb-rclone-sync.ps1 -Mode`)
| Modo | Comando rclone | Borra en Drive | Sobrescribe archivo de Drive más nuevo |
|---|---|---|---|
| `copy` (defecto, seguro) | `rclone copy` | No | Sí, si es distinto |
| `sync` (espejo) | `rclone sync` | **Sí** (requiere `-Force`, salvo `-DryRun`) | Sí |
| `incremental` (inteligente) | `rclone copy --update` (+ `--checksum`) | No | **No** |

**Hallazgo `--update` + `--checksum`** (rclone docs https://rclone.org/docs/#update + prueba local con rclone v1.76.1, E4):
- `--update` saltea los archivos que existen en destino y tienen fecha de modificación **más nueva** que el origen ("Destination is newer than source, skipping").
- Si el destino es **más viejo**: se actualiza si el tamaño difiere; con igual tamaño, si el checksum difiere o no está disponible.
- Si las fechas son **iguales**: se actualiza si el tamaño difiere; el checksum solo se mira si está `--checksum`.
- No hay conflicto: `--checksum` solo agrega la comparación por hash (Drive guarda MD5) cuando las fechas empatan; `--update` sigue protegiendo lo más nuevo en Drive.
- Prueba: remoto más nuevo y distinto → con `--update --checksum` se conservó el remoto; sin `--update` (`copy --checksum`) fue reemplazado por el local.
- Límite: la decisión usa **fechas de modificación**, no "qué contenido es más nuevo". Si las fechas del móvil no se conservan (la copia local usa `adb pull -a`, que conserva fecha) o hay desfase de reloj, puede saltear o subir de más. Comportamiento real contra Google Drive: PENDIENTE DE VERIFICACIÓN.

## 5. Perfiles de flags (`-Profile`)
| Perfil | transfers | checkers | drive-chunk-size | buffer-size | drive-pacer-burst | tpslimit | Memoria buffers estimada* |
|---|---|---|---|---|---|---|---|
| base (flags del usuario; `auto` sin archivos) | 6 | 12 | 64M | 32M | 150 | 8 | ~576 MiB |
| `small` (muchos archivos chicos) | 12 | 24 | 16M | 16M | 150 | 8 | ~384 MiB |
| `large` (videos grandes) | 3 | 6 | 128M | 64M | 200 | 10 | ~576 MiB |
| `slow` (conexión lenta/medida) | 2 | 4 | 32M | 16M | 100 | 2 | ~96 MiB |

Todos incluyen además: `--fast-list --checksum --drive-stop-on-upload-limit --retries 5 --exclude *.tmp --exclude *.cache --exclude Thumbs.db`.
`-BwLimit 1M` (opcional) agrega `--bwlimit 1M`.

`auto`: usa `large` si ≥50 % de los bytes están en archivos >100 MB o si la mediana ≥100 MB; si no, `small`; si no hay archivos, flags base.
\* Estimación según rclone: buffers ≈ transfers × (chunk + buffer) (Drive guarda 1 chunk en memoria por transferencia). Peor caso ~576 MiB de RAM. No incluye memoria de listados (`--fast-list` usa más con millones de archivos). Medición real: PENDIENTE DE VERIFICACIÓN.
