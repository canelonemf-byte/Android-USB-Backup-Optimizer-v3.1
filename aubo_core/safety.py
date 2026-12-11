"""Puerta de seguridad común: DryRun por defecto, -confirmar + respaldo vigente obligatorio."""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
from dataclasses import dataclass


@dataclass
class GateDecision:
    aplicar: bool
    motivo: str
    codigo_salida: int


def change_gate(confirmar: bool, dry_run: bool, edad_respaldo_h: float, max_horas: float = 24.0) -> GateDecision:
    """edad_respaldo_h < 0 => no hay respaldo. DryRun siempre gana."""
    if dry_run or not confirmar:
        return GateDecision(False, "simulacion (falta confirmar o dry_run activo)", 0)
    if edad_respaldo_h < 0:
        return GateDecision(False, "rechazado: no hay respaldo", 6)
    if edad_respaldo_h > max_horas:
        return GateDecision(False, "rechazado: respaldo de %.1f h > %.1f h" % (edad_respaldo_h, max_horas), 6)
    return GateDecision(True, "aplicar: confirmado y respaldo vigente", 0)
