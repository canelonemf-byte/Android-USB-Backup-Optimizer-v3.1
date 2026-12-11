#!/usr/bin/env bash
# verificar_entorno.sh — Diagnóstico de entorno USB/ADB (Linux/macOS)
# Autoría: Lázaro López Paz (con asistencia de IA)
# Licencia: MIT
# Solo lectura: no modifica nada en el móvil ni en la PC (salvo el JSON de salida).
#
# Uso: ./verificar_entorno.sh [-o CARPETA_SALIDA] [-r REMOTO_RCLONE]
#
# Salida: estado_usb_<AAAAMMDD_HHMMSS>_<pid>.json (LLP JSON compacto: sin null, sin nombre del equipo)
# Carpeta por defecto (fuera del kit): $AUBO_DATA_DIR, o ~/Library/Application Support/AndroidUSBToolkit (macOS),
# o ${XDG_DATA_HOME:-~/.local/share}/AndroidUSBToolkit (Linux) + /estados

set -u
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
data_root() {
  if [ -n "${AUBO_DATA_DIR:-}" ]; then printf '%s' "$AUBO_DATA_DIR"
  elif [ "$(uname -s)" = "Darwin" ]; then printf '%s' "$HOME/Library/Application Support/AndroidUSBToolkit"
  else printf '%s' "${XDG_DATA_HOME:-$HOME/.local/share}/AndroidUSBToolkit"; fi
}
OUT_DIR="$(data_root)/estados"
RC_REMOTE_WANT=""

while [ $# -gt 0 ]; do
  case "$1" in
    -o|--salida) OUT_DIR="${2:-}"; shift 2 ;;
    -r|--remoto) RC_REMOTE_WANT="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "Opción desconocida: $1" >&2; exit 2 ;;
  esac
done
mkdir -p "$OUT_DIR" || { echo "No puedo crear $OUT_DIR" >&2; exit 1; }

# ---------- utilidades ----------
TS_FILE="$(date +%Y%m%d_%H%M%S)_$$"
iso_ts() {
  local z
  z="$(date +%z)"               # +0100
  printf '%s%s:%s' "$(date +%Y-%m-%dT%H:%M:%S)" "${z:0:3}" "${z:3:2}"
}
TS_ISO="$(iso_ts)"

json_escape() {
  # Escapa una cadena para JSON (UTF-8 se deja pasar)
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\t'/\\t}"
  s="${s//$'\r'/}"
  s="${s//$'\n'/\\n}"
  printf '%s' "$s"
}
jstr() { printf '"%s"' "$(json_escape "$1")"; }
# LLP: sin null; si no hay dato numérico se escribe "" (BUG-09)
jnum_or_empty() { if [[ "$1" =~ ^[0-9]+$ ]]; then printf '%s' "$1"; else printf '""'; fi; }
jbool() { if [ "$1" = "1" ]; then printf 'true'; else printf 'false'; fi; }

PEND=()
add_pend() { PEND+=("$1"); }

find_tool() {
  # $1 = nombre (adb|fastboot). Busca en PATH y rutas típicas del SDK.
  local name="$1" p
  if p="$(command -v "$name" 2>/dev/null)"; then printf '%s' "$p"; return 0; fi
  for p in "$HOME/Library/Android/sdk/platform-tools/$name" \
           "$HOME/Android/Sdk/platform-tools/$name" \
           "$HOME/platform-tools/$name" \
           "/opt/platform-tools/$name" \
           "/usr/lib/android-sdk/platform-tools/$name"; do
    if [ -x "$p" ]; then printf '%s' "$p"; return 0; fi
  done
  return 1
}

# ---------- host ----------
OS_NAME="$(uname -s)"
case "$OS_NAME" in
  Darwin) OS_LABEL="macOS" ;;
  Linux)  OS_LABEL="Linux" ;;
  MINGW*|MSYS*|CYGWIN*) OS_LABEL="Windows (entorno $OS_NAME)" ;;
  *) OS_LABEL="$OS_NAME" ;;
esac
OS_VER="$(uname -r)"
if [ "$OS_NAME" = "Darwin" ]; then OS_VER="$(sw_vers -productVersion 2>/dev/null || uname -r)"; fi
# Privacidad (BUG-11): el nombre del equipo no se escribe en el JSON ni en la salida.

