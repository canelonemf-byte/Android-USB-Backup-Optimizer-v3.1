"""Integración opcional con adbtop (https://github.com/aabolfazl/adbtop, MIT) para diagnóstico avanzado (v3.1).

Solo se usan comandos sin interfaz y de lectura: 'adbtop devices' y 'adbtop snapshot -p <paquete>' (salida JSON según
su documentación). Nunca se lanza la interfaz interactiva (tiene acciones que cambian el móvil) ni 'adbtop agent install'.
Si adbtop no está en el PATH => disponible=false + sugerencia de instalación, sin fallar. dry_run => solo el plan.
Opciones exactas y uso por WiFi: PENDIENTE DE VERIFICACIÓN en hardware real.
"""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import re

SUGERENCIA = ("adbtop no está en el PATH (opcional). Instalación según su documentación: macOS 'brew install aabolfazl/tap/adbtop'; "
              "Linux/macOS script oficial de releases; 'cargo install adbtop'; Arch 'pacman -S adbtop'. Windows: PENDIENTE DE VERIFICACIÓN.")
_PKG = re.compile(r"[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+")


def informe(runner, serial: str = "", paquete: str = "", dry_run: bool = False, timeout: int = 30) -> dict:
    tool = runner.which("adbtop")
    r = {"disponible": bool(tool), "ruta": tool, "comandos": [], "ejecutado": False, "codigo": "", "salida": "", "error": "",
         "sugerencia": "" if tool else SUGERENCIA,
         "nota": "Herramienta externa opcional; opciones exactas y uso por WiFi PENDIENTE DE VERIFICACIÓN en hardware real."}
    argvs = [["devices"]]
    if paquete:
        if _PKG.fullmatch(paquete):
            argvs.append(["snapshot", "-p", paquete])
        else:
            r["error"] = "nombre de paquete no válido para adbtop snapshot"
    r["comandos"] = ["adbtop " + " ".join(a) for a in argvs]
    if not tool:
        return r
    if dry_run:
        r["salida"] = "simulacion: adbtop no se ejecutó"
        return r
    r["ejecutado"] = True
    codes, outs = [], []
    for a in argvs:
        x = runner.run([tool] + a, timeout=timeout, env={"ANDROID_SERIAL": serial} if serial else None)
        codes.append(str(x.code))
        outs.append((x.out + (" " + x.err if x.err else "")).strip()[:4000])
    r["codigo"], r["salida"] = ",".join(codes), "\n".join(outs)
    return r
