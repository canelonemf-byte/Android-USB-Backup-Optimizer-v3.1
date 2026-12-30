#!/usr/bin/env python3
# adb_mock.py - Simulated `adb` for automated tests (SIMULATION ONLY, never talks to a real device).
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
# State: JSON file in $AUBO_MOCK_STATE (mutations are persisted). Call log: JSONL in $AUBO_MOCK_LOG.
import json, os, re, sys

STATE_PATH = os.environ.get("AUBO_MOCK_STATE", "")
LOG_PATH = os.environ.get("AUBO_MOCK_LOG", "")
MUTATING = re.compile(r"^(settings (put|delete)|pm (uninstall|disable-user|enable|revoke|grant|trim-caches)|cmd package install-existing|am set-standby-bucket|cmd appops set)\b")


def load():
    if not STATE_PATH or not os.path.exists(STATE_PATH):
        return {"devices": []}
    with open(STATE_PATH, encoding="utf-8") as f:
        return json.load(f)


def save(st):
    if STATE_PATH:
        with open(STATE_PATH, "w", encoding="utf-8") as f:
            json.dump(st, f, ensure_ascii=False, indent=1)


def log(entry):
    if LOG_PATH:
        with open(LOG_PATH, "a", encoding="utf-8") as f:
            f.write(json.dumps(entry, ensure_ascii=False) + "\n")


def out(s="", code=0, err=""):
    if s:
        sys.stdout.write(s)
    if err:
        sys.stderr.write(err)
    sys.stdout.flush()
    sys.exit(code)


def dev_by_serial(st, serial):
    for d in st.get("devices", []):
        if d["serial"] == serial:
            return d
    return None


def pkg_lists(d):
    p = d.setdefault("packages", {})
    allp = p.setdefault("all", [])          # every package on the system image + user apps
    removed = p.setdefault("removed_user0", [])
    disabled = p.setdefault("disabled", [])
    system = p.setdefault("system", [])
    return allp, removed, disabled, system


def pm_list(d, flags):
    allp, removed, disabled, system = pkg_lists(d)
    paths = d.get("packages", {}).get("paths", {})
    if "-u" in flags:
        pk = list(allp)
    else:
        pk = [x for x in allp if x not in removed]
    if "-d" in flags:
        pk = [x for x in pk if x in disabled]
    if "-e" in flags:
        pk = [x for x in pk if x not in disabled]
    if "-3" in flags:
        pk = [x for x in pk if x not in system]
    if "-s" in flags:
        pk = [x for x in pk if x in system]
    lines = []
    for x in sorted(pk):
        if "-f" in flags:
            lines.append("package:%s=%s" % (paths.get(x, "/system/app/%s/base.apk" % x.split(".")[-1]), x))
        else:
            lines.append("package:" + x)
    return "\n".join(lines) + ("\n" if lines else "")