# ---------- adb / fastboot ----------
ADB_PATH=""; FB_PATH=""; ADB_VER=""; FB_VER=""
if ADB_PATH="$(find_tool adb)"; then
  ADB_VER="$("$ADB_PATH" version 2>/dev/null | awk '/^Version/ {print $2; exit}')"
  [ -n "$ADB_VER" ] || ADB_VER="$("$ADB_PATH" version 2>/dev/null | head -n1)"
else
  add_pend "adb no encontrado: instalá Android SDK Platform-Tools (ver GUIA_VINCULACION.md)"
fi
if FB_PATH="$(find_tool fastboot)"; then
  FB_VER="$("$FB_PATH" --version 2>&1 | awk '/fastboot version/ {print $3; exit}')"
else
  add_pend "fastboot no encontrado (no es necesario para backup por ADB)"
fi

# ---------- dispositivos ----------
DEVICES_JSON=()
N_DEV=0
N_AUTH=0

adb_prop() { # serial prop
  "$ADB_PATH" -s "$1" shell getprop "$2" 2>/dev/null | tr -d '\r\n'
}

# Escala LLP: E0 sin adb · E1 solo entorno · E2 adb simulado · E4 una ejecución con móvil real (E5/E6: replicación sostenida)
DEV_EVID="E4"
if [ -n "$ADB_PATH" ] && "$ADB_PATH" version 2>/dev/null | grep -qi mock; then DEV_EVID="E2"; fi
if [ -n "$ADB_PATH" ]; then
  DEV_LIST="$("$ADB_PATH" devices -l 2>/dev/null | tr -d '\r')"
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    case "$line" in
      "List of devices attached"*|*daemon*) continue ;;
    esac
    serial="$(printf '%s' "$line" | awk '{print $1}')"
    state="$(printf '%s' "$line" | awk '{print $2}')"
    [ -z "$serial" ] && continue
    N_DEV=$((N_DEV+1))
    usb_path="$(printf '%s' "$line" | tr ' ' '\n' | awk -F: '$1=="usb"{print $2; exit}')"

    model=""; android=""; hyperos=""; batt=""; st_total=""; st_free=""; ev="E1"
    if [ "$state" = "device" ]; then
      N_AUTH=$((N_AUTH+1))
      model="$(adb_prop "$serial" ro.product.model)"
      android="$(adb_prop "$serial" ro.build.version.release)"
      hyperos="$(adb_prop "$serial" ro.mi.os.version.name)"
      batt="$("$ADB_PATH" -s "$serial" shell dumpsys battery 2>/dev/null | tr -d '\r' | awk -F: '/^ *level:/ {gsub(/ /,"",$2); print $2; exit}')"
      # df -k /sdcard -> Filesystem 1K-blocks Used Available Use% Mounted
      df_line="$("$ADB_PATH" -s "$serial" shell df -k /sdcard 2>/dev/null | tr -d '\r' | awk 'NR>1 && NF>=4 {print; exit}')"
      if [ -n "$df_line" ]; then
        st_total="$(printf '%s' "$df_line" | awk '{printf "%d", $2*1024}')"
        st_free="$(printf '%s' "$df_line" | awk '{printf "%d", $4*1024}')"
      fi
      ev="$DEV_EVID"
    else
      case "$state" in
        unauthorized) add_pend "Dispositivo $serial sin autorizar: aceptá el aviso RSA 'Permitir depuración USB' en el móvil" ;;
        offline)      add_pend "Dispositivo $serial offline: reconectá el cable USB-C" ;;
        no\ permissions|nopermissions) add_pend "Dispositivo $serial: sin permisos USB en el host (Linux: reglas udev)" ;;
        *)            add_pend "Dispositivo $serial en estado '$state'" ;;
      esac
    fi

    DEVICES_JSON+=("$(printf '{"serial":%s,"estado":%s,"conexion":%s,"modelo":%s,"android":%s,"hyperos":%s,"bateria_pct":%s,"almacenamiento_total_bytes":%s,"almacenamiento_libre_bytes":%s,"evidencia":%s}' \
      "$(jstr "$serial")" "$(jstr "$state")" "$(jstr "${usb_path:+usb:$usb_path}")" \
      "$(jstr "$model")" "$(jstr "$android")" "$(jstr "$hyperos")" \
      "$(jnum_or_empty "$batt")" "$(jnum_or_empty "$st_total")" "$(jnum_or_empty "$st_free")" "$(jstr "$ev")")")
  done <<< "$DEV_LIST"
  if [ "$N_DEV" -eq 0 ]; then
    add_pend "adb no ve ningún dispositivo: revisá cable de datos USB-C, Depuración USB y modo USB"
  fi
