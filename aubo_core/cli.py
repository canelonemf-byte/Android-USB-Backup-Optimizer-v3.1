"""aubo - CLI multiplataforma (kit v3.0). Salida LLP JSON compacto. Por defecto SIMULACIÓN.

Uso:
  python -m aubo_core.cli dispositivos
  python -m aubo_core.cli info --id SERIAL_O_UDID
  python -m aubo_core.cli plan-backup --id SERIAL --origen /sdcard/DCIM --destino ./copias [--modo tamano|tamano_mtime] [--confirmar]
  python -m aubo_core.cli respaldo-ios --id UDID --destino ./ios [--confirmar]
  python -m aubo_core.cli perfiles | protegido --paquete PKG --perfil ID | programar --so linux|macos|windows
  v3.1:
  python -m aubo_core.cli wifi-connect --ip IP [--puerto 5555] [--serial USB] [--sin-tcpip] [--confirmar]
  python -m aubo_core.cli dispositivos|info|plan-backup|diag ... [--wifi IP[:PUERTO]] [--transporte|--profile usb|wireless] [--config config_sync.json] [--dry-run]
  python -m aubo_core.cli diag --id SERIAL [--adbtop] [--adbtop-paquete com.app] [--dry-run]
  python -m aubo_core.cli bt-detect [--so linux|macos|windows] [--mostrar-direcciones]
  python -m aubo_core.cli monitor [--once | --ciclos N] [--intervalo S] [--fuentes adb,ios,usb] [--sin-pyudev]
Bluetooth NO tiene ADB nativo estándar: el método inalámbrico principal es WiFi ADB (adb tcpip + adb connect).
'wifi-connect' es SIMULACIÓN salvo --confirmar; en plan-backup la conexión WiFi solo se ejecuta con --confirmar;
en dispositivos/info/diag (lectura) se ejecuta salvo --dry-run.
"""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import argparse, json, os, platform, sys
from . import __version__, llp, oem, scheduler, incremental, wifi, bluetooth_detect, usb_monitor, adbtop
from .runner import Runner
from .paths import safe_device_dir
from .adapters.android_adb import AndroidAdbAdapter
from .adapters.ios_imobile import IosIMobileAdapter
from .adapters.base import NotSupported


def host_os() -> str:
    s = platform.system().lower()
    return {"darwin": "macos", "windows": "windows"}.get(s, "linux")


def emit(obj: dict, clase: str = "simulacion", evidencia: str = "E2") -> None:
    base = {"tipo": "aubo-cli", "v": __version__, "host_so": host_os(), "clase": clase, "evidencia": evidencia,
            "autoria": "Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA"}
    base.update(obj)
    print(llp.dumps(llp.denull(base)))


KIT_DIR = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def add_transport(p):
    p.add_argument("--wifi", default="", metavar="IP[:PUERTO]", help="conectar por WiFi ADB (adb tcpip + adb connect)")
    p.add_argument("--transporte", "--profile", dest="transporte", default="", choices=["", "usb", "wireless"])
    p.add_argument("--config", default="", help="config_sync.json con wifi_ip / wifi_puerto / perfil_transporte")
    p.add_argument("--dry-run", action="store_true", help="WiFi: solo informar los comandos previstos")


def resolve_wifi(a) -> tuple[str, str, int]:
    """-> (perfil, ip, puerto). Lee la config si hace falta. ValueError si los datos no son válidos."""
    cfg = {}
    path = a.config or os.path.join(KIT_DIR, "config_sync.json")
    if os.path.isfile(path):
        try:
            with open(path, encoding="utf-8-sig") as f:
                cfg = json.load(f)
        except ValueError:
            cfg = {}
    perfil = "wireless" if a.wifi else (a.transporte or str(cfg.get("perfil_transporte", "usb") or "usb"))
    if perfil not in ("usb", "wireless"):
        raise ValueError("perfil_transporte no válido (usb|wireless)")
    if perfil == "usb":
        return perfil, "", 0
    if a.wifi:
        ip, port = wifi.parse_objetivo(a.wifi)
    else:
        ip, port = str(cfg.get("wifi_ip", "") or ""), cfg.get("wifi_puerto", wifi.PUERTO_DEFECTO) or wifi.PUERTO_DEFECTO
        if not ip:
            raise ValueError("perfil wireless sin IP: usá --wifi IP o wifi_ip en config_sync.json")
        ip, port = wifi.parse_objetivo("%s:%s" % (ip, port))
    return perfil, ip, port