def shell(st, d, cmd):
    props = d.get("props", {})
    settings = d.setdefault("settings", {"global": {}, "system": {}, "secure": {}})
    fail = d.get("fail_cmds", [])
    for fc in fail:
        if cmd.startswith(fc):
            out("", 1, "mock failure for: %s\n" % cmd)
    m = re.match(r"^getprop(?: (\S+))?$", cmd)
    if m:
        if m.group(1):
            out(props.get(m.group(1), "") + "\n")
        out("".join("[%s]: [%s]\n" % (k, v) for k, v in sorted(props.items())))
    m = re.match(r"^for (\w+) in ([^;]+); do echo \$\1=\$\((settings get global|getprop) \$\1\); done$", cmd)
    if m:
        res = []
        for k in m.group(2).split():
            if m.group(3) == "getprop":
                res.append("%s=%s" % (k, props.get(k, "")))
            else:
                res.append("%s=%s" % (k, settings["global"].get(k, "null")))
        out("\n".join(res) + "\n")
    m = re.match(r"^settings list (global|system|secure)$", cmd)
    if m:
        ns = settings.get(m.group(1), {})
        out("".join("%s=%s\n" % (k, v) for k, v in sorted(ns.items())))
    m = re.match(r"^settings get (global|system|secure) (\S+)$", cmd)
    if m:
        out(settings.get(m.group(1), {}).get(m.group(2), "null") + "\n")
    m = re.match(r"^settings put (global|system|secure) (\S+) (\S+)$", cmd)
    if m:
        settings.setdefault(m.group(1), {})[m.group(2)] = m.group(3); save(st); out("")
    m = re.match(r"^settings delete (global|system|secure) (\S+)$", cmd)
    if m:
        settings.setdefault(m.group(1), {}).pop(m.group(2), None); save(st); out("Deleted 1 rows\n")
    m = re.match(r"^pm list packages((?: -[fudes3])*)$", cmd)
    if m:
        out(pm_list(d, m.group(1).split()))
    allp, removed, disabled, system = pkg_lists(d)
    m = re.match(r"^pm uninstall -k --user 0 (\S+)$", cmd)
    if m:
        p = m.group(1)
        if p not in allp or p in removed:
            out("Failure [not installed for 0]\n", 1)
        removed.append(p); save(st); out("Success\n")
    m = re.match(r"^cmd package install-existing --user 0 (\S+)$", cmd)
    if m:
        p = m.group(1)
        if p in removed:
            removed.remove(p)
        save(st); out("Package %s installed for user: 0\n" % p)
    m = re.match(r"^pm disable-user --user 0 (\S+)$", cmd)
    if m:
        p = m.group(1)
        if p in system and d.get("block_disable_system", False):
            out("", 1, "Exception occurred while executing 'disable-user':\njava.lang.SecurityException: Cannot disable system packages.\n")
        if p not in disabled:
            disabled.append(p)
        save(st); out("Package %s new state: disabled-user\n" % p)
    m = re.match(r"^pm enable (\S+)$", cmd)
    if m:
        p = m.group(1)
        if p in disabled:
            disabled.remove(p)
        save(st); out("Package %s new state: enabled\n" % p)
    perms = d.setdefault("granted_perms", {})
    m = re.match(r"^pm (revoke|grant) --user 0 (\S+) (\S+)$", cmd)
    if m:
        lst = perms.setdefault(m.group(2), [])
        if m.group(1) == "revoke":
            if m.group(3) in lst:
                lst.remove(m.group(3))
        elif m.group(3) not in lst:
            lst.append(m.group(3))
        save(st); out("")
    if re.match(r"^pm trim-caches \S+$", cmd):
        out("")
    buckets = d.setdefault("standby_buckets", {})
    m = re.match(r"^am get-standby-bucket (\S+)$", cmd)
    if m:
        out(str(buckets.get(m.group(1), "10")) + "\n")
    m = re.match(r"^am set-standby-bucket (\S+) (\S+)$", cmd)
    if m:
        names = {"active": "10", "working_set": "20", "frequent": "30", "rare": "40", "restricted": "45"}
        buckets[m.group(1)] = names.get(m.group(2), m.group(2)); save(st); out("")
    appops = d.setdefault("appops", {})
    m = re.match(r"^cmd appops get (\S+) (\S+)$", cmd)
    if m:
        v = appops.get(m.group(1), {}).get(m.group(2))
        out(("%s: %s\n" % (m.group(2), v)) if v else "No operations.\n")
    m = re.match(r"^cmd appops set (\S+) (\S+) (\S+)$", cmd)
    if m:
        appops.setdefault(m.group(1), {})[m.group(2)] = m.group(3); save(st); out("")
    if cmd.startswith("ls /system/bin/"):
        out("\n".join(x for x in cmd.split()[1:] if x.startswith("/system/bin/")) + "\n")
    m = re.match(r"^find '([^']*)' -type f(?: -size \+(\d+)k)? -exec stat -c '%s\|(%Y\|)?%n' \{\} \+( 2>/dev/null)?$", cmd)
    if m:
        root = m.group(1).rstrip("/")
        minkb = int(m.group(2)) if m.group(2) else -1
        files = d.get("files", {})
        dirs = set(d.get("dirs", []))
        hits = []
        for path, content in sorted(files.items()):
            if path.startswith(root + "/"):
                size = len(content.encode("utf-8")) if isinstance(content, str) else int(content.get("size", 0))
                if size > minkb * 1024:
                    hits.append(("%d|%d|%s" % (size, d.get("mtimes", {}).get(path, 1700000000), path)) if m.group(3) else ("%d|%s" % (size, path)))
        if not hits and root not in dirs and not any(p.startswith(root + "/") for p in files):
            if m.group(4):
                out("", 1)
            out("", 1, "find: '%s': No such file or directory\n" % root)
        out("\n".join(hits) + ("\n" if hits else ""))
    if cmd == "dumpsys battery":
        b = d.get("battery", {"level": 80, "status": 2, "health": 2, "temperature": 300})
        out("Current Battery Service state:\n  AC powered: false\n  USB powered: true\n" + "".join("  %s: %s\n" % (k, v) for k, v in b.items()))
    if cmd == "dumpsys batterystats":
        out("Battery History (mock)\nStatistics since last charge:\n  System starts: 1\n  Time on battery: 1h 0m 0s (mock)\n")
    if cmd == "dumpsys meminfo":
        out("Total PSS by process:\n    200,000K: com.example.app (pid 123 / activities)\n    100,000K: system (pid 1000)\n\nTotal PSS by OOM adjustment:\n Total RAM: 8,000,000K (status normal)\n Free RAM: 4,000,000K\n Used RAM: 3,000,000K\n Lost RAM: 10,000K\n ZRAM: 0K physical used\n")
    if cmd == "top -b -n 1":
        out("Tasks: 1 total\n  PID USER PR NI VIRT RES SHR S[%CPU] %MEM TIME+ ARGS\n  123 u0_a1 10 -10 1G 100M 50M S 5.0 1.0 0:01.00 com.example.app\n")
    if cmd == "dumpsys package packages":
        lines = []
        for p, lst in sorted(d.get("granted_perms", {}).items()):
            lines.append("  Package [%s] (abc):" % p)
            for perm in lst:
                lines.append("      %s: granted=true" % perm)
        out("Packages:\n" + "\n".join(lines) + "\n")
    m = re.match(r"^dumpsys package (\S+)$", cmd)
    if m and m.group(1) != "packages":
        lst = d.get("granted_perms", {}).get(m.group(1), [])
        out("Packages:\n  Package [%s] (abc):\n" % m.group(1) + "".join("      %s: granted=true\n" % x for x in lst))
    if cmd == "dumpsys appops":
        out("Current AppOps Service state:\n  (mock)\n")
    m = re.match(r"^df -k (.+)$", cmd)
    if m:
        rows = ["Filesystem     1K-blocks     Used Available Use% Mounted on"]
        for p in m.group(1).split():
            rows.append("/dev/fuse      240000000 120000000 120000000  50% %s" % ("/storage/emulated" if p == "/sdcard" else p))
        out("\n".join(rows) + "\n")
    if cmd.startswith("du -L -d 1 -k /sdcard"):
        out("1000\t/sdcard/DCIM\n200\t/sdcard/Download\n50\t/sdcard/Documents\n1250\t/sdcard\n")
    out("", 127, "/system/bin/sh: mock: unsupported command: %s\n" % cmd)


