"""Detección de OEM/ROM y reglas NO TOCAR por perfil (datos en profiles/oem_profiles.json)."""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import json, os

PROFILES_PATH = os.path.join(os.path.dirname(__file__), "profiles", "oem_profiles.json")


def load_profiles(path: str = PROFILES_PATH) -> dict:
    with open(path, encoding="utf-8") as f:
        return json.load(f)


def _rule(rule: dict, props: dict) -> bool:
    v = str(props.get(rule.get("prop", ""), "")).strip()
    if rule.get("no_vacio"):
        return v != ""
    if "igual_ci" in rule:
        return v.lower() == str(rule["igual_ci"]).lower()
    return False


def detect_profile(props: dict, data: dict | None = None) -> dict:
    data = data or load_profiles()
    for p in sorted(data["perfiles"], key=lambda x: x["prioridad"]):
        d = p["detectar"]
        if d.get("siempre") or any(_rule(r, props) for r in d.get("cualquiera", [])):
            return {"perfil": p["id"], "fabricante": props.get("ro.product.manufacturer", ""),
                    "modelo": props.get("ro.product.model", ""), "android": props.get("ro.build.version.release", ""),
                    "rom": {k.replace(".", "_"): props.get(k, "") for k in p["rom_props"]},
                    "metodo_debloat": p["metodo_debloat"], "notas": p["notas"]}
    raise RuntimeError("sin perfil")


def is_protected(pkg: str, profile_id: str, data: dict | None = None) -> bool:
    """True si el paquete NO se puede tocar. Coincidencias por segmento (no subcadena: evita el falso positivo '*rro*')."""
    data = data or load_profiles()
    p = (pkg or "").strip().lower()
    if not p:
        return True
    c = data["no_tocar_comun"]
    extra = next((x["no_tocar_extra"] for x in data["perfiles"] if x["id"] == profile_id), [])
    if p in c["exactos"] or p in [e.lower() for e in extra]:
        return True
    if any(p.startswith(x) for x in c["prefijos"]) or any(p.endswith(x) for x in c["sufijos"]):
        return True
    return any(seg in c["segmentos"] for seg in p.split("."))
