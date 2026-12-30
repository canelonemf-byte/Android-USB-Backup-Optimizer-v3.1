"""Tests unitarios + integración simulada de aubo_core (E2 simulación / E3_software). Sin hardware real."""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import io, json, os, shutil, sys, tempfile, unittest
from contextlib import redirect_stdout

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE)); sys.path.insert(0, HERE)
import kit_fixtures as fx  # noqa: E402
from aubo_core import llp, oem, paths, safety, scheduler, incremental, cli, wifi, bluetooth_detect, usb_monitor, adbtop  # noqa: E402
from aubo_core.runner import Result  # noqa: E402
from aubo_core.runner import Runner  # noqa: E402
from aubo_core.adapters.android_adb import AndroidAdbAdapter  # noqa: E402
from aubo_core.adapters.ios_imobile import IosIMobileAdapter  # noqa: E402
from aubo_core.adapters.base import NotSupported  # noqa: E402

MOCKS = os.path.join(HERE, "mocks")


@unittest.skipIf(os.name == "nt", "mocks con shebang POSIX: en Windows requieren envoltorios .cmd (PENDIENTE)")
class MockEnv(unittest.TestCase):
    tools = {"adb": "adb_mock.py", "idevice_id": "ios_mock.py", "ideviceinfo": "ios_mock.py",
             "idevicepair": "ios_mock.py", "idevicebackup2": "ios_mock.py", "bluetoothctl": "bt_mock.py"}

    def setUp(self):
        self.tmp = tempfile.mkdtemp(prefix="aubo_ut_")
        self.bin = os.path.join(self.tmp, "bin"); os.makedirs(self.bin)
        for n, f in self.tools.items():
            src = os.path.join(MOCKS, f)
            os.chmod(src, os.stat(src).st_mode | 0o111)
            os.symlink(src, os.path.join(self.bin, n))
        self.old = dict(os.environ)
        os.environ["PATH"] = self.bin + ":/usr/bin:/bin"
        os.environ["HOME"] = self.tmp
        os.environ["AUBO_MOCK_STATE"] = os.path.join(self.tmp, "state.json")
        os.environ["AUBO_IOS_STATE"] = os.path.join(self.tmp, "ios.json")
        os.environ["AUBO_MOCK_LOG"] = os.path.join(self.tmp, "calls.jsonl")
        os.environ["AUBO_BT_STATE"] = os.path.join(self.tmp, "bt.json")
        os.environ["AUBO_SYSFS_USB"] = os.path.join(self.tmp, "sysfs")
        os.makedirs(os.environ["AUBO_SYSFS_USB"])
        self.set_state(fx.state(fx.device("MOCKXIAOMI01")))
        self.set_ios({"devices": [{"udid": "MOCKUDID01", "paired": True, "will_encrypt": "true",
                                   "info": {"ProductType": "iPhone0,0", "ProductVersion": "18.0", "DeviceName": "Mock iPhone"}},
                                  {"udid": "MOCKUDID02", "paired": False, "info": {}}]})

    def tearDown(self):
        os.environ.clear(); os.environ.update(self.old)
        shutil.rmtree(self.tmp, ignore_errors=True)

    def set_state(self, st):
        with open(os.environ["AUBO_MOCK_STATE"], "w") as f:
            json.dump(st, f)

    def set_ios(self, st):
        with open(os.environ["AUBO_IOS_STATE"], "w") as f:
            json.dump(st, f)

    def calls(self):
        p = os.environ["AUBO_MOCK_LOG"]
        if not os.path.exists(p):
            return []
        with open(p) as f:
            return [json.loads(x) for x in f]

    def cli(self, *args):
        buf = io.StringIO()
        with redirect_stdout(buf):
            code = cli.main(list(args))
        return code, json.loads(buf.getvalue())


class TestPaths(unittest.TestCase):
    def test_no_collision_trailing_dot_space(self):
        m = paths.resolve_collisions(["Documents/colision.", "Documents/colision ", "Documents/otro.txt"])
        a, b = m["Documents/colision."], m["Documents/colision "]
        self.assertNotEqual(a, b); self.assertFalse(a.endswith((".", " "))); self.assertFalse(b.endswith((".", " ")))
        self.assertEqual(m["Documents/otro.txt"], "Documents/otro.txt")
        self.assertEqual(m, paths.resolve_collisions(["Documents/colision ", "Documents/otro.txt", "Documents/colision."]))  # determinista

    def test_case_collision_keeps_first_unrenamed(self):
        m = paths.resolve_collisions(["X/foto.jpg", "X/Foto.jpg"])
        self.assertEqual(m["X/Foto.jpg"], "X/Foto.jpg"); self.assertRegex(m["X/foto.jpg"], r"^X/foto~[0-9a-f]{6}\.jpg$")

    def test_reserved_and_invalid(self):
        self.assertTrue(paths.safe_component("CON.txt").startswith("_CON"))
        s = paths.safe_component('bad:name?.txt')
        self.assertNotRegex(s, r'[<>:"|?*]'); self.assertTrue(s.endswith(".txt"))

    def test_unchanged_names_and_posix(self):
        self.assertEqual(paths.safe_component("foto con espacio.jpg"), "foto con espacio.jpg")
        self.assertEqual(paths.safe_component("a:b", "posix"), "a:b")
        self.assertEqual(paths.safe_relpath("sub dir/x.jpg"), "sub dir/x.jpg")


