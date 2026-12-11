"""Ejecución de herramientas externas inyectable (para mocks en tests)."""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import shutil, subprocess
from dataclasses import dataclass


@dataclass
class Result:
    code: int
    out: str
    err: str


class Runner:
    """Ejecuta un binario sin shell (lista de argumentos => sin inyección en el host)."""

    def __init__(self, timeout: int = 120):
        self.timeout = timeout

    def which(self, name: str) -> str:
        return shutil.which(name) or ""

    def run(self, argv: list[str], timeout: int = 0, env: dict | None = None) -> Result:
        """timeout=0 => el del Runner; env => variables extra (se suman al entorno actual)."""
        import os
        full_env = dict(os.environ, **env) if env else None
        try:
            p = subprocess.run(argv, capture_output=True, timeout=timeout or self.timeout, env=full_env)
        except FileNotFoundError as e:
            return Result(127, "", str(e))
        except subprocess.TimeoutExpired:
            return Result(124, "", "timeout")
        dec = lambda b: b.decode("utf-8", "replace").replace("\r\n", "\n")
        return Result(p.returncode, dec(p.stdout), dec(p.stderr))
