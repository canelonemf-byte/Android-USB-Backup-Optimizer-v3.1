"""Interfaz común de transporte (Android ADB, iOS libimobiledevice, ...)."""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
from abc import ABC, abstractmethod
from dataclasses import dataclass, field, asdict

CAPS = ("listar_dispositivos", "info", "listar_archivos", "copiar_archivos", "respaldo_completo",
        "diagnostico", "ajustes", "debloat", "permisos")


class NotSupported(Exception):
    """Operación fuera del alcance del transporte (p. ej. debloat en iOS)."""


@dataclass
class Device:
    transporte: str
    id: str
    estado: str           # listo | no_autorizado | sin_permisos | desconectado | otro
    modelo: str = ""
    extra: dict = field(default_factory=dict)

    def to_llp(self) -> dict:
        d = asdict(self)
        d["extra"] = {k: ("" if v is None else v) for k, v in d["extra"].items()}
        return d


@dataclass
class RemoteFile:
    ruta: str
    bytes: int
    mtime: int = 0


class TransportAdapter(ABC):
    nombre = "base"

    def __init__(self, runner):
        self.runner = runner

    @abstractmethod
    def disponible(self) -> bool: ...

    @abstractmethod
    def listar_dispositivos(self) -> list[Device]: ...

    @abstractmethod
    def info(self, dev_id: str) -> dict: ...

    @abstractmethod
    def capacidades(self, dev_id: str) -> dict: ...

    def listar_archivos(self, dev_id: str, raiz: str) -> list[RemoteFile]:
        raise NotSupported("%s: listar_archivos" % self.nombre)

    def copiar(self, dev_id: str, remoto: str, local: str) -> bool:
        raise NotSupported("%s: copiar" % self.nombre)

    def respaldo_completo(self, dev_id: str, destino: str, confirmar: bool = False) -> dict:
        raise NotSupported("%s: respaldo_completo" % self.nombre)
