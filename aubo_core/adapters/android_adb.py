"""Adaptador Android genérico vía ADB (cualquier OEM). Lecturas sin efectos; cambios solo con safety.change_gate."""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import os, re
from .base import Device, RemoteFile, TransportAdapter, NotSupported
from .. import oem, wifi

_STATES = {"device": "listo", "unauthorized": "no_autorizado", "no": "sin_permisos", "offline": "desconectado"}
_SAFE_PATH = re.compile(r"^/[A-Za-z0-9 ._+@()\[\]/-]*$")
SDK_PATHS = ["~/Library/Android/sdk/platform-tools", "~/Android/Sdk/platform-tools", "~/platform-tools",
             "/opt/platform-tools", "/usr/lib/android-sdk/platform-tools", "C:\\platform-tools"]


class AndroidAdbAdapter(TransportAdapter):
    nombre = "android_adb"

    def __init__(self, runner, adb_path: str = ""):
        super().__init__(runner)
        self.adb = adb_path or runner.which("adb") or self._sdk_lookup()

    def _sdk_lookup(self) -> str:
        exe = "adb.exe" if os.name == "nt" else "adb"
        for d in SDK_PATHS:
            p = os.path.join(os.path.expanduser(d), exe)
            if os.path.isfile(p):
                return p
        return ""

    def disponible(self) -> bool:
        return bool(self.adb)

    def es_mock(self) -> bool:
        return bool(self.adb) and "mock" in self.runner.run([self.adb, "version"]).out.lower()

    def conectar_wifi(self, ip, puerto=wifi.PUERTO_DEFECTO, serial_usb: str = "", dry_run: bool = False, tcpip: bool = True) -> dict:
        """v3.1: 'adb tcpip <puerto>' + 'adb connect <ip>:<puerto>' (validación estricta; dry_run => solo plan)."""
        espera = 0.0 if (dry_run or self.es_mock()) else 2.0
        return wifi.conectar_wifi(self.runner, self.adb, ip, puerto, serial_usb, dry_run, tcpip, espera_s=espera)

    def _sh(self, dev_id: str, cmd: str):
        return self.runner.run([self.adb, "-s", dev_id, "shell", cmd])

    def listar_dispositivos(self) -> list[Device]:
        if not self.adb:
            return []
        r = self.runner.run([self.adb, "devices", "-l"])
        devs = []
        for line in r.out.splitlines()[1:]:
            parts = line.split()
            if len(parts) < 2 or "daemon" in line:
                continue
            kv = dict(p.split(":", 1) for p in parts[2:] if ":" in p)
            devs.append(Device("android_adb", parts[0], _STATES.get(parts[1], parts[1]), kv.get("model", "").replace("_", " ")))
        return devs

    def getprops(self, dev_id: str) -> dict:
        r = self._sh(dev_id, "getprop")
        return dict(re.findall(r"^\[([^\]]+)\]: \[(.*)\]$", r.out, re.M))

    def info(self, dev_id: str) -> dict:
        props = self.getprops(dev_id)
        d = oem.detect_profile(props)
        d["transporte"] = self.nombre
        return d

    def capacidades(self, dev_id: str) -> dict:
        r = self._sh(dev_id, "ls /system/bin/pm /system/bin/cmd /system/bin/am /system/bin/settings 2>/dev/null")
        have = set(os.path.basename(x.strip()) for x in r.out.splitlines() if x.strip())
        return {"listar_dispositivos": True, "info": True, "listar_archivos": True, "copiar_archivos": True,
                "respaldo_completo": False, "diagnostico": True, "ajustes": "settings" in have,
                "debloat": "pm" in have and "cmd" in have, "permisos": "pm" in have,
                "nota": "Sondeo de solo lectura; validación en hardware real PENDIENTE DE VERIFICACIÓN."}

    def listar_archivos(self, dev_id: str, raiz: str) -> list[RemoteFile]:
        raiz = raiz.rstrip("/")
        if not _SAFE_PATH.match(raiz):
            raise ValueError("ruta remota con caracteres no permitidos")
        r = self._sh(dev_id, "find '%s' -type f -exec stat -c '%%s|%%Y|%%n' {} +" % raiz)
        if r.code != 0:
            raise IOError(r.err.strip() or "find falló")
        out = []
        for line in r.out.splitlines():
            m = re.match(r"^(\d+)\|(\d+)\|(.+)$", line)
            if m:
                out.append(RemoteFile(m.group(3), int(m.group(1)), int(m.group(2))))
        return out

    def copiar(self, dev_id: str, remoto: str, local: str) -> bool:
        os.makedirs(os.path.dirname(local) or ".", exist_ok=True)
        return self.runner.run([self.adb, "-s", dev_id, "pull", "-a", remoto, local]).code == 0

    def respaldo_completo(self, dev_id: str, destino: str, confirmar: bool = False) -> dict:
        raise NotSupported("android_adb: 'adb backup' está obsoleto y excluye datos de apps API 31+; usar copia de carpetas + respaldo de configuración")
