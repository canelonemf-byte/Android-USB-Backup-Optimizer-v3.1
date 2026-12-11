"""Saneado de nombres portable (Windows/Linux/macOS) SIN colisiones.

Misma regla que backup_sync.sh / backup_sync.ps1 / adb-rclone-sync.ps1 (v3.0):
1. Cada componente: < > : " | ? * y control -> '_'; espacios/puntos finales -> '_'; nombres reservados -> '_' delante.
2. Si dos rutas acaban en el mismo nombre local (sin distinguir mayúsculas), se añade '~<sha256(ruta original)[:6]>'
   a todas salvo a la primera NO adaptada (orden ordinal). Determinista: la misma entrada da siempre el mismo nombre.
"""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import hashlib, re

_WIN_BAD = re.compile(r'[<>:"|?*\x00-\x1f]')
_WIN_RESERVED = re.compile(r"(?i)^(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\..*)?$")


def safe_component(name: str, target: str = "windows") -> str:
    if target == "posix":
        return name.replace("/", "_").replace("\x00", "_") or "_"
    s = _WIN_BAD.sub("_", name)
    s = re.sub(r"[ .]+$", "_", s)
    if _WIN_RESERVED.match(s):
        s = "_" + s
    return s or "_"


def safe_relpath(rel: str, target: str = "windows") -> str:
    return "/".join(safe_component(p, target) for p in rel.split("/") if p)


def hash_suffix(rel_local: str, rel_original: str) -> str:
    h = hashlib.sha256(rel_original.encode("utf-8", "surrogateescape")).hexdigest()[:6]
    d, _, last = rel_local.rpartition("/")
    stem, dot, ext = last.rpartition(".")
    last = (stem + "~" + h + "." + ext) if dot and stem else (last + "~" + h)
    return (d + "/" + last) if d else last


def resolve_collisions(rels: list[str], target: str = "windows") -> dict:
    """{ruta_original: ruta_local} sin colisiones (ver docstring del módulo)."""
    local = {r: safe_relpath(r, target) for r in rels}
    norm = lambda r: "/".join(p for p in r.split("/") if p)
    groups = {}
    for r in rels:
        key = local[r].lower() if target == "windows" else local[r]
        groups.setdefault(key, []).append(r)
    for g in groups.values():
        if len(g) < 2:
            continue
        g = sorted(g)
        keep = next((r for r in g if local[r] == norm(r)), None)
        for r in g:
            if r != keep:
                local[r] = hash_suffix(local[r], r)
    return local


def safe_device_dir(model: str, serial_alias: str) -> str:
    clean = lambda x: re.sub(r"_+", "_", re.sub(r"[^A-Za-z0-9._+-]", "_", x)).strip("_") or "x"
    return clean(model) + "_" + clean(serial_alias)