fi

# ---------- adbtop (v3.1, opcional; solo se detecta, no se ejecuta) ----------
ADBTOP_PATH="$(command -v adbtop 2>/dev/null || true)"
ADBTOP_HINT=""; [ -n "$ADBTOP_PATH" ] || ADBTOP_HINT="adbtop (opcional, diagnóstico avanzado): macOS brew install aabolfazl/tap/adbtop; Linux/macOS script oficial de releases; cargo install adbtop; Arch pacman -S adbtop"

# ---------- rclone (BUG-08) ----------
if [ -z "$RC_REMOTE_WANT" ] && [ -f "$SCRIPT_DIR/config_sync.json" ] && command -v python3 >/dev/null 2>&1; then
  RC_REMOTE_WANT="$(python3 -c 'import json,sys; r=(json.load(open(sys.argv[1],encoding="utf-8")).get("rclone") or {}).get("remoto",""); print("" if r in ("","NOMBRE_REMOTO") else r)' "$SCRIPT_DIR/config_sync.json" 2>/dev/null || true)"
fi
[ -n "$RC_REMOTE_WANT" ] || RC_REMOTE_WANT="gdrive"
RC_PATH=""; RC_VER=""; RC_REMOTES=(); RC_OK=0
if RC_PATH="$(command -v rclone 2>/dev/null)"; then
  RC_VER="$(rclone version 2>/dev/null | head -n1 | tr -d '\r')"
  while IFS= read -r r; do r="${r%$'\r'}"; [ -n "$r" ] && RC_REMOTES+=("$r"); done < <(rclone listremotes 2>/dev/null)
  for r in ${RC_REMOTES[@]+"${RC_REMOTES[@]}"}; do [ "$r" = "${RC_REMOTE_WANT}:" ] && RC_OK=1; done
  [ "$RC_OK" -eq 1 ] || add_pend "rclone: el remoto '${RC_REMOTE_WANT}' no está configurado (rclone config, ver GDRIVE_RCLONE.md): PENDIENTE DE VERIFICACIÓN"
else
  RC_PATH=""
  add_pend "rclone no encontrado (solo necesario para subir a la nube, ver GDRIVE_RCLONE.md)"
fi

