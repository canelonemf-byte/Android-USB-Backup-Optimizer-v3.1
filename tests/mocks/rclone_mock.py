#!/usr/bin/env python3
# rclone_mock.py - Simulated `rclone` for tests (SIMULATION ONLY, no network, no cloud writes).
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
# Env: AUBO_RCLONE_REMOTES="gdrive,other" ; AUBO_RCLONE_EXIT=0 ; AUBO_MOCK_LOG=<jsonl>
import json, os, sys
argv = sys.argv[1:]
log = os.environ.get("AUBO_MOCK_LOG", "")
if log:
    with open(log, "a", encoding="utf-8") as f:
        f.write(json.dumps({"tool": "rclone", "argv": argv}, ensure_ascii=False) + "\n")
if not argv:
    sys.exit(1)
if argv[0] == "version":
    print("rclone v0.0.0-mock"); sys.exit(0)
if argv[0] == "listremotes":
    for r in [x for x in os.environ.get("AUBO_RCLONE_REMOTES", "").split(",") if x]:
        print(r + ":")
    sys.exit(0)
if argv[0] in ("copy", "sync"):
    code = int(os.environ.get("AUBO_RCLONE_EXIT", "0"))
    if code:
        sys.stderr.write("ERROR : mock rclone failure\n")
    else:
        print("Transferred: 0 B (mock%s)" % (", dry-run" if "--dry-run" in argv else ""))
    sys.exit(code)
sys.stderr.write("mock: unsupported\n"); sys.exit(1)