class TestOem(unittest.TestCase):
    def test_detect_all_profiles(self):
        for pid in ("xiaomi_hyperos", "samsung_oneui", "pixel_aosp", "generic_android"):
            props = dict(fx.COMMON_PROPS); props.update(fx.OEM_PROPS[pid])
            self.assertEqual(oem.detect_profile(props)["perfil"], pid)

    def test_no_tocar(self):
        self.assertTrue(oem.is_protected("com.android.systemui", "generic_android"))
        self.assertTrue(oem.is_protected("com.android.providers.media.module", "pixel_aosp"))
        self.assertTrue(oem.is_protected("com.example.theme.overlay", "generic_android"))
        self.assertTrue(oem.is_protected("com.sec.android.app.launcher", "samsung_oneui"))
        self.assertTrue(oem.is_protected("com.google.android.apps.nexuslauncher", "pixel_aosp"))
        self.assertTrue(oem.is_protected("com.miui.home", "xiaomi_hyperos"))
        self.assertFalse(oem.is_protected("com.carrot.app", "generic_android"))  # sin falso positivo '*rro*'
        self.assertFalse(oem.is_protected("com.miui.analytics", "xiaomi_hyperos"))
        self.assertTrue(oem.is_protected("", "generic_android"))

    def test_profiles_llp(self):
        self.assertEqual(llp.problems(oem.load_profiles()), [])


class TestSafetyLlpScheduler(unittest.TestCase):
    def test_gate(self):
        self.assertFalse(safety.change_gate(False, False, 1).aplicar)
        self.assertFalse(safety.change_gate(True, True, 1).aplicar)
        self.assertEqual(safety.change_gate(True, False, -1).codigo_salida, 6)
        self.assertEqual(safety.change_gate(True, False, 48).codigo_salida, 6)
        self.assertTrue(safety.change_gate(True, False, 2).aplicar)

    def test_llp(self):
        self.assertEqual(llp.problems({"a_b": [1, ""]}), [])
        self.assertTrue(llp.problems({"a": None})); self.assertTrue(llp.problems({"camelCase": 1}))
        self.assertEqual(llp.denull({"a": None, "b": [None]}), {"a": "", "b": [""]})
        with self.assertRaises(ValueError):
            llp.dumps({"a": None})

    def test_scheduler(self):
        cmd = ["python3", "-m", "aubo_core.cli", "plan-backup"]
        w = scheduler.render("windows", cmd); self.assertIn("schtasks /Create", w["instalar"])
        l = scheduler.render("linux", cmd, "07:30"); self.assertIn("OnCalendar=*-*-* 07:30:00", l["archivos"][1]["contenido"])
        self.assertEqual(l["alternativa_cron"].split()[:2], ["30", "7"])
        m = scheduler.render("macos", cmd); self.assertIn("<integer>9</integer>", m["archivos"][0]["contenido"])
        for x in (w, l, m):
            self.assertEqual(llp.problems(x), [])


