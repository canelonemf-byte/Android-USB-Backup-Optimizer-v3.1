"""aubo_core - núcleo multiplataforma de android-usb-backup-optimizer v3.1. Python 3.10+, solo stdlib."""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
__version__ = "3.1.0"
from .wifi import conectar_wifi, validar_host, validar_puerto, PUERTO_DEFECTO  # noqa: E402,F401  (v3.1 WiFi ADB)
from .bluetooth_detect import detectar as detectar_bluetooth  # noqa: E402,F401  (v3.1 solo lectura)
from .usb_monitor import USBMonitor  # noqa: E402,F401  (v3.1)
