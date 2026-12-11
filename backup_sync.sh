#!/usr/bin/env bash
# backup_sync.sh — Backup incremental por ADB de móviles Android (Linux/macOS)
# Autoría: Lázaro López Paz (con asistencia de IA)
# Licencia: MIT
#
# - Copia (adb pull) las carpetas listadas en config_sync.json desde cada móvil autorizado.
# - Destino: <destino_local>/<modelo>_<serial>/<categoria>/...
# - Incremental: omite archivos locales que ya existen con el mismo tamaño (modo "tamano", por defecto) o con el
#   mismo tamaño Y la misma fecha de modificación ±2 s (modo "tamano_mtime": detecta ediciones de igual tamaño).
# - Si un archivo local existe con otro tamaño, se reemplaza la copia LOCAL (nunca el móvil).
# - NUNCA borra ni modifica nada en el móvil (solo usa 'adb shell find/stat' y 'adb pull').
# - Opcional: sube la carpeta local a Google Drive con 'rclone copy' (no borra en Drive).
#
# - Nombres no válidos en Windows: se adaptan con '_' y, si dos nombres acaban iguales, se añade '~<hash6>'.
# - Destino relativo: se resuelve en la carpeta de datos del usuario (nunca dentro del kit):
#   $AUBO_DATA_DIR | ~/Library/Application Support/AndroidUSBToolkit (macOS) | ${XDG_DATA_HOME:-~/.local/share}/AndroidUSBToolkit
# - Códigos de salida: 0 ok · 1 entorno/config · 2 error de listado/copia ADB · 3 ningún móvil autorizado · 4 error de rclone
#
# - v3.1 · WiFi ADB: --wifi (o --perfil-transporte wireless, o "perfil_transporte": "wireless" en la config) ejecuta
#   'adb tcpip <puerto>' (por USB; adbd del móvil queda en modo TCP hasta reiniciar, no toca datos) + 'adb connect <ip>:<puerto>'
#   y respalda SOLO ese móvil por WiFi. IP/puerto: --wifi-ip/--wifi-puerto o "wifi_ip"/"wifi_puerto" (5555 por defecto).
#   --wifi-sin-tcpip: solo 'adb connect'. Con -n solo se informan los comandos previstos. IP/puerto no válidos => código 1.
#   Bluetooth NO sirve para ADB (ver README).
#
# Uso: ./backup_sync.sh [-c config_sync.json] [-s SERIAL] [-n] [-m tamano|tamano_mtime]
#                       [--wifi] [--wifi-ip IP] [--wifi-puerto N] [--wifi-sin-tcpip] [--perfil-transporte usb|wireless]

set -u
set -o pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="$SCRIPT_DIR/config_sync.json"
ONLY_SERIAL=""
DRY_RUN=0
MODO=""
WIFI_FLAG=0; WIFI_IP=""; WIFI_PORT=""; WIFI_NO_TCPIP=0; T_PERFIL=""

while [ $# -gt 0 ]; do
  case "$1" in
    -c|--config) CONFIG="${2:-}"; shift 2 ;;
    -s|--serial) ONLY_SERIAL="${2:-}"; shift 2 ;;
    -n|--dry-run|-DryRun) DRY_RUN=1; shift ;;
    -m|--modo) MODO="${2:-}"; shift 2 ;;
    -w|--wifi|-Wifi) WIFI_FLAG=1; shift ;;
    --wifi-ip) WIFI_IP="${2:-}"; shift 2 ;;
    --wifi-puerto) WIFI_PORT="${2:-}"; shift 2 ;;
    --wifi-sin-tcpip) WIFI_NO_TCPIP=1; shift ;;
    --perfil-transporte) T_PERFIL="${2:-}"; shift 2 ;;
    -h|--help) sed -n '2,28p' "$0"; exit 0 ;;
    *) echo "Opción desconocida: $1" >&2; exit 2 ;;
  esac
done

command -v python3 >/dev/null 2>&1 || { echo "Se necesita python3 para leer config_sync.json y generar el manifiesto." >&2; exit 1; }
[ -f "$CONFIG" ] || { echo "No encuentro la configuración: $CONFIG" >&2; exit 1; }