class TestAndroidAdapter(MockEnv):
    def test_devices_states(self):
        self.set_state(fx.state(fx.device("MOCKXIAOMI01"), fx.device("MOCKUNAUTH01", state="unauthorized")))
        d = {x.id: x.estado for x in AndroidAdbAdapter(Runner()).listar_dispositivos()}
        self.assertEqual(d, {"MOCKXIAOMI01": "listo", "MOCKUNAUTH01": "no_autorizado"})

    def test_no_adb(self):
        os.environ["PATH"] = "/usr/bin:/bin"
        a = AndroidAdbAdapter(Runner())
        self.assertFalse(a.disponible()); self.assertEqual(a.listar_dispositivos(), [])

    def test_info_multi_oem(self):
        for pid, serial in (("samsung_oneui", "MOCKSAMSUNG01"), ("pixel_aosp", "MOCKPIXEL01"), ("generic_android", "MOCKGENERIC01")):
            self.set_state(fx.state(fx.device(serial, pid)))
            self.assertEqual(AndroidAdbAdapter(Runner()).info(serial)["perfil"], pid)

    def test_capabilities_read_only(self):
        c = AndroidAdbAdapter(Runner()).capacidades("MOCKXIAOMI01")
        self.assertTrue(c["debloat"]); self.assertFalse(c["respaldo_completo"])
        self.assertFalse([x for x in self.calls() if x.get("mutating")])

    def test_reject_unsafe_remote_path(self):
        with self.assertRaises(ValueError):
            AndroidAdbAdapter(Runner()).listar_archivos("MOCKXIAOMI01", "/sdcard/'; rm -rf /")

    def test_incremental_size_mtime_and_collisions(self):
        st = fx.state(fx.device("MOCKXIAOMI01")); st["devices"][0]["files"]["/sdcard/Documents/colision."] = "AAA"
        st["devices"][0]["files"]["/sdcard/Documents/colision "] = "BBBBBB"; self.set_state(st)
        a = AndroidAdbAdapter(Runner()); dest = os.path.join(self.tmp, "dest")
        p = incremental.plan(a.listar_archivos("MOCKXIAOMI01", "/sdcard/Documents"), "/sdcard/Documents", dest)
        self.assertEqual(p["totales"]["copiar"], 7); self.assertEqual(len(p["colisiones"]), 1)
        self.assertEqual(len(set(p["colisiones"][0]["locales"])), 2)
        self.assertEqual(incremental.ejecutar(a, "MOCKXIAOMI01", p, False)["copiados"], 0)  # simulación: 0 escrituras
        self.assertFalse(os.path.exists(dest))
        self.assertEqual(incremental.ejecutar(a, "MOCKXIAOMI01", p, True)["copiados"], 7)
        p2 = incremental.plan(a.listar_archivos("MOCKXIAOMI01", "/sdcard/Documents"), "/sdcard/Documents", dest)
        self.assertEqual(p2["totales"]["omitir"], 7)
        st["devices"][0]["files"]["/sdcard/Documents/dup.txt"] = "DUPLICATE-CONTENT"  # mismo tamaño
        st["devices"][0].setdefault("mtimes", {})["/sdcard/Documents/dup.txt"] = 1800000000; self.set_state(st)
        p3 = incremental.plan(a.listar_archivos("MOCKXIAOMI01", "/sdcard/Documents"), "/sdcard/Documents", dest, "tamano_mtime")
        self.assertEqual(p3["totales"]["actualizar"], 1)
        p4 = incremental.plan(a.listar_archivos("MOCKXIAOMI01", "/sdcard/Documents"), "/sdcard/Documents", dest, "tamano")
        self.assertEqual(p4["totales"]["actualizar"], 0)
        self.assertFalse([x for x in self.calls() if x.get("mutating")])

    def test_case_insensitive_collision_detected(self):
        st = fx.state(fx.device("MOCKXIAOMI01", files={"/sdcard/X/Foto.jpg": "a", "/sdcard/X/foto.jpg": "b"})); self.set_state(st)
        a = AndroidAdbAdapter(Runner())
        p = incremental.plan(a.listar_archivos("MOCKXIAOMI01", "/sdcard/X"), "/sdcard/X", os.path.join(self.tmp, "d"))
        self.assertEqual(len(p["colisiones"]), 1)

    def test_adb_backup_not_supported(self):
        with self.assertRaises(NotSupported):
            AndroidAdbAdapter(Runner()).respaldo_completo("MOCKXIAOMI01", self.tmp)


class TestIosAdapter(MockEnv):
    def test_list_and_trust(self):
        d = {x.id: x.estado for x in IosIMobileAdapter(Runner()).listar_dispositivos()}
        self.assertEqual(d, {"MOCKUDID01": "listo", "MOCKUDID02": "no_autorizado"})

    def test_info_and_unpaired(self):
        a = IosIMobileAdapter(Runner())
        i = a.info("MOCKUDID01"); self.assertEqual((i["ios"], i["respaldo_cifrado"]), ("18.0", "true"))
        with self.assertRaises(IOError):
            a.info("MOCKUDID02")

    def test_backup_dry_then_confirm(self):
        a = IosIMobileAdapter(Runner()); dest = os.path.join(self.tmp, "ios")
        r = a.respaldo_completo("MOCKUDID01", dest)
        self.assertEqual(r["modo"], "simulacion"); self.assertFalse(os.path.exists(dest))
        r = a.respaldo_completo("MOCKUDID01", dest, confirmar=True)
        self.assertEqual(r["codigo"], 0); self.assertTrue(os.path.exists(os.path.join(dest, "MOCKUDID01", "Manifest.db")))

    def test_scope_boundaries(self):
        a = IosIMobileAdapter(Runner())
        c = a.capacidades("MOCKUDID01")
        self.assertFalse(c["debloat"] or c["ajustes"] or c["permisos"])
        with self.assertRaises(NotSupported):
            a.debloat("MOCKUDID01")

    def test_no_tools(self):
        os.environ["PATH"] = "/usr/bin:/bin"
        a = IosIMobileAdapter(Runner())
        self.assertFalse(a.disponible()); self.assertEqual(a.listar_dispositivos(), [])

    def test_pymobiledevice3_plan(self):
        a = IosIMobileAdapter(Runner(), backend="pymobiledevice3")
        self.assertEqual(a.plan_respaldo("U", "/d")[1:], ["backup2", "backup", "--full", "/d"])


