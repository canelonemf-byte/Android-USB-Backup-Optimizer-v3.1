#!/usr/bin/env python3
"""run_all_tests.py - Ejecuta la suite del kit (solo lectura, mocks) + tests unitarios de aubo_core.
Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
Evidencia: E2 (simulación) / E3_software. Ningún resultado equivale a una prueba en hardware real.
Uso (desde cualquier carpeta): python tests/run_all_tests.py
"""
import os, subprocess, sys
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
a = subprocess.run([sys.executable, os.path.join(HERE, "run_kit_tests.py")], env=env).returncode
b = subprocess.run([sys.executable, "-m", "unittest", "discover", "-s", "tests", "-p", "test_*.py", "-v"], cwd=ROOT, env=env).returncode
print("kit_suite_exit=%d aubo_core_unittest_exit=%d" % (a, b))
sys.exit(1 if (a or b) else 0)