# ---------- MTP ----------
MTP_TOOLS=()
MTP_NOTE=""
case "$OS_NAME" in
  Linux)
    for t in jmtpfs go-mtpfs gio gvfs-mount simple-mtpfs; do
      if command -v "$t" >/dev/null 2>&1; then MTP_TOOLS+=("$t"); fi
    done
    if ls /usr/lib/*/gvfs/gvfsd-mtp /usr/libexec/gvfsd-mtp /usr/lib/gvfs/gvfsd-mtp >/dev/null 2>&1; then
      MTP_TOOLS+=("gvfs-mtp")
    fi
    MTP_NOTE="Linux: MTP vía jmtpfs/go-mtpfs o gvfs (explorador de archivos). ADB no requiere MTP."
    [ "${#MTP_TOOLS[@]}" -gt 0 ] || add_pend "Linux: no se detectó herramienta MTP (jmtpfs/go-mtpfs/gvfs); opcional si usás ADB"
    ;;
  Darwin)
    MTP_NOTE="macOS: MTP no es nativo; usar OpenMTP (https://openmtp.ganeshrvel.com/). Disponibilidad de Android File Transfer: PENDIENTE DE VERIFICACIÓN. ADB no requiere MTP."
    if [ -d "/Applications/OpenMTP.app" ]; then MTP_TOOLS+=("OpenMTP"); fi
    if [ -d "/Applications/Android File Transfer.app" ]; then MTP_TOOLS+=("Android File Transfer"); fi
    ;;
  *)
    MTP_NOTE="MTP en este sistema: PENDIENTE DE VERIFICACIÓN"
    ;;
esac

# ---------- evidencia global ----------
if [ "$N_AUTH" -gt 0 ]; then
  EVID="$DEV_EVID"
elif [ -n "$ADB_PATH" ]; then
  EVID="E1"
else
  EVID="E0"
fi
add_pend "Compatibilidad con esta PC y este sistema operativo: PENDIENTE DE VERIFICACIÓN hasta ejecutar el kit aquí"

# ---------- JSON ----------
OUT_FILE="$OUT_DIR/estado_usb_${TS_FILE}.json"
{
  printf '{'
  printf '"tipo":"usb-state","v":"1.0","ts":%s,' "$(jstr "$TS_ISO")"
  printf '"autoria":%s,' "$(jstr "Autoría: Lázaro López Paz (con asistencia de IA)")"
  printf '"host":{"nombre":"","so":%s,"version_so":%s,"shell":%s},' \
    "$(jstr "$OS_LABEL")" "$(jstr "$OS_VER")" "$(jstr "bash ${BASH_VERSION%%(*}")"
  printf '"adb":{"presente":%s,"ruta":%s,"version":%s},' \
    "$(jbool "$([ -n "$ADB_PATH" ] && echo 1 || echo 0)")" "$(jstr "$ADB_PATH")" "$(jstr "$ADB_VER")"
  printf '"fastboot":{"presente":%s,"ruta":%s,"version":%s},' \
    "$(jbool "$([ -n "$FB_PATH" ] && echo 1 || echo 0)")" "$(jstr "$FB_PATH")" "$(jstr "$FB_VER")"
  printf '"rclone":{"presente":%s,"ruta":%s,"version":%s,"remoto_esperado":%s,"remoto_configurado":%s,"remotos":[' \
    "$(jbool "$([ -n "$RC_PATH" ] && echo 1 || echo 0)")" "$(jstr "$RC_PATH")" "$(jstr "$RC_VER")" "$(jstr "$RC_REMOTE_WANT")" "$(jbool "$RC_OK")"
  sep=""
  for r in ${RC_REMOTES[@]+"${RC_REMOTES[@]}"}; do printf '%s%s' "$sep" "$(jstr "$r")"; sep=","; done
  printf ']},'
  printf '"adbtop":{"disponible":%s,"ruta":%s,"sugerencia":%s},' \
    "$(jbool "$([ -n "$ADBTOP_PATH" ] && echo 1 || echo 0)")" "$(jstr "$ADBTOP_PATH")" "$(jstr "$ADBTOP_HINT")"
  printf '"mtp":{"herramientas":['
  sep=""
  for t in ${MTP_TOOLS[@]+"${MTP_TOOLS[@]}"}; do printf '%s%s' "$sep" "$(jstr "$t")"; sep=","; done
  printf '],"nota":%s},' "$(jstr "$MTP_NOTE")"
  printf '"devices":['
  sep=""
  for d in ${DEVICES_JSON[@]+"${DEVICES_JSON[@]}"}; do printf '%s%s' "$sep" "$d"; sep=","; done
  printf '],'
  printf '"resumen":{"dispositivos_detectados":%d,"dispositivos_autorizados":%d},' "$N_DEV" "$N_AUTH"
  printf '"evidencia":%s,' "$(jstr "$EVID")"
  printf '"pendiente":['
  sep=""
  for p in ${PEND[@]+"${PEND[@]}"}; do printf '%s%s' "$sep" "$(jstr "$p")"; sep=","; done
  printf ']'
  printf '}\n'
} > "$OUT_FILE"

# Validación JSON si hay python3
if command -v python3 >/dev/null 2>&1; then
  if ! python3 -m json.tool "$OUT_FILE" >/dev/null 2>&1; then
    echo "AVISO: el JSON generado no es válido, revisalo: $OUT_FILE" >&2
  fi
fi

# ---------- resumen humano ----------
echo "== USB · estado del entorno =="
echo "Host: $OS_LABEL $OS_VER"
echo "adb: ${ADB_PATH:-NO ENCONTRADO} ${ADB_VER:+(v$ADB_VER)}"
echo "fastboot: ${FB_PATH:-NO ENCONTRADO} ${FB_VER:+(v$FB_VER)}"
echo "rclone: ${RC_PATH:-NO ENCONTRADO} · remoto '${RC_REMOTE_WANT}': $([ "$RC_OK" -eq 1 ] && echo configurado || echo NO configurado)"
echo "Dispositivos: $N_DEV detectados, $N_AUTH autorizados"
for d in ${DEVICES_JSON[@]+"${DEVICES_JSON[@]}"}; do printf '  %s\n' "$d"; done
echo "MTP: ${MTP_TOOLS[*]:-ninguna detectada} — $MTP_NOTE"
echo "Evidencia: $EVID"
if [ "${#PEND[@]}" -gt 0 ]; then
  echo "Pendiente:"
  for p in "${PEND[@]}"; do echo "  - $p"; done
fi
echo "JSON: $OUT_FILE"