class TestCli(MockEnv):
    def test_dispositivos_llp(self):
        code, j = self.cli("dispositivos")
        self.assertEqual(code, 0); self.assertEqual(llp.problems(j), []); self.assertEqual(len(j["dispositivos"]), 3)

    def test_plan_backup_dry_and_real(self):
        dest = os.path.join(self.tmp, "copias")
        code, j = self.cli("plan-backup", "--id", "MOCKXIAOMI01", "--origen", "/sdcard/DCIM", "--destino", dest)
        self.assertEqual((code, j["clase"], j["resultado"]["copiados"]), (0, "simulacion", 0)); self.assertFalse(os.path.exists(dest))
        code, j = self.cli("plan-backup", "--id", "MOCKXIAOMI01", "--origen", "/sdcard/DCIM", "--destino", dest, "--confirmar")
        self.assertEqual((code, j["resultado"]["copiados"], j["perfil"]), (0, 3, "xiaomi_hyperos"))
        self.assertEqual(llp.problems(j), [])

    def test_protegido_programar_errors(self):
        self.assertTrue(self.cli("protegido", "--paquete", "com.android.vending")[1]["protegido"])
        self.assertEqual(self.cli("programar", "--so", "macos")[1]["tarea"]["mecanismo"], "launchd")
        code, j = self.cli("plan-backup", "--id", "MOCKXIAOMI01", "--origen", "/sdcard/NoExiste", "--destino", self.tmp)
        self.assertEqual(code, 2)

    def test_no_devices_exit3(self):
        self.set_state(fx.state()); self.set_ios({"devices": []})
        self.assertEqual(self.cli("dispositivos")[0], 3)


# ============================ v3.1 ============================
class FakeRunner:
    """Runner simulado: which() según 'tools'; run() devuelve respuestas por prefijo de argv y registra las llamadas."""
    def __init__(self, tools=(), answers=None):
        self.tools = {t: "/fake/bin/" + t for t in tools}
        self.answers = answers or {}
        self.calls = []

    def which(self, name):
        return self.tools.get(name, "")

    def run(self, argv, timeout=0, env=None):
        self.calls.append({"argv": list(argv), "env": dict(env or {})})
        rest = tuple(argv[1:])
        for k in sorted(self.answers, key=len, reverse=True):
            if rest[:len(k)] == k:
                v = self.answers[k]
                return Result(*v) if isinstance(v, tuple) else Result(0, v, "")
        return Result(1, "", "no simulado")


class TestWifi(unittest.TestCase):
    def test_validar_host(self):
        for h in ("192.0.2.10", "198.51.100.1", "255.255.255.255", "0.0.0.0", "movil.local", "phone-1", "a"):
            self.assertTrue(wifi.validar_host(h), h)
        for h in ("", "256.1.1.1", "1.2.3", "1.2.3.4.5", "01.2.3.4", "-o", "-s.x", "1.2.3.4;rm -rf /", "a b", "x$(id)", "1.2.3.4\n",
                  "host_", "a..b", "a" * 254, "[::1]", "fe80::1", None, 5555, "ip:5555"):
            self.assertFalse(wifi.validar_host(h), repr(h))

    def test_validar_puerto(self):
        for p in (1, 5555, "5555", 65535, "00080"):
            self.assertTrue(wifi.validar_puerto(p), p)
        for p in (0, 65536, -1, "", "55a", "5555;id", " 5555", "1e3", True, 3.5, None):
            self.assertFalse(wifi.validar_puerto(p), repr(p))

    def test_plan_y_parse(self):
        pl = wifi.plan_wifi("192.0.2.10", "05556", "USB01")
        self.assertEqual(pl["objetivo"], "192.0.2.10:5556")
        self.assertEqual(pl["argv"], [["-s", "USB01", "tcpip", "5556"], ["connect", "192.0.2.10:5556"]])
        self.assertEqual(wifi.parse_objetivo("192.0.2.10"), ("192.0.2.10", 5555))
        self.assertEqual(wifi.plan_wifi("movil.local", tcpip=False)["comandos"], ["adb connect movil.local:5555"])
        for bad in ("192.0.2.10:0", "192.0.2.10:x", "-s:5555", "a b:1"):
            self.assertRaises(ValueError, wifi.parse_objetivo, bad)

    def test_conectar_normal_y_puerto(self):
        for port in (5555, 6000):
            fr = FakeRunner(("adb",), {("tcpip",): "restarting in TCP mode port: %d" % port, ("connect",): "connected to 192.0.2.10:%d" % port})
            r = wifi.conectar_wifi(fr, "/fake/bin/adb", "192.0.2.10", port, espera_s=0)
            self.assertTrue(r["conectado"] and r["ejecutado"]); self.assertEqual(r["objetivo"], "192.0.2.10:%d" % port)
            self.assertEqual([c["argv"][1:] for c in fr.calls], [["tcpip", str(port)], ["connect", "192.0.2.10:%d" % port]])
            self.assertEqual(llp.problems(r), [])

    def test_conectar_dry_run_no_ejecuta(self):
        fr = FakeRunner(("adb",))
        r = wifi.conectar_wifi(fr, "/fake/bin/adb", "192.0.2.10", 5555, dry_run=True)
        self.assertEqual(fr.calls, []); self.assertFalse(r["ejecutado"]); self.assertEqual(len(r["comandos"]), 2)
        self.assertIn("simulacion", r["resultado"])

    def test_conectar_invalidos_rechazados_sin_llamadas(self):
        for ip, port in (("1.2.3.4;reboot", 5555), ("192.0.2.10", 70000), ("-e", 5555), ("192.0.2.10", "5555 && id")):
            fr = FakeRunner(("adb",))
            r = wifi.conectar_wifi(fr, "/fake/bin/adb", ip, port, espera_s=0)
            self.assertEqual(fr.calls, [], ip); self.assertFalse(r["ejecutado"]); self.assertTrue(r["error"])

    def test_conectar_fallo_y_sin_tcpip(self):
        fr = FakeRunner(("adb",), {("connect",): (1, "failed to connect to '192.0.2.10:5555'", "")})
        r = wifi.conectar_wifi(fr, "/fake/bin/adb", "192.0.2.10", tcpip=False, intentos=2, espera_s=0)
        self.assertFalse(r["conectado"]); self.assertIn("failed", r["error"]); self.assertEqual(len(fr.calls), 2)
        self.assertTrue(all(c["argv"][1] == "connect" for c in fr.calls))