TS_FILE="$(date +%Y%m%d_%H%M%S)_$$"   # $$ evita colisión si hay 2 ejecuciones en el mismo segundo
iso_ts() { local z; z="$(date +%z)"; printf '%s%s:%s' "$(date +%Y-%m-%dT%H:%M:%S)" "${z:0:3}" "${z:3:2}"; }
TS_ISO="$(iso_ts)"

find_tool() {
  local name="$1" p
  if p="$(command -v "$name" 2>/dev/null)"; then printf '%s' "$p"; return 0; fi
  for p in "$HOME/Library/Android/sdk/platform-tools/$name" "$HOME/Android/Sdk/platform-tools/$name" \
           "$HOME/platform-tools/$name" "/opt/platform-tools/$name" "/usr/lib/android-sdk/platform-tools/$name"; do
    [ -x "$p" ] && { printf '%s' "$p"; return 0; }
  done
  return 1
}
ADB_PATH="$(find_tool adb)" || { echo "adb no encontrado. Instalá Android SDK Platform-Tools (ver GUIA_VINCULACION.md)." >&2; exit 1; }

# ---------- leer config ----------
CFG_PARSED="$(python3 - "$CONFIG" <<'PY'
import json, sys
c = json.load(open(sys.argv[1], encoding="utf-8"))
def clean(s): return str(s).replace("\t", " ").replace("\n", " ")
print("DEST\t" + clean(c.get("destino_local", "AndroidUSB_Dispositivos")))
for o in c.get("origenes", []):
    print("SRC\t" + clean(o["categoria"]) + "\t" + clean(o["ruta"]))
print("MODO\t" + clean(c.get("modo_incremental", "tamano")))
print("WIFI\t" + clean(c.get("wifi_ip", "") or "") + "\t" + clean(c.get("wifi_puerto", 5555) or 5555) + "\t" + clean(c.get("perfil_transporte", "usb") or "usb"))
r = c.get("rclone", {}) or {}
print("RC\t" + ("1" if r.get("habilitado") else "0") + "\t" + clean(r.get("remoto", "")) + "\t" + clean(r.get("carpeta_remota", "AndroidUSB-Backups")))
PY
)" || { echo "config_sync.json inválido" >&2; exit 1; }

DEST_CFG="$(printf '%s\n' "$CFG_PARSED" | awk -F'\t' '$1=="DEST"{print $2; exit}')"
data_root() {
  if [ -n "${AUBO_DATA_DIR:-}" ]; then printf '%s' "$AUBO_DATA_DIR"
  elif [ "$(uname -s)" = "Darwin" ]; then printf '%s' "$HOME/Library/Application Support/AndroidUSBToolkit"
  else printf '%s' "${XDG_DATA_HOME:-$HOME/.local/share}/AndroidUSBToolkit"; fi
}
case "$DEST_CFG" in
  /*) DEST_ROOT="$DEST_CFG" ;;
  *)  DEST_ROOT="$(data_root)/$DEST_CFG" ;;   # BUG-12: nunca dentro de la carpeta del kit
esac
[ -n "$MODO" ] || MODO="$(printf '%s\n' "$CFG_PARSED" | awk -F'\t' '$1=="MODO"{print $2; exit}')"
case "$MODO" in tamano|tamano_mtime) ;; "") MODO="tamano" ;; *) echo "Modo incremental no válido: $MODO (tamano|tamano_mtime)" >&2; exit 1 ;; esac
RC_ENABLED="$(printf '%s\n' "$CFG_PARSED" | awk -F'\t' '$1=="RC"{print $2; exit}')"
RC_REMOTE="$(printf '%s\n' "$CFG_PARSED" | awk -F'\t' '$1=="RC"{print $3; exit}')"
RC_FOLDER="$(printf '%s\n' "$CFG_PARSED" | awk -F'\t' '$1=="RC"{print $4; exit}')"

CATS=(); SRCS=()
while IFS=$'\t' read -r kind a b; do
  [ "$kind" = "SRC" ] || continue
  CATS+=("$a"); SRCS+=("$b")
done <<< "$CFG_PARSED"
[ "${#CATS[@]}" -gt 0 ] || { echo "config_sync.json no tiene 'origenes'." >&2; exit 1; }

mkdir -p "$DEST_ROOT"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

sanitize() { printf '%s' "$1" | tr -c 'A-Za-z0-9._+-' '_' | sed 's/__*/_/g; s/^_//; s/_$//'; }
file_size() { stat -c '%s' "$1" 2>/dev/null || stat -f '%z' "$1" 2>/dev/null; }

