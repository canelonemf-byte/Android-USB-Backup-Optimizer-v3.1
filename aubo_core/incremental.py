"""Plan de copia incremental (tamaño o tamaño+mtime ±2 s) con nombres sin colisiones (misma regla que los scripts del kit)."""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import os
from .paths import resolve_collisions


def plan(remote_files, raiz_remota: str, destino_local: str, modo: str = "tamano_mtime", target: str = "windows") -> dict:
    acciones, colisiones = [], []
    base = raiz_remota.rstrip("/")
    rels = {}
    for rf in remote_files:
        rels[rf.ruta] = rf.ruta[len(base) + 1:] if rf.ruta.startswith(base + "/") else rf.ruta.lstrip("/")
    mapping = resolve_collisions(list(rels.values()), target)
    from .paths import safe_relpath
    por_local = {}
    for r in rels.values():
        por_local.setdefault(safe_relpath(r, target).lower(), []).append(r)
    for g in por_local.values():
        if len(g) > 1:
            colisiones.append({"rutas": sorted(g), "locales": [mapping[x] for x in sorted(g)]})
    for rf in remote_files:
        rel = rels[rf.ruta]
        rel_local = mapping[rel]
        lp = os.path.join(destino_local, *rel_local.split("/"))
        accion = "copiar"
        if os.path.isfile(lp):
            st = os.stat(lp)
            same = st.st_size == rf.bytes and (modo == "tamano" or rf.mtime == 0 or abs(int(st.st_mtime) - int(rf.mtime)) <= 2)
            accion = "omitir" if same else "actualizar"
        acciones.append({"remoto": rf.ruta, "local": lp, "rel_local": rel_local,
                         "renombrado": rel_local != "/".join(p for p in rel.split("/") if p),
                         "bytes": rf.bytes, "mtime": rf.mtime, "accion": accion})
    tot = {a: sum(1 for x in acciones if x["accion"] == a) for a in ("copiar", "actualizar", "omitir")}
    return {"modo": modo, "acciones": acciones, "totales": tot, "colisiones": colisiones}


def ejecutar(adapter, dev_id: str, p: dict, confirmar: bool) -> dict:
    """Sin confirmar => simulación (0 escrituras). Nunca escribe en el móvil."""
    hechos, errores = 0, []
    if not confirmar:
        return {"modo": "simulacion", "copiados": 0, "errores": []}
    for a in p["acciones"]:
        if a["accion"] == "omitir":
            continue
        if adapter.copiar(dev_id, a["remoto"], a["local"]):
            if a["mtime"]:
                os.utime(a["local"], (a["mtime"], a["mtime"]))
            hechos += 1
        else:
            errores.append(a["remoto"])
    return {"modo": "real", "copiados": hechos, "errores": errores}