class TestBluetooth(unittest.TestCase):
    PAIRED = "Device 02:00:00:00:00:01 Mock Phone\nDevice 02:00:00:00:00:02 Mock Watch\n"
    ALLOWED = {("devices", "Paired"), ("paired-devices",), ("SPBluetoothDataType", "-json")}

    def assert_read_only(self, fr):
        for c in fr.calls:
            rest = tuple(c["argv"][1:])
            self.assertTrue(rest in self.ALLOWED or (len(rest) == 4 and "Get-PnpDevice -Class Bluetooth" in rest[3]), rest)

    def test_linux(self):
        fr = FakeRunner(("bluetoothctl",), {("devices", "Paired"): self.PAIRED})
        r = bluetooth_detect.detectar(fr, "linux")
        self.assertTrue(r["disponible"]); self.assertEqual([d["nombre"] for d in r["dispositivos"]], ["Mock Phone", "Mock Watch"])
        self.assertEqual(r["dispositivos"][0]["direccion"], "XX:XX:XX:XX:00:01")
        self.assertFalse(r["transferencia_datos"]); self.assertEqual(r["evidencia"], "E2"); self.assertEqual(llp.problems(r), [])
        self.assert_read_only(fr)
        r2 = bluetooth_detect.detectar(fr, "linux", mostrar_direcciones=True)
        self.assertEqual(r2["dispositivos"][1]["direccion"], "02:00:00:00:00:02")

    def test_linux_bluez_antiguo(self):
        fr = FakeRunner(("bluetoothctl",), {("devices", "Paired"): (1, "", "Invalid command"), ("paired-devices",): self.PAIRED})
        r = bluetooth_detect.detectar(fr, "linux")
        self.assertEqual(len(r["dispositivos"]), 2); self.assertEqual(r["comando"], "bluetoothctl paired-devices"); self.assert_read_only(fr)

    def test_macos(self):
        js = json.dumps({"SPBluetoothDataType": [{"device_connected": [{"Mock Phone": {"device_address": "02:00:00:00:00:01"}}],
                                                  "device_not_connected": [{"Mock Buds": {"device_address": "02-00-00-00-00-03"}}]}]})
        fr = FakeRunner(("system_profiler",), {("SPBluetoothDataType", "-json"): js})
        r = bluetooth_detect.detectar(fr, "macos")
        self.assertEqual([(d["nombre"], d["conectado"]) for d in r["dispositivos"]], [("Mock Phone", "si"), ("Mock Buds", "no")])
        self.assertEqual(r["dispositivos"][1]["direccion"], "XX:XX:XX:XX:00:03"); self.assert_read_only(fr)

    def test_windows(self):
        rows = [{"FriendlyName": "Radio", "InstanceId": "USB\\VID_1&PID_2\\x", "Status": "OK"},
                {"FriendlyName": "Mock Phone", "InstanceId": "BTHENUM\\{1}_LOCALMFG&0000\\7&1&020000000001_C00000000", "Status": "OK"}]
        for out, n in ((json.dumps(rows), 1), (json.dumps(rows[1]), 1), ("", 0)):
            fr = FakeRunner(("powershell",), {("-NoProfile",): out})
            r = bluetooth_detect.detectar(fr, "windows")
            self.assertEqual(len(r["dispositivos"]), n); self.assert_read_only(fr)
        self.assertEqual(r["disponible"], True)

    def test_sin_herramienta_o_adaptador(self):
        for so in ("linux", "macos", "windows"):
            r = bluetooth_detect.detectar(FakeRunner(()), so)
            self.assertFalse(r["disponible"]); self.assertEqual(r["dispositivos"], []); self.assertEqual(r["evidencia"], "E2")
            self.assertIn("PENDIENTE DE VERIFICACIÓN", " ".join(r["pendiente"])); self.assertEqual(llp.problems(r), [])
        r = bluetooth_detect.detectar(FakeRunner(("bluetoothctl",), {("devices",): (1, "", "No default controller available"),
                                                                    ("paired-devices",): (1, "", "No default controller available")}), "linux")
        self.assertFalse(r["disponible"]); self.assertEqual(r["dispositivos"], [])
        r = bluetooth_detect.detectar(FakeRunner(("system_profiler",), {("SPBluetoothDataType",): "{no json"}), "macos")
        self.assertFalse(r["disponible"]); self.assertIn("no reconocida", " ".join(r["pendiente"]))


