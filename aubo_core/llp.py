"""Validación LLP JSON compacto: claves snake_case, sin null."""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import json, re

_SNAKE = re.compile(r"^[a-z0-9]+(_[a-z0-9]+)*$")
EVIDENCE = ("E0", "E1", "E2", "E3", "E3_software", "E4", "E5", "E6")


def problems(obj, path="$"):
    out = []
    if obj is None:
        out.append(path + ": null")
    elif isinstance(obj, dict):
        for k, v in obj.items():
            if not _SNAKE.match(str(k)):
                out.append(path + "." + str(k) + ": clave no snake_case")
            out += problems(v, path + "." + str(k))
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            out += problems(v, "%s[%d]" % (path, i))
    return out


def denull(obj):
    """Sustituye None por "" (escalares) de forma recursiva."""
    if obj is None:
        return ""
    if isinstance(obj, dict):
        return {k: denull(v) for k, v in obj.items()}
    if isinstance(obj, list):
        return [denull(v) for v in obj]
    return obj


def dumps(obj) -> str:
    p = problems(obj)
    if p:
        raise ValueError("LLP inválido: " + "; ".join(p[:5]))
    return json.dumps(obj, ensure_ascii=False, separators=(",", ":"))
