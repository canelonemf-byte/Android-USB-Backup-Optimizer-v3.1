#!/usr/bin/env python3
# bt_mock.py - Simula bluetoothctl / system_profiler / powershell (Get-PnpDevice) y adbtop para pruebas (SOLO SIMULACIÓN).
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
# Estado JSON en $AUBO_BT_STATE: {"paired": [{"nombre": "...", "mac": "..."}], "fail": false, "usb": [...]}; registro en $AUBO_MOCK_LOG.
import json, os, sys

name = os.path.basename(sys.argv[0])
argv = sys.argv[1:]
st = {}
if os.environ.get("AUBO_BT_STATE") and os.path.exists(os.environ["AUBO_BT_STATE"]):
    st = json.load(open(os.environ["AUBO_BT_STATE"], encoding="utf-8"))
if os.environ.get("AUBO_MOCK_LOG"):
    with open(os.environ["AUBO_MOCK_LOG"], "a", encoding="utf-8") as f:
        f.write(json.dumps({"tool": name, "argv": argv, "env_android_serial": os.environ.get("ANDROID_SERIAL", "")}) + "\n")
paired = st.get("paired", [])
if st.get("fail"):
    sys.stderr.write("No default controller available\n"); sys.exit(1)
if name == "bluetoothctl":
    if argv in (["devices", "Paired"], ["paired-devices"]):
        sys.stdout.write("".join("Device %s %s\n" % (d["mac"], d["nombre"]) for d in paired)); sys.exit(0)
    sys.exit(2)
if name == "system_profiler":
    if argv == ["SPBluetoothDataType", "-json"]:
        items = [{d["nombre"]: {"device_address": d["mac"]}} for d in paired]
        print(json.dumps({"SPBluetoothDataType": [{"device_connected": items[:1], "device_not_connected": items[1:]}]})); sys.exit(0)
    if argv == ["SPUSBDataType", "-json"]:
        print(json.dumps({"SPUSBDataType": [{"_name": "USB Bus", "_items": st.get("usb", [])}]})); sys.exit(0)
    sys.exit(2)
if name in ("powershell", "pwsh"):
    cmd = argv[-1] if argv else ""
    if "Get-PnpDevice -Class Bluetooth" in cmd:
        rows = [{"FriendlyName": "Generic Bluetooth Radio", "InstanceId": "USB\\VID_0000&PID_0000\\5&ABC", "Status": "OK"}]
        rows += [{"FriendlyName": d["nombre"], "InstanceId": "BTHENUM\\{0000}_LOCALMFG&0000\\7&1&%s_C00000000" % d["mac"].replace(":", ""), "Status": "OK"} for d in paired]
        print(json.dumps(rows if len(rows) != 1 else rows[0])); sys.exit(0)
    sys.exit(2)
if name == "adbtop":
    if argv == ["devices"]:
        print(json.dumps({"devices": [{"serial": os.environ.get("ANDROID_SERIAL", ""), "mock": True}]})); sys.exit(0)
    if len(argv) == 3 and argv[:2] == ["snapshot", "-p"]:
        print(json.dumps({"package": argv[2], "cpu_pct": 1.5, "mock": True})); sys.exit(0)
    sys.stderr.write("adbtop mock: comando no simulado (interfaz interactiva nunca se lanza en pruebas)\n"); sys.exit(2)
sys.exit(127)