class TestUSBMonitor(unittest.TestCase):
    A = {"adb:X1": {"fuente": "adb", "id": "X1", "estado": "device", "modelo": "M"}}

    def test_diff_basico(self):
        ev = usb_monitor.diff({}, self.A, "t")
        self.assertEqual([(e["evento"], e["id"]) for e in ev], [("connect", "X1")])
        self.assertEqual([e["evento"] for e in usb_monitor.diff(self.A, {}, "t")], ["disconnect"])
        self.assertEqual(usb_monitor.diff({}, {}, "t"), []); self.assertEqual(usb_monitor.diff(self.A, self.A, "t"), [])
        b = {"adb:X1": dict(self.A["adb:X1"], estado="unauthorized")}
        e = usb_monitor.diff(b, self.A, "t")[0]
        self.assertEqual((e["evento"], e["estado_anterior"], e["estado"]), ("cambio_estado", "unauthorized", "device"))

    def test_reconexion_y_vacios(self):
        snaps = iter([{}, self.A, {}, self.A, self.A])
        mon = usb_monitor.USBMonitor(FakeRunner(()), intervalo=0, snapshot_fn=lambda: next(snaps))
        got = []
        ev = mon.run(5, got.append)
        self.assertEqual([e["evento"] for e in ev], ["connect", "disconnect", "connect"]); self.assertEqual(ev, got)
        self.assertTrue(all(llp.problems(e) == [] for e in ev)); self.assertEqual(mon.backend, "sondeo")

    def test_fuentes_adb_ios_sysfs(self):
        tmp = tempfile.mkdtemp(prefix="aubo_sys_")
        try:
            os.makedirs(os.path.join(tmp, "1-1"))
            for f, v in (("idVendor", "18d1"), ("idProduct", "4ee7"), ("product", "Mock Phone")):
                open(os.path.join(tmp, "1-1", f), "w").write(v + "\n")
            os.makedirs(os.path.join(tmp, "usb1"))  # sin idVendor => se ignora
            old = os.environ.get("AUBO_SYSFS_USB"); os.environ["AUBO_SYSFS_USB"] = tmp
            fr = FakeRunner(("adb", "idevice_id"), {("devices", "-l"): "List of devices attached\nX1\tdevice usb:1-1 model:Mock_Phone\n\n", ("-l",): "UDID1\n"})
            snap = usb_monitor.USBMonitor(fr, so="linux", usar_pyudev=False).snapshot()
            self.assertEqual(sorted(snap), ["adb:X1", "ios:UDID1", "usb:1-1:18d1:4ee7"])
            self.assertEqual(snap["adb:X1"]["modelo"], "Mock Phone")
            for c in fr.calls:
                self.assertIn(tuple(c["argv"][1:]), {("devices", "-l"), ("-l",)})
        finally:
            if old is None:
                os.environ.pop("AUBO_SYSFS_USB", None)
            else:
                os.environ["AUBO_SYSFS_USB"] = old
            shutil.rmtree(tmp, ignore_errors=True)

    def test_macos_windows_usb(self):
        js = json.dumps({"SPUSBDataType": [{"_name": "Bus", "_items": [{"_name": "Mock Phone", "vendor_id": "0x18d1", "product_id": "0x4ee7", "location_id": "0x01100000"}]}]})
        snap = usb_monitor.USBMonitor(FakeRunner(("system_profiler",), {("SPUSBDataType",): js}), fuentes=["usb"], so="macos").snapshot()
        self.assertEqual([v["modelo"] for v in snap.values()], ["Mock Phone"])
        pnp = json.dumps({"FriendlyName": "Mock Phone", "InstanceId": "USB\\VID_18D1&PID_4EE7\\SERIALOCULTO", "Status": "OK"})
        snap = usb_monitor.USBMonitor(FakeRunner(("powershell",), {("-NoProfile",): pnp}), fuentes=["usb"], so="windows").snapshot()
        v = list(snap.values())[0]
        self.assertEqual(v["id"], "VID_18D1&PID_4EE7"); self.assertNotIn("SERIALOCULTO", json.dumps(snap))


