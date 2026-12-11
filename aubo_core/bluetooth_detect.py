"""Detección de SOLO LECTURA de dispositivos Bluetooth emparejados (v3.1). Cero transferencia de datos.

IMPORTANTE: Bluetooth NO ofrece ADB nativo estándar (adb usa USB o TCP/IP). Para trabajar sin cable usá WiFi ADB
(aubo wifi-connect). Esta detección solo informa qué móviles están emparejados con el PC; no se conecta ni copia nada.

Fuentes (comandos fijos, sin argumentos del usuario):
- Linux:   bluetoothctl devices Paired   (BlueZ 5.65+; si no, 'bluetoothctl paired-devices')
- macOS:   system_profiler SPBluetoothDataType -json
- Windows: powershell -NoProfile -Command "Get-PnpDevice -Class Bluetooth | ..." (aproximado: incluye adaptador/servicios)
Por privacidad, las direcciones MAC se enmascaran salvo mostrar_direcciones=True.
Evidencia: lógica probada solo con salidas simuladas (E2); en hardware real PENDIENTE DE VERIFICACIÓN.
"""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import json, platform, re

NOTA_ADB = "Bluetooth no tiene ADB nativo estándar: usá WiFi ADB (aubo wifi-connect) como método inalámbrico principal."
_MAC = re.compile(r"([0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}")
WIN_CMD = ("Get-PnpDevice -Class Bluetooth -ErrorAction SilentlyContinue | "
           "Select-Object FriendlyName,InstanceId,Status | ConvertTo-Json -Compress")


def host_so() -> str:
    s = platform.system().lower()
    return {"darwin": "macos", "windows": "windows"}.get(s, "linux")


def mask_mac(mac: str, mostrar: bool = False) -> str:
    mac = mac.upper().replace("-", ":")
    return mac if mostrar else "XX:XX:XX:XX:" + mac[-5:]


def parse_bluetoothctl(out: str, mostrar: bool = False) -> list[dict]:
    devs = []
    for line in out.splitlines():
        m = re.match(r"^\s*Device\s+(([0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2})\s*(.*)$", line)
        if m:
            devs.append({"nombre": m.group(3).strip(), "direccion": mask_mac(m.group(1), mostrar), "emparejado": "si", "conectado": "", "fuente": "bluetoothctl"})
    return devs


def parse_system_profiler(out: str, mostrar: bool = False) -> list[dict]:
    data = json.loads(out or "{}")
    devs = []
    for ctrl in data.get("SPBluetoothDataType", []) or []:
        for key, conectado in (("device_connected", "si"), ("device_not_connected", "no"), ("devices_list", "")):
            for item in ctrl.get(key, []) or []:
                for name, props in (item.items() if isinstance(item, dict) else []):
                    props = props if isinstance(props, dict) else {}
                    mac = str(props.get("device_address", "") or "")
                    devs.append({"nombre": str(name), "direccion": mask_mac(mac, mostrar) if _MAC.fullmatch(mac) else "",
                                 "emparejado": "si", "conectado": conectado, "fuente": "system_profiler"})
    return devs


def parse_pnp(out: str, mostrar: bool = False) -> list[dict]:
    data = json.loads(out) if out.strip() else []
    data = data if isinstance(data, list) else [data]
    devs = []
    for d in data:
        iid = str(d.get("InstanceId", "") or "")
        if not iid.upper().startswith(("BTHENUM\\", "BTHLE\\", "BTHLEDEVICE\\")):
            continue  # adaptador USB/radio y servicios genéricos fuera
        m = re.search(r"([0-9A-Fa-f]{12})", iid.split("\\")[-1] if "\\" in iid else iid)
        mac = ":".join(m.group(1)[i:i + 2] for i in range(0, 12, 2)) if m else ""
        devs.append({"nombre": str(d.get("FriendlyName", "") or ""), "direccion": mask_mac(mac, mostrar) if mac else "",
                     "emparejado": "probable", "conectado": "si" if str(d.get("Status", "")) == "OK" else "no", "fuente": "Get-PnpDevice"})
    return devs


def detectar(runner, so: str = "", mostrar_direcciones: bool = False) -> dict:
    so = so or host_so()
    res = {"tipo": "aubo-bluetooth", "so": so, "solo_lectura": True, "transferencia_datos": False, "disponible": False,
           "herramienta": "", "comando": "", "dispositivos": [], "evidencia": "E2",
           "validacion_hardware": "PENDIENTE DE VERIFICACIÓN", "nota": NOTA_ADB, "pendiente": []}
    try:
        if so == "linux":
            tool = runner.which("bluetoothctl")
            if tool:
                res.update(herramienta=tool, comando="bluetoothctl devices Paired")
                r = runner.run([tool, "devices", "Paired"], timeout=15)
                if r.code != 0 or "Invalid" in r.out + r.err:
                    res["comando"] = "bluetoothctl paired-devices"
                    r = runner.run([tool, "paired-devices"], timeout=15)
                if r.code == 0:
                    res["disponible"], res["dispositivos"] = True, parse_bluetoothctl(r.out, mostrar_direcciones)
                else:
                    res["pendiente"].append("bluetoothctl sin adaptador o servicio bluetooth parado: " + " ".join(r.err.split())[:200])
        elif so == "macos":
            tool = runner.which("system_profiler")
            if tool:
                res.update(herramienta=tool, comando="system_profiler SPBluetoothDataType -json")
                r = runner.run([tool, "SPBluetoothDataType", "-json"], timeout=30)
                if r.code == 0:
                    res["disponible"], res["dispositivos"] = True, parse_system_profiler(r.out, mostrar_direcciones)
        elif so == "windows":
            tool = runner.which("powershell") or runner.which("pwsh")
            if tool:
                res.update(herramienta=tool, comando="Get-PnpDevice -Class Bluetooth")
                r = runner.run([tool, "-NoProfile", "-NonInteractive", "-Command", WIN_CMD], timeout=30)
                if r.code == 0:
                    res["disponible"], res["dispositivos"] = True, parse_pnp(r.out, mostrar_direcciones)
    except (ValueError, json.JSONDecodeError) as e:
        res["disponible"], res["dispositivos"] = False, []
        res["pendiente"].append("salida no reconocida: %s" % str(e)[:120])
    if not res["herramienta"]:
        res["pendiente"].append("Sin herramienta Bluetooth para %s (o sin adaptador): detección no disponible, PENDIENTE DE VERIFICACIÓN" % so)
    return res