def apply_transport(a, andr, dry: bool) -> dict:
    perfil, ip, port = resolve_wifi(a)
    if perfil == "usb":
        return {"perfil": "usb", "objetivo": "", "comandos": [], "ejecutado": False, "conectado": False, "resultado": "", "error": ""}
    serial_usb = getattr(a, "id", "") if getattr(a, "id", "") and ":" not in getattr(a, "id", "") else ""
    t = andr.conectar_wifi(ip, port, serial_usb, dry_run=dry)
    if getattr(a, "id", None) is not None:
        a.id = t["objetivo"]  # trabajar con el móvil por WiFi
    return t


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="aubo", formatter_class=argparse.RawDescriptionHelpFormatter,
                                 description="Android USB Backup Optimizer v3.1 · núcleo multiplataforma (LLP JSON compacto).",
                                 epilog="Inalámbrico: Bluetooth NO tiene ADB nativo estándar; el método inalámbrico principal es WiFi ADB\n"
                                        "(wifi-connect / --wifi IP[:PUERTO]: adb tcpip PUERTO + adb connect IP:PUERTO). bt-detect solo lista\n"
                                        "dispositivos emparejados (solo lectura, sin transferir datos). Hardware real: PENDIENTE DE VERIFICACIÓN.")
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("dispositivos", help="Android (adb) + iOS, solo lectura"); add_transport(p)
    p = sub.add_parser("info", help="información de un dispositivo"); p.add_argument("--id", default=""); add_transport(p)
    p = sub.add_parser("plan-backup", help="plan de respaldo incremental (simulación sin --confirmar)"); p.add_argument("--id", default=""); p.add_argument("--origen", required=True)
    p.add_argument("--destino", required=True); p.add_argument("--modo", default="tamano_mtime", choices=["tamano", "tamano_mtime"])
    p.add_argument("--confirmar", action="store_true"); add_transport(p)
    p = sub.add_parser("diag", help="diagnóstico de solo lectura (+ adbtop opcional)"); p.add_argument("--id", default=""); p.add_argument("--adbtop", action="store_true")
    p.add_argument("--adbtop-paquete", default=""); add_transport(p)
    p = sub.add_parser("wifi-connect", help="WiFi ADB: adb tcpip + adb connect (simulación sin --confirmar)"); p.add_argument("--ip", required=True); p.add_argument("--puerto", default=str(wifi.PUERTO_DEFECTO))
    p.add_argument("--serial", default=""); p.add_argument("--sin-tcpip", action="store_true"); p.add_argument("--confirmar", action="store_true")
    p = sub.add_parser("bt-detect", help="Bluetooth: lista emparejados, solo lectura (sin ADB por Bluetooth)"); p.add_argument("--so", default="", choices=["", "linux", "macos", "windows"])
    p.add_argument("--mostrar-direcciones", action="store_true")
    p = sub.add_parser("monitor", help="USBMonitor: eventos connect/disconnect (sondeo; pyudev opcional)"); p.add_argument("--once", action="store_true"); p.add_argument("--ciclos", "--cycles", dest="ciclos", type=int, default=0)
    p.add_argument("--intervalo", "--interval", dest="intervalo", type=float, default=2.0)
    p.add_argument("--fuentes", default="adb,ios,usb"); p.add_argument("--sin-pyudev", action="store_true")
    p = sub.add_parser("respaldo-ios", help="respaldo iOS con idevicebackup2 (simulación sin --confirmar)"); p.add_argument("--id", required=True); p.add_argument("--destino", required=True); p.add_argument("--confirmar", action="store_true")
    sub.add_parser("perfiles", help="perfiles OEM y NO TOCAR")
    p = sub.add_parser("protegido", help="¿un paquete está en NO TOCAR?"); p.add_argument("--paquete", required=True); p.add_argument("--perfil", default="generic_android")
    p = sub.add_parser("programar", help="plan de tarea programada (no instala nada)"); p.add_argument("--so", default=host_os(), choices=["linux", "macos", "windows"]); p.add_argument("--hora", default="09:00")
    a = ap.parse_args(argv)
    r = Runner()
    andr, ios = AndroidAdbAdapter(r), IosIMobileAdapter(r)
    try:
        if a.cmd == "wifi-connect":
            if not andr.adb:
                emit({"error": "adb no encontrado", "codigo": 1}, "lectura", "E0"); return 1
            if not wifi.validar_host(a.ip) or not wifi.validar_puerto(a.puerto):
                emit({"error": "IP/host o puerto WiFi no válido (IPv4 o nombre de host; puerto 1-65535)", "codigo": 2}); return 2
            t = andr.conectar_wifi(a.ip, int(a.puerto), a.serial, dry_run=not a.confirmar, tcpip=not a.sin_tcpip)
            mock = andr.es_mock()
            emit({"transporte": t, "nota": bluetooth_detect.NOTA_ADB}, "real" if a.confirmar else "simulacion",
                 "E2" if (mock or not a.confirmar) else ("E4" if t["conectado"] else "E1"))
            return 0 if (t["conectado"] or not a.confirmar) else 3
        if a.cmd == "bt-detect":
            emit(bluetooth_detect.detectar(r, a.so, a.mostrar_direcciones), "lectura", "E2")
            return 0
        if a.cmd == "monitor":
            mon = usb_monitor.USBMonitor(r, [x.strip() for x in a.fuentes.split(",") if x.strip()], a.intervalo, usar_pyudev=not a.sin_pyudev)
            ciclos = 1 if a.once else max(0, a.ciclos)
            ev_mock = "E2" if andr.es_mock() else ""
            n = [0]
            def out(e):
                n[0] += 1
                emit(dict(e, tipo="aubo-monitor-evento"), "lectura", ev_mock or "E4")
            try:
                mon.run(ciclos, out)
            except KeyboardInterrupt:
                pass
            emit({"tipo": "aubo-monitor-resumen", "backend": mon.backend, "fuentes": list(mon.fuentes), "ciclos": ciclos, "eventos": n[0],
                  "solo_lectura": True}, "lectura", ev_mock or ("E4" if n[0] else "E1"))
            return 0
        transporte = {"perfil": "usb", "objetivo": "", "comandos": [], "ejecutado": False, "conectado": False, "resultado": "", "error": ""}
        if a.cmd in ("dispositivos", "info", "plan-backup", "diag"):
            dry = a.dry_run or (a.cmd == "plan-backup" and not a.confirmar)
            transporte = apply_transport(a, andr, dry)
            if transporte["error"] and not transporte["objetivo"]:
                raise ValueError(transporte["error"])
            if a.cmd != "dispositivos" and not a.id:
                raise ValueError("falta --id (o --wifi IP)")
            if transporte["perfil"] == "wireless" and a.cmd in ("info", "plan-backup"):
                if {d.id: d.estado for d in andr.listar_dispositivos()}.get(a.id) != "listo":
                    emit({"transporte": transporte, "pendiente": ["WiFi ADB: %s no figura como autorizado en 'adb devices' (%s)" % (
                        a.id, "simulación: no se conectó" if dry else (transporte["error"] or "sin conexión"))]}, "simulacion" if dry else "lectura", "E1")
                    return 3
        if a.cmd == "dispositivos":
            devs = andr.listar_dispositivos() + ios.listar_dispositivos()
            emit({"herramientas": {"adb": andr.adb, "ios_backend": ios.backend}, "transporte": transporte, "dispositivos": [d.to_llp() for d in devs],
                  "pendiente": [] if devs else ["Ningún dispositivo detectado: PENDIENTE DE VERIFICACIÓN con hardware real"]}, "lectura")
            return 0 if devs else 3
        if a.cmd == "info":
            ad = andr if any(d.id == a.id for d in andr.listar_dispositivos()) else ios
            emit({"transporte": transporte, "info": ad.info(a.id), "capacidades": ad.capacidades(a.id)}, "lectura")
            return 0
        if a.cmd == "diag":
            presentes = {d.id: d.estado for d in andr.listar_dispositivos()}
            if presentes.get(a.id) != "listo":
                emit({"transporte": transporte, "error": "dispositivo %s no conectado o no autorizado" % a.id, "codigo": 3,
                      "adbtop": adbtop.informe(r, a.id, a.adbtop_paquete, dry_run=True) if a.adbtop else {"solicitado": False}}, "lectura", "E1")
                return 3
            d = {"transporte": transporte, "info": andr.info(a.id), "capacidades": andr.capacidades(a.id), "solo_lectura": True,
                 "adbtop": dict(adbtop.informe(r, a.id, a.adbtop_paquete, dry_run=a.dry_run), solicitado=True) if a.adbtop else {"solicitado": False}}
            emit(d, "lectura", "E2" if andr.es_mock() else "E4")
            return 0
        if a.cmd == "plan-backup":
            info = andr.info(a.id)
            dest = os.path.join(a.destino, safe_device_dir(info["modelo"] or "Android", a.id), os.path.basename(a.origen.rstrip("/")) or "raiz")
            pl = incremental.plan(andr.listar_archivos(a.id, a.origen), a.origen, dest, a.modo, "windows")
            res = incremental.ejecutar(andr, a.id, pl, a.confirmar)
            emit({"transporte": transporte, "perfil": info["perfil"], "plan": {"modo": pl["modo"], "totales": pl["totales"], "colisiones": pl["colisiones"],
                  "acciones": [{k: x[k] for k in ("rel_local", "accion", "bytes", "renombrado")} for x in pl["acciones"]]},
                  "resultado": res, "borrado_en_movil": False}, "real" if a.confirmar else "simulacion")
            return 0 if not res["errores"] else 2
        if a.cmd == "respaldo-ios":
            emit({"respaldo": ios.respaldo_completo(a.id, a.destino, a.confirmar)}, "real" if a.confirmar else "simulacion")
            return 0
        if a.cmd == "perfiles":
            emit({"perfiles": [x["id"] for x in oem.load_profiles()["perfiles"]]})
            return 0
        if a.cmd == "protegido":
            emit({"paquete": a.paquete, "perfil": a.perfil, "protegido": oem.is_protected(a.paquete, a.perfil)})
            return 0
        if a.cmd == "programar":
            emit({"tarea": scheduler.render(a.so, ["python3", "-m", "aubo_core.cli", "plan-backup", "--id", "<SERIAL>", "--origen", "/sdcard/DCIM",
                                                     "--destino", "<DESTINO>", "--confirmar"], a.hora), "nota": "Solo se genera; no se instala nada."})
            return 0
    except NotSupported as e:
        emit({"error": str(e), "codigo": 4}); return 4
    except (IOError, ValueError, RuntimeError) as e:
        emit({"error": str(e), "codigo": 2}); return 2
    return 1


if __name__ == "__main__":
    sys.exit(main())