class TestAdbtop(unittest.TestCase):
    def test_ausente(self):
        r = adbtop.informe(FakeRunner(()), "X1")
        self.assertFalse(r["disponible"]); self.assertTrue(r["sugerencia"]); self.assertFalse(r["ejecutado"]); self.assertEqual(llp.problems(r), [])

    def test_presente_y_dry_run(self):
        fr = FakeRunner(("adbtop",), {("devices",): '{"devices":[]}', ("snapshot", "-p"): '{"cpu":1}'})
        r = adbtop.informe(fr, "X1", "com.example.app", dry_run=True)
        self.assertTrue(r["disponible"]); self.assertFalse(r["ejecutado"]); self.assertEqual(fr.calls, [])
        self.assertEqual(r["comandos"], ["adbtop devices", "adbtop snapshot -p com.example.app"])
        r = adbtop.informe(fr, "X1", "com.example.app")
        self.assertTrue(r["ejecutado"]); self.assertEqual(r["codigo"], "0,0"); self.assertIn('{"cpu":1}', r["salida"])
        self.assertTrue(all(c["env"].get("ANDROID_SERIAL") == "X1" for c in fr.calls))
        self.assertEqual([tuple(c["argv"][1:]) for c in fr.calls], [("devices",), ("snapshot", "-p", "com.example.app")])

    def test_paquete_invalido(self):
        fr = FakeRunner(("adbtop",), {("devices",): "{}"})
        r = adbtop.informe(fr, "X1", "com.x;reboot")
        self.assertIn("no válido", r["error"]); self.assertEqual([tuple(c["argv"][1:]) for c in fr.calls], [("devices",)])


class TestConfigWifi(unittest.TestCase):
    def test_config_llp(self):
        root = os.path.dirname(HERE)
        for f in ("config_sync.json", "config_sync.example.json"):
            c = json.load(open(os.path.join(root, f), encoding="utf-8"))
            self.assertEqual((c["perfil_transporte"], c["wifi_ip"], c["wifi_puerto"]), ("usb", "", 5555), f)
            self.assertEqual(llp.problems(c), [], f)


