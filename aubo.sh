#!/usr/bin/env bash
# aubo.sh - Envoltorio Linux/macOS del núcleo multiplataforma aubo_core (Python 3.10+, solo stdlib).
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
# Por defecto SIMULACIÓN; las copias reales exigen --confirmar. Ejemplos:
#   ./aubo.sh dispositivos
#   ./aubo.sh plan-backup --id SERIAL --origen /sdcard/DCIM --destino ~/copias [--modo tamano_mtime] [--confirmar]
set -u
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PY="$(command -v python3 || command -v python || true)"
[ -n "$PY" ] || { echo "Se necesita Python 3.10+ para aubo_core." >&2; exit 1; }
# Sin cambiar de carpeta: las rutas relativas del usuario se resuelven donde se ejecuta (nunca dentro del kit)
PYTHONPATH="$SCRIPT_DIR${PYTHONPATH:+:$PYTHONPATH}" exec "$PY" -m aubo_core.cli "$@"
