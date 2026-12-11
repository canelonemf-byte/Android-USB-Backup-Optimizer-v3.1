"""ADB por WiFi: validación estricta + 'adb tcpip <puerto>' y 'adb connect <ip>:<puerto>' (v3.1).

Bluetooth NO ofrece ADB nativo estándar: el método inalámbrico principal es WiFi ADB.
Seguridad: los argumentos van a adb como lista (sin shell); IP = IPv4 0-255 x4 o nombre de host RFC 1123 que empieza
por letra/dígito (no puede parecer una opción '-x'); puerto = solo dígitos 1-65535. dry_run=True solo devuelve el plan.
'adb tcpip' cambia el modo de adbd del móvil a TCP hasta reiniciar (no toca datos); 'adb usb' lo devuelve a USB.
Validación con hardware real: PENDIENTE DE VERIFICACIÓN.
"""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import re, time

PUERTO_DEFECTO = 5555
_IPV4 = re.compile(r"((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])")
_HOST = re.compile(r"[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?(\.[A-Za-z0-9]([A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*")


def validar_host(host) -> bool:
    if not isinstance(host, str) or not 1 <= len(host) <= 253:
        return False
    if re.fullmatch(r"[0-9.]+", host):
        return bool(_IPV4.fullmatch(host))
    return bool(_HOST.fullmatch(host))


def validar_puerto(puerto) -> bool:
    if isinstance(puerto, bool):
        return False
    s = str(puerto)
    return bool(re.fullmatch(r"[0-9]{1,5}", s)) and 1 <= int(s) <= 65535


def parse_objetivo(texto: str) -> tuple[str, int]:
    """'IP' o 'IP:PUERTO' -> (ip, puerto). ValueError si no es válido."""
    host, _, port = str(texto).partition(":")
    port = port or str(PUERTO_DEFECTO)
    if not validar_host(host) or not validar_puerto(port):
        raise ValueError("objetivo WiFi no válido (IPv4 o nombre de host, puerto 1-65535)")
    return host, int(port)


def plan_wifi(ip, puerto=PUERTO_DEFECTO, serial_usb: str = "", tcpip: bool = True) -> dict:
    if not validar_host(ip):
        raise ValueError("IP/host WiFi no válido (IPv4 o nombre de host RFC 1123)")
    if not validar_puerto(puerto):
        raise ValueError("puerto WiFi no válido (1-65535)")
    p = str(int(str(puerto)))
    obj = "%s:%s" % (ip, p)
    tcp = (["-s", serial_usb] if serial_usb else []) + ["tcpip", p]
    argvs = ([tcp] if tcpip else []) + [["connect", obj]]
    return {"objetivo": obj, "argv": argvs, "comandos": ["adb " + " ".join(a) for a in argvs]}


def conectar_wifi(runner, adb: str, ip, puerto=PUERTO_DEFECTO, serial_usb: str = "", dry_run: bool = False,
                  tcpip: bool = True, intentos: int = 3, espera_s: float = 2.0) -> dict:
    """Devuelve LLP: perfil, objetivo, comandos, ejecutado, conectado, resultado, error. Nunca null."""
    r = {"perfil": "wireless", "objetivo": "", "comandos": [], "ejecutado": False, "conectado": False, "resultado": "", "error": ""}
    try:
        pl = plan_wifi(ip, puerto, serial_usb, tcpip)
    except ValueError as e:
        r["error"] = str(e)
        return r
    r["objetivo"], r["comandos"] = pl["objetivo"], pl["comandos"]
    if dry_run:
        r["resultado"] = "simulacion: no se ejecutó adb tcpip/connect"
        return r
    if not adb:
        r["error"] = "adb no encontrado"
        return r
    r["ejecutado"] = True
    if tcpip:
        t = runner.run([adb] + pl["argv"][0])
        if t.code != 0:
            r["resultado"] = "adb tcpip falló (¿móvil sin USB o ya en modo TCP?): " + " ".join((t.err + " " + t.out).split())
        time.sleep(espera_s)
    for _ in range(max(1, intentos)):
        c = runner.run([adb, "connect", pl["objetivo"]])
        txt = " ".join((c.out + " " + c.err).split())
        if re.search(r"(?i)connected to", txt):
            r["conectado"], r["error"] = True, ""
            r["resultado"] = (r["resultado"] + " " + txt).strip()
            break
        r["error"] = txt or "adb connect falló"
        time.sleep(espera_s)
    return r