class TestCliV31(MockEnv):
    def wifi_state(self):
        st = fx.state(fx.device("MOCKXIAOMI01")); st["wifi"] = {"192.0.2.10": {"de": "MOCKXIAOMI01"}}
        self.set_state(st)

    def test_wifi_connect_simulacion_y_confirmar(self):
        self.wifi_state()
        code, j = self.cli("wifi-connect", "--ip", "192.0.2.10")
        self.assertEqual(code, 0); self.assertFalse(j["transporte"]["ejecutado"]); self.assertEqual(j["clase"], "simulacion")
        self.assertFalse([c for c in self.calls() if c["argv"][:1] in (["tcpip"], ["connect"])])
        code, j = self.cli("wifi-connect", "--ip", "192.0.2.10", "--puerto", "5557", "--confirmar")
        self.assertEqual(code, 0); self.assertTrue(j["transporte"]["conectado"]); self.assertEqual(j["transporte"]["objetivo"], "192.0.2.10:5557")
        self.assertEqual(j["evidencia"], "E2"); self.assertIn("Bluetooth", j["nota"])

    def test_wifi_connect_invalido(self):
        for ip, port in (("192.0.2.10;id", "5555"), ("192.0.2.10", "0"), ("-s", "5555")):
            code, j = self.cli("wifi-connect", "--ip=" + ip, "--puerto=" + port, "--confirmar")
            self.assertEqual(code, 2, ip)
        self.assertFalse([c for c in self.calls() if c["argv"][:1] in (["tcpip"], ["connect"])])

    def test_wifi_connect_inalcanzable(self):
        code, j = self.cli("wifi-connect", "--ip", "198.51.100.7", "--confirmar")
        self.assertEqual(code, 3); self.assertFalse(j["transporte"]["conectado"])

    def test_plan_backup_wifi_y_perfil_wireless(self):
        self.wifi_state()
        code, j = self.cli("plan-backup", "--wifi", "192.0.2.10", "--origen", "/sdcard/DCIM", "--destino", self.tmp)
        self.assertEqual(code, 3); self.assertFalse(j["transporte"]["ejecutado"])   # simulación: sin conexión
        cfgp = os.path.join(self.tmp, "cfg.json")
        json.dump({"perfil_transporte": "wireless", "wifi_ip": "192.0.2.10", "wifi_puerto": 5555}, open(cfgp, "w"))
        code, j = self.cli("plan-backup", "--profile", "wireless", "--config", cfgp, "--origen", "/sdcard/DCIM", "--destino", self.tmp, "--confirmar")
        self.assertEqual(code, 0); self.assertTrue(j["transporte"]["conectado"]); self.assertEqual(j["resultado"]["errores"], [])
        self.assertTrue(os.path.isdir(os.path.join(self.tmp, "Mock_Redmi_Note_192.0.2.10_5555")))
        json.dump({"perfil_transporte": "wireless", "wifi_ip": "", "wifi_puerto": 5555}, open(cfgp, "w"))
        code, j = self.cli("dispositivos", "--transporte", "wireless", "--config", cfgp)
        self.assertEqual(code, 2)

    def test_diag_wifi_adbtop(self):
        self.wifi_state()
        code, j = self.cli("diag", "--wifi", "192.0.2.10:5555", "--adbtop")
        self.assertEqual(code, 0); self.assertEqual(j["transporte"]["objetivo"], "192.0.2.10:5555")
        self.assertFalse(j["adbtop"]["disponible"]); self.assertTrue(j["adbtop"]["sugerencia"]); self.assertTrue(j["solo_lectura"])
        os.symlink(os.path.join(MOCKS, "bt_mock.py"), os.path.join(self.bin, "adbtop"))
        code, j = self.cli("diag", "--id", "MOCKXIAOMI01", "--adbtop", "--adbtop-paquete", "com.example.app", "--dry-run")
        self.assertTrue(j["adbtop"]["disponible"]); self.assertFalse(j["adbtop"]["ejecutado"])
        code, j = self.cli("diag", "--id", "MOCKXIAOMI01", "--adbtop", "--adbtop-paquete", "com.example.app")
        self.assertTrue(j["adbtop"]["ejecutado"]); self.assertIn("MOCKXIAOMI01", j["adbtop"]["salida"])
        self.assertFalse([c for c in self.calls() if c.get("mutating")])

    def test_bt_detect_cli(self):
        with open(os.environ["AUBO_BT_STATE"], "w") as f:
            json.dump({"paired": [{"nombre": "Mock Phone", "mac": "02:00:00:00:00:01"}]}, f)
        code, j = self.cli("bt-detect", "--so", "linux")
        self.assertEqual(code, 0); self.assertEqual(j["dispositivos"][0]["nombre"], "Mock Phone"); self.assertFalse(j["transferencia_datos"])
        with open(os.environ["AUBO_BT_STATE"], "w") as f:
            json.dump({"fail": True}, f)
        code, j = self.cli("bt-detect", "--so", "linux")
        self.assertEqual(code, 0); self.assertFalse(j["disponible"]); self.assertEqual(j["dispositivos"], [])

    def test_monitor_cli(self):
        buf = io.StringIO()
        with redirect_stdout(buf):
            code = cli.main(["monitor", "--once", "--fuentes", "adb,ios", "--sin-pyudev"])
        lines = [json.loads(x) for x in buf.getvalue().splitlines()]
        self.assertEqual(code, 0)
        self.assertEqual(sorted(x["id"] for x in lines if x["tipo"] == "aubo-monitor-evento"), ["MOCKUDID01", "MOCKUDID02", "MOCKXIAOMI01"])
        self.assertEqual(lines[-1]["eventos"], 3); self.assertEqual(lines[-1]["evidencia"], "E2")
        self.assertTrue(all(llp.problems(x) == [] for x in lines))


class TestRepoHygiene(unittest.TestCase):
    def test_no_private_data_and_headers(self):
        import re, socket
        root = os.path.dirname(HERE)
        pats = [re.compile(rb"[A-Za-z]:\\Users\\[A-Za-z0-9]"), re.compile(rb"[\w.+-]+@[\w-]+\.[A-Za-z]{2,}"),
                re.compile(re.escape(socket.gethostname().encode()))]
        for d, ds, fs in os.walk(root):
            ds[:] = [x for x in ds if x not in (".git", "__pycache__", ".pytest_cache")]
            for f in fs:
                with open(os.path.join(d, f), "rb") as fh:
                    data = fh.read()
                for pat in pats:
                    self.assertIsNone(pat.search(data), "%s contiene posible dato privado (%s)" % (f, pat.pattern))
                if f.endswith((".py", ".yml", ".md", ".json")) and f != "LICENSE":
                    self.assertIn("Lázaro López Paz".encode(), data, f)

if __name__ == "__main__":
    unittest.main(verbosity=2)
