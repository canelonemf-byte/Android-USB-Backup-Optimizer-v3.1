#!/usr/bin/env python3
# ios_mock.py - Simula idevice_id / ideviceinfo / idevicepair / idevicebackup2 (SIMULACIÓN, sin iPhone real).
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
# Estado JSON en $AUBO_IOS_STATE: {"devices":[{"udid":"MOCKUDID01","paired":true,"info":{...},"will_encrypt":"true"}]}
import json, os, sys
tool = os.path.basename(sys.argv[0]); a = sys.argv[1:]
st = json.load(open(os.environ["AUBO_IOS_STATE"])) if os.environ.get("AUBO_IOS_STATE") else {"devices": []}
log = os.environ.get("AUBO_MOCK_LOG", "")
if log:
    open(log, "a").write(json.dumps({"tool": tool, "argv": a}) + "\n")
dev = None
if "-u" in a:
    dev = next((d for d in st["devices"] if d["udid"] == a[a.index("-u") + 1]), None)
if tool == "idevice_id" and a == ["-l"]:
    print("\n".join(d["udid"] for d in st["devices"])); sys.exit(0)
if dev is None:
    sys.stderr.write("ERROR: Device not found (mock)\n"); sys.exit(1)
if tool == "idevicepair" and "validate" in a:
    if dev.get("paired"):
        print("SUCCESS: Validated pairing with device %s" % dev["udid"]); sys.exit(0)
    print("ERROR: Please accept the trust dialog on the screen of device %s, then attempt to pair again." % dev["udid"]); sys.exit(1)
if tool == "ideviceinfo":
    if not dev.get("paired"):
        sys.stderr.write("ERROR: Could not connect to lockdownd: Pairing dialog response pending (mock)\n"); sys.exit(1)
    if "-k" in a and a[a.index("-k") + 1] == "WillEncrypt":
        print(dev.get("will_encrypt", "false")); sys.exit(0)
    print("\n".join("%s: %s" % kv for kv in dev["info"].items())); sys.exit(0)
if tool == "idevicebackup2" and "backup" in a:
    dest = a[-1]; os.makedirs(os.path.join(dest, dev["udid"]), exist_ok=True)
    open(os.path.join(dest, dev["udid"], "Manifest.db"), "w").write("mock")
    print("Backup Successful. (mock)"); sys.exit(0)
sys.exit(1)