# Plan incremental de una categoría (un solo proceso python por categoría):
# entrada = salida de 'find ... stat'; salida = registros NUL con campos \x1f: tamaño, mtime, ruta_movil, rel_local, accion
# - Windows no admite componentes que terminen en espacio o punto, ni < > : " | ? * ni de control, ni nombres reservados
#   (CON, PRN, AUX, NUL, COM1-9, LPT1-9): se reemplazan por '_' (misma regla que backup_sync.ps1).
# - BUG-06: si dos rutas acaban en el mismo nombre local (sin distinguir mayúsculas), se añade '~<sha256[:6]>' de la ruta
#   original a todas salvo a la primera no adaptada (orden ordinal): determinista y sin pisar copias.
# - BUG-05: modo tamano_mtime compara también la fecha (±2 s, tolerancia FAT/exFAT).
plan_cat() {  # $1=lista $2=origen $3=carpeta_local_categoria $4=modo
  python3 - "$1" "$2" "$3" "$4" <<'PYPLAN'
import hashlib, os, re, sys
lst, src, base, modo = sys.argv[1:5]
def part_safe(p):
    s = re.sub(r'[<>:"|?*\x00-\x1f]', "_", p)
    s = re.sub(r"[ .]+$", "_", s)
    if re.match(r"(?i)^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$", s):
        s = "_" + s
    return s or "_"
def suffix(rel_local, rel):
    h = hashlib.sha256(rel.encode("utf-8", "surrogateescape")).hexdigest()[:6]
    d, _, last = rel_local.rpartition("/")
    stem, dot, ext = last.rpartition(".")
    last = (stem + "~" + h + "." + ext) if dot and stem else (last + "~" + h)
    return (d + "/" + last) if d else last
rows = []
with open(lst, "rb") as f:
    for raw in f.read().decode("utf-8", "surrogateescape").split("\n"):
        line = raw.rstrip("\r")
        m = re.match(r"^(\d+)\|(\d+)\|(.*)$", line) if modo == "tamano_mtime" else re.match(r"^(\d+)\|(.*)$", line)
        if not m:
            continue
        size, mtime, rpath = (m.group(1), m.group(2), m.group(3)) if modo == "tamano_mtime" else (m.group(1), "0", m.group(2))
        rel = rpath[len(src) + 1:] if rpath.startswith(src + "/") else rpath
        rel_local = "/".join(part_safe(p) for p in rel.split("/") if p)
        rows.append([size, mtime, rpath, rel, rel_local])
groups = {}
for r in rows:
    groups.setdefault(r[4].lower(), []).append(r)
for g in groups.values():
    if len(g) < 2:
        continue
    g.sort(key=lambda r: r[3])
    keep = next((r for r in g if r[4] == "/".join(p for p in r[3].split("/") if p)), None)
    for r in g:
        if r is not keep:
            r[4] = suffix(r[4], r[3])
out = []
for size, mtime, rpath, rel, rel_local in rows:
    lp = os.path.join(base, *rel_local.split("/"))
    act = "copiar"
    if os.path.isfile(lp):
        st = os.stat(lp)
        same = st.st_size == int(size) and (modo == "tamano" or abs(int(st.st_mtime) - int(mtime)) <= 2)
        act = "omitir" if same else "actualizar"
    renamed = "1" if rel_local != "/".join(p for p in rel.split("/") if p) else "0"
    out.append("\x1f".join([size, mtime, rpath, rel, rel_local, act, renamed]))
sys.stdout.buffer.write(("\0".join(out) + ("\0" if out else "")).encode("utf-8", "surrogateescape"))
PYPLAN
}