def main():
    argv = sys.argv[1:]
    st = load()
    serial = ""
    if len(argv) >= 2 and argv[0] == "-s":
        serial = argv[1]; argv = argv[2:]
    entry = {"serial": serial, "argv": argv}
    if argv and argv[0] == "shell":
        cmd = " ".join(argv[1:])
        entry["shell"] = cmd
        entry["mutating"] = bool(MUTATING.match(cmd))
    log(entry)
    if not argv:
        out("", 1, "adb: usage (mock)\n")
    if argv[0] == "version":
        out("Android Debug Bridge version 1.0.41\nVersion 0.0.0-mock\nInstalled as (mock)\n")
    if argv[0] == "devices":
        lines = ["List of devices attached"]
        for d in st.get("devices", []):
            if "-l" in argv:
                extra = " usb:1-1 product:mock model:%s device:mock transport_id:1" % d.get("props", {}).get("ro.product.model", "Mock").replace(" ", "_") if d["state"] == "device" else " usb:1-1 transport_id:1"
                lines.append("%s\t%s%s" % (d["serial"], d["state"], extra))
            else:
                lines.append("%s\t%s" % (d["serial"], d["state"]))
        out("\n".join(lines) + "\n\n")
    if argv[0] == "connect":  # v3.1 WiFi ADB simulado: st["wifi"] = {"<host>": {"de": "<serial USB>"}}
        tgt = argv[1] if len(argv) > 1 else ""
        host, _, port = tgt.partition(":")
        port = port or "5555"
        tgt = host + ":" + port
        if dev_by_serial(st, tgt):
            out("already connected to %s\n" % tgt)
        src = dev_by_serial(st, st.get("wifi", {}).get(host, {}).get("de", ""))
        if src is None or str(src.get("tcpip_port", "")) != port:
            out("failed to connect to '%s': Connection refused\n" % tgt, 1)
        import copy
        nd = copy.deepcopy(src); nd["serial"] = tgt; nd["state"] = "device"
        st["devices"].append(nd); save(st)
        out("connected to %s\n" % tgt)
    if argv[0] == "disconnect":
        st["devices"] = [x for x in st.get("devices", []) if ":" not in x["serial"]]; save(st)
        out("disconnected everything\n")
    devs = [x for x in st.get("devices", []) if x["state"] == "device"]
    if not serial:
        if len(devs) != 1:
            out("", 1, "adb: more than one device/emulator\n" if devs else "adb: no devices/emulators found\n")
        d = devs[0]
    else:
        d = dev_by_serial(st, serial)
        if d is None:
            out("", 1, "adb: device '%s' not found\n" % serial)
        if d["state"] != "device":
            out("", 1, "adb: device %s\n" % d["state"])
    if argv[0] == "tcpip":
        if len(argv) < 2 or not re.fullmatch(r"[0-9]{1,5}", argv[1]):
            out("", 1, "adb: tcpip usage (mock)\n")
        d["tcpip_port"] = argv[1]; save(st)
        out("restarting in TCP mode port: %s\n" % argv[1])
    if argv[0] == "shell":
        shell(st, d, " ".join(argv[1:]))
    if argv[0] == "pull":
        args = [a for a in argv[1:] if a != "-a"]
        if len(args) != 2:
            out("", 1, "adb: pull usage (mock)\n")
        rp, lp = args
        files = d.get("files", {})
        if rp not in files or rp in d.get("fail_pull", []):
            out("", 1, "adb: error: failed to stat remote object '%s': No such file or directory\n" % rp)
        c = files[rp]
        data = c.encode("utf-8") if isinstance(c, str) else b"x" * int(c.get("size", 0))
        os.makedirs(os.path.dirname(lp) or ".", exist_ok=True)
        with open(lp, "wb") as f:
            f.write(data)
        if "-a" in argv:  # adb pull -a conserva la fecha de modificación del móvil
            mt = int(d.get("mtimes", {}).get(rp, 1700000000))
            os.utime(lp, (mt, mt))
        out("%s: 1 file pulled, 0 skipped. (mock)\n" % rp)
    out("", 1, "adb: unknown command %s (mock)\n" % argv[0])


if __name__ == "__main__":
    main()
