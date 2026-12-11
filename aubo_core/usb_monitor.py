"""USBMonitor (v3.1): monitor multiplataforma de conexión/desconexión (Windows/Linux/macOS), solo biblioteca estándar.

Sondea instantáneas de dispositivos y emite eventos LLP 'connect' / 'disconnect' / 'cambio_estado' al comparar
instantáneas consecutivas. Fuentes (todas de SOLO LECTURA):
- adb:   'adb devices -l'      (Android por USB o WiFi)
- ios:   'idevice_id -l'       (libimobiledevice)
- usb:   Linux /sys/bus/usb/devices (idVendor/idProduct/product; ruta cambiable con AUBO_SYSFS_USB),
         macOS 'system_profiler SPUSBDataType -json', Windows 'Get-PnpDevice -PresentOnly -Class USB'.
Si 'pyudev' está instalado (opcional, solo Linux) se usa como disparador de eventos del kernel; si no, sondeo cada
'intervalo' segundos. La primera instantánea se compara con un estado vacío (todos los presentes => 'connect').
Por privacidad, la fuente 'usb' identifica por bus/vendor:product, no por número de serie.
Evidencia: probado con instantáneas simuladas (E2); en hardware real PENDIENTE DE VERIFICACIÓN.
"""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import hashlib, json, os, platform, time
from datetime import datetime

FUENTES = ("adb", "ios", "usb")


def _now() -> str:
    return datetime.now().astimezone().isoformat(timespec="seconds")


def diff(prev: dict, cur: dict, ts: str = "") -> list[dict]:
    """prev/cur: {clave: {"fuente","id","estado","modelo"}} -> eventos ordenados (disconnect, cambio_estado, connect)."""
    ts = ts or _now()
    ev = []
    for k in sorted(set(prev) - set(cur)):
        ev.append(dict(prev[k], evento="disconnect", ts=ts))
    for k in sorted(set(prev) & set(cur)):
        if prev[k].get("estado", "") != cur[k].get("estado", ""):
            ev.append(dict(cur[k], evento="cambio_estado", estado_anterior=prev[k].get("estado", ""), ts=ts))
    for k in sorted(set(cur) - set(prev)):
        ev.append(dict(cur[k], evento="connect", ts=ts))
    return [{k: ("" if v is None else v) for k, v in e.items()} for e in ev]


