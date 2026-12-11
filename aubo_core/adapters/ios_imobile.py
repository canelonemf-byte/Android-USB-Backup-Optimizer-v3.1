"""Adaptador iOS vía libimobiledevice (idevice_id/ideviceinfo/idevicepair/idevicebackup2) o pymobiledevice3.

ALCANCE (explícito): listar, info, emparejamiento (Confiar), respaldo/restauración completa vía protocolo de
backup de Apple, copia de medios DCIM (AFC/ifuse). FUERA DE ALCANCE: debloat, ajustes del sistema, permisos por app,
acceso a datos de apps (sandbox), cualquier modificación sin jailbreak. Todo en hardware real: PENDIENTE DE VERIFICACIÓN.
"""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import os, re
from .base import Device, TransportAdapter, NotSupported


class IosIMobileAdapter(TransportAdapter):
    nombre = "ios_libimobiledevice"

    def __init__(self, runner, backend: str = "auto"):
        super().__init__(runner)
        self.tools = {t: runner.which(t) for t in ("idevice_id", "ideviceinfo", "idevicepair", "idevicebackup2", "ifuse", "pymobiledevice3")}
        if backend == "auto":
            backend = "libimobiledevice" if self.tools["idevice_id"] else ("pymobiledevice3" if self.tools["pymobiledevice3"] else "")
        self.backend = backend

    def disponible(self) -> bool:
        return bool(self.backend)

    def listar_dispositivos(self) -> list[Device]:
        if self.backend != "libimobiledevice":
            return []
        r = self.runner.run([self.tools["idevice_id"], "-l"])
        devs = []
        for udid in [x.strip() for x in r.out.splitlines() if x.strip()]:
            pr = self.runner.run([self.tools["idevicepair"], "-u", udid, "validate"]) if self.tools["idevicepair"] else None
            ok = bool(pr) and pr.code == 0 and "SUCCESS" in pr.out
            devs.append(Device("ios_libimobiledevice", udid, "listo" if ok else "no_autorizado", "",
                               {"emparejamiento": "validado" if ok else "pendiente: desbloquear el iPhone y pulsar 'Confiar'"}))
        return devs

    def _kv(self, text: str) -> dict:
        return dict(re.findall(r"^([A-Za-z0-9]+): (.*)$", text, re.M))

    def info(self, dev_id: str) -> dict:
        r = self.runner.run([self.tools["ideviceinfo"], "-u", dev_id])
        if r.code != 0:
            raise IOError((r.err or r.out).strip() or "ideviceinfo falló (¿emparejado?)")
        kv = self._kv(r.out)
        enc = self.runner.run([self.tools["ideviceinfo"], "-u", dev_id, "-q", "com.apple.mobile.backup", "-k", "WillEncrypt"])
        return {"transporte": self.nombre, "perfil": "ios", "fabricante": "Apple", "modelo": kv.get("ProductType", ""),
                "ios": kv.get("ProductVersion", ""), "nombre_dispositivo": kv.get("DeviceName", ""),
                "respaldo_cifrado": enc.out.strip() if enc.code == 0 else "desconocido",
                "notas": ["Clave WillEncrypt (dominio com.apple.mobile.backup): PENDIENTE DE VERIFICACIÓN en hardware real."]}

    def capacidades(self, dev_id: str) -> dict:
        return {"listar_dispositivos": True, "info": True, "listar_archivos": bool(self.tools["ifuse"]),
                "copiar_archivos": bool(self.tools["ifuse"]), "respaldo_completo": bool(self.tools["idevicebackup2"]),
                "diagnostico": True, "ajustes": False, "debloat": False, "permisos": False,
                "nota": "iOS: sin debloat/ajustes/permisos por USB sin jailbreak. ifuse requiere FUSE (Linux) o macFUSE (macOS); no disponible en Windows."}

    def plan_respaldo(self, dev_id: str, destino: str, completo: bool = True) -> list[str]:
        if self.backend == "pymobiledevice3":
            return [self.tools["pymobiledevice3"] or "pymobiledevice3", "backup2", "backup"] + (["--full"] if completo else []) + [destino]
        return [self.tools["idevicebackup2"] or "idevicebackup2", "-u", dev_id, "backup"] + (["--full"] if completo else []) + [destino]

    def respaldo_completo(self, dev_id: str, destino: str, confirmar: bool = False) -> dict:
        argv = self.plan_respaldo(dev_id, destino)
        if not confirmar:
            return {"modo": "simulacion", "comando": " ".join(argv), "codigo": 0}
        os.makedirs(destino, exist_ok=True)
        r = self.runner.run(argv)
        return {"modo": "real", "comando": " ".join(argv), "codigo": r.code, "detalle": (r.err or r.out)[-300:]}

    def debloat(self, *a, **k):
        raise NotSupported("iOS: debloat/eliminación de apps del sistema no es posible por USB sin jailbreak (fuera de alcance)")