PEND=()
add_pend() { PEND+=("$1"); }
IS_MOCK=0; "$ADB_PATH" version 2>/dev/null | grep -qi mock && IS_MOCK=1

# ---------- transporte (v3.1): usb | wireless ----------
# Validación estricta (sin inyección): IPv4 0-255 x4 o nombre de host RFC 1123 (sin '-' inicial); puerto 1-65535.
valid_host() {
  local h="$1"
  [ "${#h}" -ge 1 ] && [ "${#h}" -le 253 ] || return 1
  if [[ "$h" =~ ^[0-9.]+$ ]]; then
    [[ "$h" =~ ^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$ ]]; return
  fi
  [[ "$h" =~ ^[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*$ ]]
}
valid_port() { [[ "$1" =~ ^[0-9]{1,5}$ ]] && [ $((10#$1)) -ge 1 ] && [ $((10#$1)) -le 65535 ]; }
CFG_WIFI="$(printf '%s\n' "$CFG_PARSED" | awk -F'\t' '$1=="WIFI"{print $2 "\t" $3 "\t" $4; exit}')"
[ -n "$T_PERFIL" ] || T_PERFIL="$(printf '%s' "$CFG_WIFI" | cut -f3)"
[ -n "$T_PERFIL" ] || T_PERFIL="usb"
[ "$WIFI_FLAG" -eq 1 ] && T_PERFIL="wireless"
case "$T_PERFIL" in usb|wireless) ;; *) echo "perfil_transporte no válido: $T_PERFIL (usb|wireless)" >&2; exit 1 ;; esac
T_OBJ=""; T_CMDS=(); T_EXEC=0; T_CONN=0; T_RES=""; T_ERR=""
if [ "$T_PERFIL" = "wireless" ]; then
  [ -n "$WIFI_IP" ] || WIFI_IP="$(printf '%s' "$CFG_WIFI" | cut -f1)"
  [ -n "$WIFI_PORT" ] || WIFI_PORT="$(printf '%s' "$CFG_WIFI" | cut -f2)"
  [ -n "$WIFI_PORT" ] || WIFI_PORT="5555"
  [ -n "$WIFI_IP" ] || { echo "Perfil wireless sin IP: usá --wifi-ip o \"wifi_ip\" en config_sync.json" >&2; exit 1; }
  valid_host "$WIFI_IP" || { echo "IP/host WiFi no válido: se esperaba IPv4 o nombre de host" >&2; exit 1; }
  valid_port "$WIFI_PORT" || { echo "Puerto WiFi no válido (1-65535)" >&2; exit 1; }
  WIFI_PORT="$((10#$WIFI_PORT))"
  T_OBJ="$WIFI_IP:$WIFI_PORT"
  TCP_ARGS=(); [ -n "$ONLY_SERIAL" ] && TCP_ARGS=(-s "$ONLY_SERIAL"); TCP_ARGS+=(tcpip "$WIFI_PORT")
  [ "$WIFI_NO_TCPIP" -eq 1 ] || T_CMDS+=("adb ${TCP_ARGS[*]}")
  T_CMDS+=("adb connect $T_OBJ")
  if [ "$DRY_RUN" -eq 1 ]; then
    for c in "${T_CMDS[@]}"; do echo "(dry-run) WiFi: se ejecutaría: $c"; done
    T_RES="simulacion: no se ejecutó adb tcpip/connect"
    add_pend "WiFi ADB en simulación: no se conectó a $T_OBJ; solo se respalda si ya figura en 'adb devices'"
  else
    T_EXEC=1
    if [ "$WIFI_NO_TCPIP" -eq 0 ]; then
      echo "WiFi: adb ${TCP_ARGS[*]}"
      if ! out="$("$ADB_PATH" "${TCP_ARGS[@]}" 2>&1)"; then T_RES="adb tcpip falló (¿móvil sin USB o ya en modo TCP?): $(printf '%s' "$out" | tr '\r\n' '  ')"; fi
      [ "$IS_MOCK" -eq 1 ] || sleep 2
    fi
    for _try in 1 2 3; do
      echo "WiFi: adb connect $T_OBJ"
      out="$("$ADB_PATH" connect "$T_OBJ" 2>&1 | tr '\r\n' '  ')"
      if printf '%s' "$out" | grep -qi 'connected to'; then T_CONN=1; T_RES="$(printf '%s %s' "$T_RES" "$out" | sed 's/^ *//; s/ *$//')"; T_ERR=""; break; fi
      T_ERR="$(printf '%s' "$out" | sed 's/^ *//; s/ *$//')"
      [ "$IS_MOCK" -eq 1 ] || sleep 2
    done
    [ -n "$T_ERR" ] && { echo "WiFi AVISO: $T_ERR"; add_pend "WiFi ADB: $T_ERR"; }
  fi
  ONLY_SERIAL="$T_OBJ"   # respaldar solo el móvil por WiFi (evita duplicar el mismo móvil por USB)
fi

# ---------- dispositivos autorizados ----------
SERIALS=()
while IFS=$'\t ' read -r serial state _rest; do
  [ -z "$serial" ] && continue
  case "$serial" in "List") continue ;; esac
  if [ -n "$ONLY_SERIAL" ] && [ "$serial" != "$ONLY_SERIAL" ]; then continue; fi
  if [ "$state" = "device" ]; then SERIALS+=("$serial")
  else add_pend "Dispositivo $serial en estado '$state' (no se respalda)"; fi
done < <("$ADB_PATH" devices 2>/dev/null | tr -d '\r' | tail -n +2)
[ "${#SERIALS[@]}" -gt 0 ] || add_pend "Ningún dispositivo autorizado por ADB"

DEV_REPORTS=()   # archivos TSV por dispositivo
T_COPIED=0; T_SKIPPED=0; T_UPDATED=0; T_ERRORS=0; T_BYTES=0
STAT_FMT='%s|%n'; [ "$MODO" = "tamano_mtime" ] && STAT_FMT='%s|%Y|%n'

for serial in ${SERIALS[@]+"${SERIALS[@]}"}; do
  model="$("$ADB_PATH" -s "$serial" shell getprop ro.product.model 2>/dev/null | tr -d '\r\n')"
  [ -n "$model" ] || model="Android"
  dev_dir="$DEST_ROOT/$(sanitize "$model")_$(sanitize "$serial")"
  rep="$WORK/rep_$(sanitize "$serial").tsv"
  : > "$rep"
  echo "== Dispositivo $serial ($model) -> $dev_dir (modo incremental: $MODO)"

  for i in "${!CATS[@]}"; do
    cat="${CATS[$i]}"; src="${SRCS[$i]}"
    src="${src%/}"
    list="$WORK/list.txt"
    if ! "$ADB_PATH" -s "$serial" shell "find '$src' -type f -exec stat -c '$STAT_FMT' {} +" > "$list" 2> "$WORK/err.txt"; then
      msg="$(tr -d '\r\n' < "$WORK/err.txt")"
      echo "  [$cat] ERROR listando $src: $msg"
      printf 'ERR\t%s\t%s\t%s\n' "$cat" "$src" "no se pudo listar: $msg" >> "$rep"
      T_ERRORS=$((T_ERRORS+1))
      continue
    fi
    cat_dir="$dev_dir/$(sanitize "$cat")"
    n_copied=0; n_skipped=0; n_updated=0; n_err=0
    plan_cat "$list" "$src" "$cat_dir" "$MODO" > "$WORK/plan.bin"
    while IFS=$'\x1f' read -r -d '' rsize rmtime rpath rel rel_local action renamed; do
      if [ "$renamed" = "1" ]; then
        echo "  [$cat] AVISO nombre adaptado para Windows: $rel -> $rel_local"
        printf 'WARN\t%s\t%s\t%s\n' "$cat" "$rpath" "nombre no válido en Windows o repetido: copia local como $rel_local" >> "$rep"
      fi
      lpath="$cat_dir/$rel_local"
      if [ "$action" = "omitir" ]; then n_skipped=$((n_skipped+1)); continue; fi
      if [ "$DRY_RUN" -eq 1 ]; then
        echo "  [$cat] (dry-run) $action: $rel ($rsize bytes)"
        [ "$action" = "copiar" ] && n_copied=$((n_copied+1)) || n_updated=$((n_updated+1))
        continue
      fi
      mkdir -p "$(dirname "$lpath")"
      if "$ADB_PATH" -s "$serial" pull -a "$rpath" "$lpath" > /dev/null 2> "$WORK/perr.txt"; then
        got="$(file_size "$lpath")"
        if [ "$got" != "$rsize" ]; then
          printf 'WARN\t%s\t%s\t%s\n' "$cat" "$rpath" "tamaño distinto tras copiar (móvil=$rsize, local=$got)" >> "$rep"
        fi
        [ "$action" = "copiar" ] && n_copied=$((n_copied+1)) || n_updated=$((n_updated+1))
        T_BYTES=$((T_BYTES + rsize))
      else
        msg="$(tr -d '\r\n' < "$WORK/perr.txt")"
        printf 'ERR\t%s\t%s\t%s\n' "$cat" "$rpath" "fallo adb pull: $msg" >> "$rep"
        n_err=$((n_err+1))
        if [ "$action" = "copiar" ]; then rm -f "$lpath" 2>/dev/null; fi   # solo copia local incompleta; nunca el móvil
      fi
    done < "$WORK/plan.bin"
    printf 'CAT\t%s\t%s\t%d\t%d\t%d\t%d\n' "$cat" "$src" "$n_copied" "$n_skipped" "$n_updated" "$n_err" >> "$rep"
    T_COPIED=$((T_COPIED+n_copied)); T_SKIPPED=$((T_SKIPPED+n_skipped)); T_UPDATED=$((T_UPDATED+n_updated)); T_ERRORS=$((T_ERRORS+n_err))
    echo "  [$cat] copiados=$n_copied actualizados=$n_updated omitidos=$n_skipped errores=$n_err"
  done
  printf 'DEV\t%s\t%s\t%s\n' "$serial" "$model" "$dev_dir" >> "$rep"
  DEV_REPORTS+=("$rep")
done

# ---------- rclone (opcional) ----------
RC_STATUS="deshabilitado en config_sync.json"
RC_FAILED=0
if [ "$RC_ENABLED" = "1" ]; then
  if ! command -v rclone >/dev/null 2>&1; then
    RC_STATUS="PENDIENTE DE VERIFICACIÓN: rclone no instalado"
  elif [ -z "$RC_REMOTE" ] || [ "$RC_REMOTE" = "NOMBRE_REMOTO" ]; then
    RC_STATUS="PENDIENTE DE VERIFICACIÓN: falta nombre del remoto rclone en config_sync.json"
  elif ! rclone listremotes 2>/dev/null | grep -qx "${RC_REMOTE}:"; then
    RC_STATUS="PENDIENTE DE VERIFICACIÓN: el remoto '${RC_REMOTE}' no está configurado (rclone config)"
  elif [ "$DRY_RUN" -eq 1 ]; then
    RC_STATUS="dry-run: se ejecutaría rclone copy a ${RC_REMOTE}:${RC_FOLDER}"
  else
    if rclone copy "$DEST_ROOT" "${RC_REMOTE}:${RC_FOLDER}" --exclude 'manifest_*.json' > "$WORK/rc.log" 2>&1; then
      RC_STATUS="ok: rclone copy -> ${RC_REMOTE}:${RC_FOLDER}"
    else
      RC_STATUS="error rclone: $(tr '\n' ' ' < "$WORK/rc.log" | cut -c1-300)"
      RC_FAILED=1
    fi
  fi
fi
add_pend "Subida a Google Drive 'AndroidUSB-Backups' vía rclone: $RC_STATUS"
echo "rclone: $RC_STATUS"

# ---------- manifiesto ----------
# Escala LLP: E1 sin móvil · E2 adb simulado · E4 una ejecución con móvil real (E5/E6 solo con replicación sostenida)
EVID="E1"; if [ "${#SERIALS[@]}" -gt 0 ]; then if [ "$IS_MOCK" -eq 1 ]; then EVID="E2"; else EVID="E4"; fi; fi
MANIFEST="$DEST_ROOT/manifest_${TS_FILE}.json"
export AUBO_T_PERFIL="$T_PERFIL" AUBO_T_OBJ="$T_OBJ" AUBO_T_EXEC="$T_EXEC" AUBO_T_CONN="$T_CONN" AUBO_T_RES="$T_RES" AUBO_T_ERR="$T_ERR"
AUBO_T_CMDS="$(printf '%s\x1f' ${T_CMDS[@]+"${T_CMDS[@]}"})"; export AUBO_T_CMDS
python3 - "$MANIFEST" "$TS_ISO" "$EVID" "$DRY_RUN" "$RC_STATUS" "$DEST_ROOT" "$MODO" \
  "$T_COPIED" "$T_SKIPPED" "$T_UPDATED" "$T_ERRORS" "$T_BYTES" \
  ${PEND[@]+"${PEND[@]}"} -- ${DEV_REPORTS[@]+"${DEV_REPORTS[@]}"} <<'PY'
import json, os, sys
args = sys.argv[1:]
E = os.environ.get
transporte = {"perfil": E("AUBO_T_PERFIL", "usb"), "objetivo": E("AUBO_T_OBJ", ""),
              "comandos": [x for x in E("AUBO_T_CMDS", "").split("\x1f") if x], "ejecutado": E("AUBO_T_EXEC") == "1",
              "conectado": E("AUBO_T_CONN") == "1", "resultado": E("AUBO_T_RES", ""), "error": E("AUBO_T_ERR", "")}
(man, ts, evid, dry, rc, dest, modo, tc, ts_, tu, te, tb) = args[:12]
rest = args[12:]
sep = rest.index("--")
pend = rest[:sep]
reports = rest[sep+1:]
devs = []
for rp in reports:
    d = {"serial": "", "modelo": "", "destino": "", "categorias": [], "avisos": [], "errores": []}
    for line in open(rp, encoding="utf-8", errors="replace"):
        p = line.rstrip("\n").split("\t")
        if p[0] == "DEV":
            d["serial"], d["modelo"], d["destino"] = p[1], p[2], p[3]
        elif p[0] == "CAT":
            d["categorias"].append({"categoria": p[1], "origen": p[2], "copiados": int(p[3]),
                                    "omitidos_mismo_tamano": int(p[4]), "actualizados": int(p[5]), "errores": int(p[6])})
        elif p[0] == "ERR":
            d["errores"].append({"categoria": p[1], "ruta": p[2], "detalle": p[3]})
        elif p[0] == "WARN":
            d["avisos"].append({"categoria": p[1], "ruta": p[2], "detalle": p[3]})
    devs.append(d)
out = {
    "tipo": "usb-backup-manifest",
    "v": "3.1",
    "ts": ts,
    "autoria": "Autoría: Lázaro López Paz (con asistencia de IA)",
    "dry_run": dry == "1",
    "destino_local": dest,
    "modo_incremental": modo,
    "transporte": transporte,
    "dispositivos": devs,
    "totales": {"copiados": int(tc), "omitidos_mismo_tamano": int(ts_), "actualizados": int(tu),
                "errores": int(te), "bytes_copiados": int(tb)},
    "rclone": {"estado": rc},
    "borrado_en_movil": False,
    "evidencia": evid,
    "pendiente": pend,
}
with open(man, "w", encoding="utf-8") as f:
    json.dump(out, f, ensure_ascii=False, separators=(",", ":"))
    f.write("\n")
PY
echo "Manifiesto: $MANIFEST"
echo "Totales: copiados=$T_COPIED actualizados=$T_UPDATED omitidos=$T_SKIPPED errores=$T_ERRORS bytes=$T_BYTES"
# ---------- código de salida (BUG-07) ----------
if [ "${#SERIALS[@]}" -eq 0 ]; then exit 3; fi
if [ "$T_ERRORS" -gt 0 ]; then exit 2; fi
if [ "$RC_FAILED" -eq 1 ]; then exit 4; fi
exit 0