class USBMonitor:
    def __init__(self, runner, fuentes=FUENTES, intervalo: float = 2.0, so: str = "", usar_pyudev: bool = True, snapshot_fn=None):
        self.runner = runner
        self.fuentes = tuple(f for f in fuentes if f in FUENTES)
        self.intervalo = max(0.0, float(intervalo))
        self.so = so or {"darwin": "macos", "windows": "windows"}.get(platform.system().lower(), "linux")
        self._snapshot_fn = snapshot_fn
        self._udev = None
        if usar_pyudev and self.so == "linux" and snapshot_fn is None:
            try:  # opcional
                import pyudev  # type: ignore
                ctx = pyudev.Context()
                self._udev = pyudev.Monitor.from_netlink(ctx)
                self._udev.filter_by(subsystem="usb")
                self._udev.start()
            except Exception:  # noqa: BLE001 - pyudev ausente o sin permisos => sondeo
                self._udev = None
        self.backend = "pyudev+sondeo" if self._udev else "sondeo"

    # ---- fuentes ----
    def _adb(self) -> dict:
        adb = self.runner.which("adb")
        if not adb:
            return {}
        out = {}
        for line in self.runner.run([adb, "devices", "-l"], timeout=15).out.splitlines()[1:]:
            p = line.split()
            if len(p) < 2 or "daemon" in line:
                continue
            kv = dict(x.split(":", 1) for x in p[2:] if ":" in x)
            out["adb:" + p[0]] = {"fuente": "adb", "id": p[0], "estado": p[1], "modelo": kv.get("model", "").replace("_", " ")}
        return out

    def _ios(self) -> dict:
        t = self.runner.which("idevice_id")
        if not t:
            return {}
        r = self.runner.run([t, "-l"], timeout=15)
        return {"ios:" + u: {"fuente": "ios", "id": u, "estado": "conectado", "modelo": ""} for u in r.out.split() if u}

    def _usb(self) -> dict:
        out = {}
        if self.so == "linux":
            root = os.environ.get("AUBO_SYSFS_USB", "/sys/bus/usb/devices")
            try:
                names = sorted(os.listdir(root))
            except OSError:
                return {}
            for n in names:
                d = os.path.join(root, n)
                rd = lambda f: (open(os.path.join(d, f), encoding="utf-8", errors="replace").read().strip() if os.path.isfile(os.path.join(d, f)) else "")
                vid, pid = rd("idVendor"), rd("idProduct")
                if vid and pid:
                    out["usb:%s:%s:%s" % (n, vid, pid)] = {"fuente": "usb", "id": "%s %s:%s" % (n, vid, pid), "estado": "presente", "modelo": rd("product")}
        elif self.so == "macos":
            t = self.runner.which("system_profiler")
            if t:
                r = self.runner.run([t, "SPUSBDataType", "-json"], timeout=30)
                try:
                    data = json.loads(r.out or "{}")
                except ValueError:
                    data = {}
                def walk(items, path):
                    for it in items or []:
                        vid, pid = str(it.get("vendor_id", "")), str(it.get("product_id", ""))
                        loc = str(it.get("location_id", path))
                        if vid or pid:
                            out["usb:%s:%s:%s" % (loc, vid, pid)] = {"fuente": "usb", "id": "%s %s:%s" % (loc, vid, pid), "estado": "presente", "modelo": str(it.get("_name", ""))}
                        walk(it.get("_items"), loc)
                walk(data.get("SPUSBDataType"), "")
        elif self.so == "windows":
            t = self.runner.which("powershell") or self.runner.which("pwsh")
            if t:
                cmd = "Get-PnpDevice -PresentOnly -Class USB -ErrorAction SilentlyContinue | Select-Object FriendlyName,InstanceId,Status | ConvertTo-Json -Compress"
                r = self.runner.run([t, "-NoProfile", "-NonInteractive", "-Command", cmd], timeout=30)
                try:
                    data = json.loads(r.out) if r.out.strip() else []
                except ValueError:
                    data = []
                for d in (data if isinstance(data, list) else [data]):
                    iid = str(d.get("InstanceId", "") or "")
                    key = iid.split("\\")[1] if iid.count("\\") >= 2 else iid  # VID_xxxx&PID_xxxx (sin número de serie)
                    out["usb:" + key + ":" + hashlib.sha256(iid.encode("utf-8")).hexdigest()[:6]] = {"fuente": "usb", "id": key, "estado": str(d.get("Status", "") or ""), "modelo": str(d.get("FriendlyName", "") or "")}
        return out

    def snapshot(self) -> dict:
        if self._snapshot_fn:
            return self._snapshot_fn()
        snap = {}
        for f in self.fuentes:
            snap.update(getattr(self, "_" + f)())
        return snap

    def _wait(self):
        if self._udev is not None:
            self._udev.poll(timeout=self.intervalo)  # despierta antes si el kernel informa un cambio USB
        elif self.intervalo:
            time.sleep(self.intervalo)

    def run(self, ciclos: int = 1, callback=None) -> list[dict]:
        """ciclos >= 1 (0 = infinito, solo con callback). Devuelve la lista de eventos emitidos."""
        prev, todos, i = {}, [], 0
        while True:
            cur = self.snapshot()
            ev = diff(prev, cur)
            for e in ev:
                if callback:
                    callback(e)
            todos += ev
            prev = cur
            i += 1
            if ciclos and i >= ciclos:
                return todos
            self._wait()
