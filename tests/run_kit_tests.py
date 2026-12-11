#!/usr/bin/env python3
"""run_kit_tests.py - Simulated, READ-ONLY test-suite for android-usb-backup-optimizer.

Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
Evidence class of every result: E2 (simulación) / E3_software. No real device, no real USB, no cloud.
The kit directory is never written: all outputs go to $AUBO_WORK (default <TMPDIR>/aubo-test-work).
Uso: python tests/run_kit_tests.py   (PWSH=/ruta/a/pwsh opcional; exit 1 si hay cualquier FAIL o SKIPPED)
"""
import hashlib, json, os, re, shutil, subprocess, sys, time
sys.dont_write_bytecode = True  # no dejar __pycache__ dentro del repositorio
from datetime import datetime, timedelta

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import kit_fixtures as fx  # noqa: E402

KIT = os.environ.get("AUBO_KIT_DIR", os.path.dirname(HERE))  # raíz del repositorio (tests/..)
WORK = os.environ.get("AUBO_WORK", os.path.join(os.environ.get("TMPDIR", "/tmp"), "aubo-test-work"))
PWSH = os.environ.get("PWSH") or shutil.which("pwsh") or "pwsh"
MOCKS = os.path.join(HERE, "mocks")
RESULTS = []
# v3.0: los 40 hallazgos de la línea base v2 (2026-12-11) están corregidos (BUG-01..BUG-13): ningún FAIL es aceptable.
KNOWN_GAPS = set()
KNOWN_GAPS_V2_CORREGIDOS = set(['apl_manifiesto_llp', 'apl_no_tocar_falso_positivo_rro', 'apl_no_tocar_pixel_aosp', 'apl_no_tocar_samsung_oneui', 'ars_exit_sin_dispositivo', 'ars_manifest_llp', 'ars_rutas_por_defecto_fuera_del_kit', 'bs_ps1_colision_nombres', 'bs_ps1_error_listado_exit', 'bs_ps1_exit_sin_dispositivo', 'bs_ps1_incremental_mismo_tamano', 'bs_ps1_rclone_fallo_exit', 'bs_sh_colision_nombres', 'bs_sh_error_listado_exit', 'bs_sh_exit_sin_dispositivo', 'bs_sh_incremental_mismo_tamano', 'bs_sh_rclone_fallo_exit', 'diag_evidencia_formato', 'diag_generic_android_llp', 'diag_generic_android_perfil_oem', 'diag_pixel_aosp_llp', 'diag_pixel_aosp_perfil_oem', 'diag_samsung_oneui_llp', 'diag_samsung_oneui_perfil_oem', 'diag_xiaomi_hyperos_llp', 'inst_log_junto_al_script', 'resp_llp', 'rev_manifiesto_confirmar', 'rev_respaldo_appops_bucket_permisos', 'rev_respaldo_paquetes', 'static_ps_autovar_adb-rclone-sync.ps1', 'static_ps_autovar_respaldo_redmi.ps1', 'verificar_ps1_conectado_llp_sin_null', 'verificar_ps1_no_autorizado_llp_sin_null', 'verificar_ps1_privacidad_hostname', 'verificar_ps1_rclone_detectado', 'verificar_sh_conectado_llp_sin_null', 'verificar_sh_no_autorizado_llp_sin_null', 'verificar_sh_privacidad_hostname', 'verificar_sh_rclone_detectado'])


def rec(tid, area, script, desc, ok, code="", expected="", observed="", finding="", skipped=False):
    RESULTS.append({"id": tid, "area": area, "script": script, "descripcion": desc,
                    "resultado": "SKIPPED" if skipped else ("PASS" if ok else "FAIL"),
                    "exit_code": "" if code == "" else int(code), "esperado": str(expected),
                    "observado": str(observed)[:400], "hallazgo": finding, "evidencia": "E2"})


def tree_hash(root):
    h = {}
    for d, ds, fs in os.walk(root):
        ds[:] = [x for x in ds if x != "__pycache__"]
        for f in fs:
            p = os.path.join(d, f)
            with open(p, "rb") as fh:
                h[os.path.relpath(p, root)] = hashlib.sha256(fh.read()).hexdigest()
    return h


def mkbin(name, tools):
    b = os.path.join(WORK, "bin_" + name)
    os.makedirs(b, exist_ok=True)
    alias = {"adbtop": "bt_mock.py", "bluetoothctl": "bt_mock.py"}  # v3.1
    for t in tools:
        dst = os.path.join(b, t)
        if not os.path.exists(dst):
            os.symlink(os.path.join(MOCKS, alias.get(t, t + "_mock.py")), dst)
    return b


class Env:
    def __init__(self, name, st, tools=("adb", "rclone"), remotes="gdrive", rclone_exit="0"):
        self.dir = os.path.join(WORK, name)
        shutil.rmtree(self.dir, ignore_errors=True)
        os.makedirs(os.path.join(self.dir, "home"))
        self.state = os.path.join(self.dir, "state.json")
        self.log = os.path.join(self.dir, "calls.jsonl")
        self.write_state(st)
        self.bin = mkbin("_".join(tools) or "none", tools)
        self.env = {"PATH": self.bin + ":/usr/bin:/bin", "HOME": os.path.join(self.dir, "home"),
                    "AUBO_MOCK_STATE": self.state, "AUBO_MOCK_LOG": self.log, "AUBO_RCLONE_REMOTES": remotes,
                    "AUBO_RCLONE_EXIT": rclone_exit, "AUBO_DATA_DIR": os.path.join(self.dir, "datos"), "LANG": "C.UTF-8", "TERM": "dumb",
                    "DOTNET_CLI_TELEMETRY_OPTOUT": "1", "POWERSHELL_TELEMETRY_OPTOUT": "1"}

    def write_state(self, st):
        with open(self.state, "w", encoding="utf-8") as f:
            json.dump(st, f)

    def read_state(self):
        with open(self.state, encoding="utf-8") as f:
            return json.load(f)

    def calls(self):
        if not os.path.exists(self.log):
            return []
        with open(self.log, encoding="utf-8") as f:
            return [json.loads(x) for x in f if x.strip()]

    def clear_log(self):
        if os.path.exists(self.log):
            os.remove(self.log)

    def mut(self):
        return [c["shell"] for c in self.calls() if c.get("mutating")]

    def p(self, *a):
        return os.path.join(self.dir, *a)

    def sh(self, script, *args, cwd=None):
        return run(["bash", os.path.join(KIT, script)] + list(args), self.env, cwd or self.dir)

    def ps(self, script, *args, cwd=None, kit=None):
        return run([PWSH, "-NoProfile", "-NonInteractive", "-File", os.path.join(kit or KIT, script)] + list(args), self.env, cwd or self.dir)


def run(cmd, env, cwd):
    p = subprocess.run(cmd, env=env, cwd=cwd, capture_output=True, text=True, timeout=300)
    return p.returncode, p.stdout + p.stderr


def count_nulls(o):
    if o is None:
        return 1
    if isinstance(o, dict):
        return sum(count_nulls(v) for v in o.values())
    if isinstance(o, list):
        return sum(count_nulls(v) for v in o)
    return 0


def load_json(path):
    with open(path, encoding="utf-8-sig") as f:
        return json.load(f)


def files_under(root):
    out = []
    for d, _, fs in os.walk(root):
        for f in fs:
            out.append(os.path.relpath(os.path.join(d, f), root))
    return sorted(out)


def sync_cfg(env, dest, rclone=None, origenes=None):
    cfg = {"destino_local": dest, "origenes": origenes or [
        {"categoria": "DCIM", "ruta": "/sdcard/DCIM"}, {"categoria": "Documents", "ruta": "/sdcard/Documents"},
        {"categoria": "Download", "ruta": "/sdcard/Download"}],
        "rclone": rclone or {"habilitado": False, "remoto": "NOMBRE_REMOTO", "carpeta_remota": "AndroidUSB-Backups"}}
    path = env.p("cfg_%d.json" % (len(os.listdir(env.dir))))
    with open(path, "w", encoding="utf-8") as f:
        json.dump(cfg, f)
    return path


def manifest(dest):
    ms = sorted([os.path.join(dest, x) for x in os.listdir(dest) if x.startswith("manifest_")], key=os.path.getmtime)
    return load_json(ms[-1]) if ms else {}

# ---------------------------------------------------------------- static

def t_static():
    ps1 = sorted(os.path.join(d, f) for d, _, fs in os.walk(KIT) for f in fs if f.endswith(".ps1"))
    sh = sorted(os.path.join(d, f) for d, _, fs in os.walk(KIT) for f in fs if f.endswith(".sh"))
    js = sorted(os.path.join(d, f) for d, _, fs in os.walk(KIT) for f in fs if f.endswith(".json"))
    script = (r"$ErrorActionPreference='Stop'; $out=@(); foreach($f in $args){ $t=$null;$e=$null; "
              r"$ast=[System.Management.Automation.Language.Parser]::ParseFile($f,[ref]$t,[ref]$e); "
              r"$auto=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.AssignmentStatementAst] -and "
              r"$n.Left -is [System.Management.Automation.Language.VariableExpressionAst] -and "
              r"@('args','input','matches','profile','pid','host','error','home') -contains $n.Left.VariablePath.UserPath.ToLower()},$true) | ForEach-Object { $_.Left.VariablePath.UserPath + '@' + $_.Extent.StartLineNumber }); "
              r"$params=@($ast.FindAll({param($n) $n -is [System.Management.Automation.Language.ParameterAst] -and @('profile','args','input') -contains $n.Name.VariablePath.UserPath.ToLower()},$true) | ForEach-Object { 'param:' + $_.Name.VariablePath.UserPath }); "
              r"$out += [ordered]@{ file=[IO.Path]::GetFileName($f); errors=@($e).Count; automatic=@($auto + $params) } }; $out | ConvertTo-Json -Compress -Depth 4")
    helper = os.path.join(WORK, "ast_check.ps1")
    with open(helper, "w", encoding="utf-8") as fh:
        fh.write(script)
    p = subprocess.run([PWSH, "-NoProfile", "-NonInteractive", "-File", helper] + ps1, capture_output=True, text=True)
    rec("static_ps_ast_runner", "static", "*.ps1", "Analizador AST ejecutado sobre todos los .ps1", p.returncode == 0 and bool(p.stdout.strip()), p.returncode, 0, (p.stderr or "ok")[:200])
    data = json.loads(p.stdout) if p.stdout.strip() else []
    data = data if isinstance(data, list) else [data]
    for d in data:
        rec("static_ps_ast_" + d["file"], "static", d["file"], "PowerShell AST parse (0 errores)", d["errors"] == 0, "", "0 errores", "%d errores" % d["errors"])
        auto = d["automatic"] if isinstance(d["automatic"], list) else [d["automatic"]]
        if True:  # v3.0: se registra siempre (PASS si no hay asignaciones)
            rec("static_ps_autovar_" + d["file"], "static", d["file"], "No reasignar variables automáticas de PowerShell",
                not auto, "", "sin asignaciones", ",".join(auto) or "ninguna",
                "Asigna/declara variable automática (%s): funciona pero PSScriptAnalyzer lo marca (PSAvoidAssignmentToAutomaticVariable); renombrar." % ",".join(auto) if auto else "")
    nobom = []
    for f in ps1:
        with open(f, "rb") as fh:
            b = fh.read()
        if any(x > 127 for x in b) and not b.startswith(b"\xef\xbb\xbf"):
            nobom.append(os.path.relpath(f, KIT))
    rec("static_ps_utf8_bom", "static", "*.ps1", "Los .ps1 con acentos llevan BOM UTF-8 (Windows PowerShell 5.1 los lee bien)", not nobom, "", "todos con BOM", ",".join(nobom) or "ok")
    for f in sh:
        c, o = run(["bash", "-n", f], dict(os.environ), WORK)
        rec("static_bash_n_" + os.path.basename(f), "static", os.path.basename(f), "bash -n", c == 0, c, 0, o.strip() or "ok")
    for f in js:
        try:
            load_json(f); ok = True; o = "ok"
        except Exception as e:  # noqa
            ok = False; o = str(e)
        rec("static_json_" + os.path.relpath(f, KIT).replace("/", "_"), "static", os.path.relpath(f, KIT), "JSON parse", ok, "", "válido", o)
    for cf in ("config_sync.json", "config_sync.example.json"):
        cj = load_json(os.path.join(KIT, cf))
        rec("static_config_wifi_" + cf.replace(".", "_"), "llp", cf, "Config v3.1: perfil_transporte/wifi_ip/wifi_puerto, sin null, wifi_ip vacío (sin IP privada)",
            (cj.get("perfil_transporte"), cj.get("wifi_ip"), cj.get("wifi_puerto")) == ("usb", "", 5555) and count_nulls(cj) == 0, "", "usb/''/5555",
            (cj.get("perfil_transporte"), cj.get("wifi_ip"), cj.get("wifi_puerto")))
    rec("static_counts", "static", "*", "Inventario v3.0: 10 .ps1 / 3 .sh / 5 .json", (len(ps1), len(sh), len(js)) == (10, 3, 5), "",
        "10/3/5", "%d/%d/%d" % (len(ps1), len(sh), len(js)))
    pys = sorted(os.path.join(d, f) for d, _, fs in os.walk(KIT) for f in fs if f.endswith(".py"))
    bad = []
    for f in pys:
        with open(f, encoding="utf-8") as fh:
            src = fh.read()
        try:
            compile(src, f, "exec")
        except SyntaxError as ex:  # noqa
            bad.append("%s: %s" % (os.path.relpath(f, KIT), ex))
    rec("static_py_compile", "static", "*.py", "Compilación de todos los .py (%d)" % len(pys), not bad and len(pys) > 0, "", "0 errores", "; ".join(bad) or "ok")

# ---------------------------------------------------------------- verificar_entorno

def t_verificar():
    # Escala LLP v3.0: adb simulado => E2 (nunca E4-E6); sin móvil autorizado => E1; sin adb => E0
    cases = [("conectado", fx.state(fx.device("MOCKXIAOMI01")), ("adb", "rclone"), "gdrive", "E2", 1, 1),
             ("no_autorizado", fx.state(fx.device("MOCKUNAUTH01", state="unauthorized")), ("adb", "rclone"), "gdrive", "E1", 1, 0),
             ("sin_dispositivo", fx.state(), ("adb", "rclone"), "gdrive", "E1", 0, 0),
             ("sin_adb", fx.state(), ("rclone",), "gdrive", "E0", 0, 0)]
    for lang in ("sh", "ps1"):
        if lang == "ps1" and not os.path.exists(PWSH):
            rec("verificar_ps1", "verificar_entorno", "verificar_entorno.ps1", "pwsh no disponible", True, skipped=True); continue
        for name, st, tools, rem, ev, ndet, nauth in cases:
            e = Env("ver_%s_%s" % (lang, name), st, tools, rem)
            out = e.p("out"); os.makedirs(out)
            c, o = e.sh("verificar_entorno.sh", "-o", out) if lang == "sh" else e.ps("verificar_entorno.ps1", "-Salida", out)
            js = [x for x in os.listdir(out) if x.startswith("estado_usb_")]
            j = load_json(os.path.join(out, js[0])) if js else {}
            got = (j.get("evidencia"), j.get("resumen", {}).get("dispositivos_detectados"), j.get("resumen", {}).get("dispositivos_autorizados"))
            rec("verificar_%s_%s" % (lang, name), "verificar_entorno", "verificar_entorno." + lang,
                "Diagnóstico con mock adb: %s" % name, c == 0 and got == (ev, ndet, nauth), c, "exit 0, %s/%d/%d" % (ev, ndet, nauth), "%s" % (got,))
            nn = count_nulls(j)
            rec("verificar_%s_%s_llp_sin_null" % (lang, name), "llp", "verificar_entorno." + lang, "JSON de estado sin null (regla LLP)",
                nn == 0, c, "0 null", "%d null" % nn, "Emite null en bateria/almacenamiento (jnum_or_null / $null) cuando no hay dato." if nn else "")
            if name == "conectado":
                hn = j.get("host", {}).get("nombre", "")
                rec("verificar_%s_privacidad_hostname" % lang, "privacidad", "verificar_entorno." + lang,
                    "El JSON no debería incluir el nombre del host si se comparte públicamente", hn == "", c, "host.nombre vacío u opcional",
                    "host.nombre presente (%d caracteres)" % len(hn), "Incluye hostname del PC en el JSON; ofrecer opción -Anonimizar.")
        # rclone variants: does the script report rclone at all?
        outs = []
        for tools, rem in ((("adb", "rclone"), "gdrive"), (("adb", "rclone"), ""), (("adb",), "")):
            e = Env("ver_%s_rclone_%s_%s" % (lang, "_".join(tools), rem or "none"), fx.state(fx.device("MOCKXIAOMI01")), tools, rem)
            out = e.p("out"); os.makedirs(out)
            c, o = e.sh("verificar_entorno.sh", "-o", out) if lang == "sh" else e.ps("verificar_entorno.ps1", "-Salida", out)
            j = load_json(os.path.join(out, os.listdir(out)[0]))
            rj = j.get("rclone", {})
            outs.append(("rclone" in j, c, (rj.get("presente"), rj.get("remoto_configurado"))))
        exp_rc = [(True, True), (True, False), (False, False)]
        rec("verificar_%s_rclone_detectado" % lang, "verificar_entorno", "verificar_entorno." + lang,
            "Mock rclone (con remoto / sin remoto / ausente) se refleja en el estado", all(x[0] for x in outs) and [x[2] for x in outs] == exp_rc and all(x[1] == 0 for x in outs), outs[0][1],
            "clave rclone en JSON; presente/remoto=%s" % exp_rc, "clave rclone presente en %d/3 variantes; presente/remoto=%s; exit=%s" % (sum(x[0] for x in outs), [x[2] for x in outs], [x[1] for x in outs]),
            "verificar_entorno no comprueba rclone ni el remoto: el estado no distingue las 3 variantes (gap).")
    e = Env("ver_sh_badopt", fx.state())
    c, o = e.sh("verificar_entorno.sh", "--xyz")
    rec("verificar_sh_opcion_desconocida", "exit_codes", "verificar_entorno.sh", "Opción desconocida", c == 2, c, 2, o.strip())
    # BUG-12: sin -o, el estado va a la carpeta de datos del usuario (nunca dentro del kit)
    e = Env("ver_sh_defecto", fx.state(fx.device("MOCKXIAOMI01")))
    before = tree_hash(KIT)
    c, o = e.sh("verificar_entorno.sh")
    dd = os.path.join(e.env["AUBO_DATA_DIR"], "estados")
    got = [x for x in os.listdir(dd) if x.startswith("estado_usb_")] if os.path.isdir(dd) else []
    rec("verificar_sh_salida_por_defecto_fuera_del_kit", "seguridad_host", "verificar_entorno.sh", "Sin -o: estado en la carpeta de datos, kit intacto",
        c == 0 and len(got) == 1 and tree_hash(KIT) == before, c, "1 estado en datos/estados, kit sin cambios", "estados=%d kit_igual=%s" % (len(got), tree_hash(KIT) == before))

# ---------------------------------------------------------------- backup_sync (sh / ps1)

def backup_run(lang, e, *args):
    return e.sh("backup_sync.sh", *args) if lang == "sh" else e.ps("backup_sync.ps1", *[
        {"-c": "-Config", "-n": "-DryRun", "-s": "-Serial"}.get(a, a) for a in args])


def t_backup_sync():
    for lang in ("sh", "ps1"):
        S = "backup_sync." + lang
        e = Env("bs_%s_main" % lang, fx.state(fx.device("MOCKXIAOMI01")))
        dest = e.p("dest"); cfg = sync_cfg(e, dest)
        # dry-run on empty destination
        c, o = backup_run(lang, e, "-c", cfg, "-n")
        data = [f for f in files_under(dest) if not f.startswith("manifest_")] if os.path.isdir(dest) else []
        pulls = [x for x in e.calls() if x["argv"][:1] == ["pull"]]
        m = manifest(dest)
        rec("bs_%s_dryrun" % lang, "dry_run", S, "DryRun: 0 escrituras de datos, 0 pulls, reporte dry-run", c == 0 and not data and not pulls and m.get("dry_run") is True and m["totales"]["copiados"] == 10,
            c, "exit 0, 0 archivos, 0 pull, copiados(previstos)=10", "archivos=%d pull=%d previstos=%s" % (len(data), len(pulls), m.get("totales", {}).get("copiados")),
            "DryRun igualmente crea la carpeta destino y escribe manifest_*.json (escritura local mínima, no de datos)." )
        rec("bs_%s_dryrun_sin_mutaciones" % lang, "seguridad_movil", S, "Ningún comando mutante en el móvil", not e.mut(), c, "0", len(e.mut()))
        # run 1
        e.clear_log()
        c, o = backup_run(lang, e, "-c", cfg)
        m = manifest(dest); t = m.get("totales", {})
        devdir = os.path.join(dest, "Mock_Redmi_Note_MOCKXIAOMI01")
        names = files_under(devdir) if os.path.isdir(devdir) else []
        exp_names = ["DCIM/Camera/IMG_0001.jpg", "DCIM/Camera/foto con espacio.jpg", "DCIM/Camera/sub dir/clip.mp4",
                     "Documents/CON.txt" if False else "Documents/_CON.txt", "Documents/bad_name_.txt", "Documents/dup.txt",
                     "Documents/espacio final_", "Documents/punto final_", "Download/big.bin", "Download/dup.txt"]
        rec("bs_%s_full_pull" % lang, "incremental", S, "Run 1: copia completa (10 archivos)", c == 0 and t.get("copiados") == 10 and t.get("errores") == 0,
            c, "copiados=10 errores=0", "copiados=%s errores=%s" % (t.get("copiados"), t.get("errores")))
        rec("bs_%s_nombres_windows" % lang, "nombres", S, "Saneado de nombres (espacios, punto/espacio final, < > : ? *, CON)", sorted(names) == sorted(exp_names),
            c, ";".join(sorted(exp_names)), ";".join(names))
        warns = sum(len(d.get("avisos", [])) for d in m.get("dispositivos", []))
        rec("bs_%s_avisos_renombrado" % lang, "nombres", S, "4 avisos de nombre adaptado", warns == 4, c, 4, warns)
        nn = count_nulls(m)
        rec("bs_%s_manifest_llp" % lang, "llp", S, "Manifiesto sin null", nn == 0, c, 0, nn)
        rec("bs_%s_sin_mutaciones" % lang, "seguridad_movil", S, "Solo devices/getprop/find/pull", not e.mut() and all(
            x["argv"][0] in ("devices", "shell", "pull", "version") for x in e.calls()), c, "0 mutantes", len(e.mut()))
        # run 2 unchanged
        e.clear_log()
        c, o = backup_run(lang, e, "-c", cfg)
        t = manifest(dest).get("totales", {})
        pulls = [x for x in e.calls() if x["argv"][:1] == ["pull"]]
        rec("bs_%s_incremental_sin_cambios" % lang, "incremental", S, "Run 2 sin cambios: incremental por tamaño omite 10, 0 pulls",
            c == 0 and t.get("omitidos_mismo_tamano") == 10 and t.get("copiados") == 0 and not pulls, c, "omitidos=10 copiados=0 pull=0",
            "omitidos=%s copiados=%s pull=%d" % (t.get("omitidos_mismo_tamano"), t.get("copiados"), len(pulls)))
        # run 3: modified(size), new file, same-size modification
        st = e.read_state(); f = st["devices"][0]["files"]
        f["/sdcard/DCIM/Camera/IMG_0001.jpg"] = "JPEGDATA-0001-MODIFICADO"
        f["/sdcard/DCIM/Camera/IMG_0002.jpg"] = "NUEVO"
        f["/sdcard/Documents/dup.txt"] = "DUPLICATE-CONTENT"  # same length, different content
        e.write_state(st); e.clear_log()
        c, o = backup_run(lang, e, "-c", cfg)
        t = manifest(dest).get("totales", {})
        rec("bs_%s_incremental_nuevo_modificado" % lang, "incremental", S, "Run 3: 1 nuevo + 1 cambiado de tamaño",
            c == 0 and t.get("copiados") == 1 and t.get("actualizados") == 1 and t.get("omitidos_mismo_tamano") == 9, c,
            "copiados=1 actualizados=1 omitidos=9", "copiados=%s actualizados=%s omitidos=%s" % (t.get("copiados"), t.get("actualizados"), t.get("omitidos_mismo_tamano")))
        with open(os.path.join(devdir, "Documents", "dup.txt"), encoding="utf-8") as fh:
            local0 = fh.read()
        rec("bs_%s_incremental_tamano_compatible" % lang, "incremental", S, "Modo por defecto 'tamano' (compatible v2): mismo tamaño se omite",
            local0 != "DUPLICATE-CONTENT", c, "copia local sin cambios", "copia local=%r" % local0)
        # modo tamano_mtime: el móvil informa una fecha nueva para dup.txt
        st = e.read_state(); st["devices"][0].setdefault("mtimes", {})["/sdcard/Documents/dup.txt"] = 1800000000
        e.write_state(st); e.clear_log()
        c, o = backup_run(lang, e, "-c", cfg, "-m" if lang == "sh" else "-Modo", "tamano_mtime")
        t = manifest(dest).get("totales", {})
        with open(os.path.join(devdir, "Documents", "dup.txt"), encoding="utf-8") as fh:
            local = fh.read()
        rec("bs_%s_incremental_mismo_tamano" % lang, "incremental", S, "Modo tamano_mtime: cambio con MISMO tamaño y fecha nueva se detecta",
            local == "DUPLICATE-CONTENT" and t.get("actualizados") == 1 and t.get("omitidos_mismo_tamano") == 10 and manifest(dest).get("modo_incremental") == "tamano_mtime",
            c, "actualizados=1 omitidos=10, copia local actualizada", "copia local=%r totales=%s" % (local, t),
            "Incremental solo por tamaño: un archivo editado con el mismo tamaño NO se actualiza (gap; proponer tamaño+mtime o hash opcional).")
        # collision of win-safe names
        e2 = Env("bs_%s_colision" % lang, fx.state(fx.device("MOCKXIAOMI01", files={"/sdcard/Documents/colision.": "AAA", "/sdcard/Documents/colision ": "BBBBBB"})))
        dest2 = e2.p("dest"); cfg2 = sync_cfg(e2, dest2, origenes=[{"categoria": "Documents", "ruta": "/sdcard/Documents"}])
        backup_run(lang, e2, "-c", cfg2)
        c, o = backup_run(lang, e2, "-c", cfg2)
        t = manifest(dest2).get("totales", {})
        loc2 = files_under(dest2 + "/Mock_Redmi_Note_MOCKXIAOMI01")
        sys.path.insert(0, KIT)
        from aubo_core.paths import resolve_collisions  # noqa: E402
        exp2 = sorted("Documents/" + v for v in resolve_collisions(["colision.", "colision "]).values())
        rec("bs_%s_colision_nombres" % lang, "nombres", S, "'colision.' y 'colision ' no colisionan en la copia local (sufijo hash idéntico a aubo_core)",
            t.get("actualizados") == 0 and t.get("omitidos_mismo_tamano") == 2 and loc2 == exp2, c, "2 archivos distintos, run 2 estable", "run2 actualizados=%s; archivos locales=%s" % (t.get("actualizados"), files_under(dest2 + "/Mock_Redmi_Note_MOCKXIAOMI01")),
            "Ambos nombres se mapean a 'colision_': uno pisa al otro y cada ejecución vuelve a 'actualizar' (pérdida de una copia local).")
        # listing error
        e3 = Env("bs_%s_origen_inexistente" % lang, fx.state(fx.device("MOCKXIAOMI01")))
        dest3 = e3.p("dest"); cfg3 = sync_cfg(e3, dest3, origenes=[{"categoria": "X", "ruta": "/sdcard/NoExiste"}])
        c, o = backup_run(lang, e3, "-c", cfg3)
        t = manifest(dest3).get("totales", {})
        rec("bs_%s_error_listado_exit" % lang, "exit_codes", S, "Error de listado => exit 2", c == 2 and t.get("errores") == 1, c,
            "exit 2, errores=1", "exit=%d errores=%s" % (c, t.get("errores")), "Errores de ADB solo quedan en el manifiesto; el script sale con 0 (gap para tareas programadas).")
        # exit codes
        e4 = Env("bs_%s_exit" % lang, fx.state())
        c, o = backup_run(lang, e4, "-c", e4.p("noexiste.json"))
        rec("bs_%s_exit_sin_config" % lang, "exit_codes", S, "Config inexistente", c == 1, c, 1, o.strip()[-160:])
        e5 = Env("bs_%s_exit_noadb" % lang, fx.state(), tools=("rclone",))
        c, o = backup_run(lang, e5, "-c", sync_cfg(e5, e5.p("dest")))
        rec("bs_%s_exit_sin_adb" % lang, "exit_codes", S, "adb ausente", c == 1, c, 1, o.strip()[-160:])
        e6 = Env("bs_%s_exit_nodev" % lang, fx.state())
        c, o = backup_run(lang, e6, "-c", sync_cfg(e6, e6.p("dest")))
        rec("bs_%s_exit_sin_dispositivo" % lang, "exit_codes", S, "Sin dispositivo => exit 3", c == 3, c, 3,
            c, "Sin móvil autorizado sale con 0 (solo 'pendiente' en manifiesto): gap para monitoreo.")
        e7 = Env("bs_%s_unauth" % lang, fx.state(fx.device("MOCKUNAUTH01", state="unauthorized")))
        d7 = e7.p("dest"); c, o = backup_run(lang, e7, "-c", sync_cfg(e7, d7))
        pend = " ".join(manifest(d7).get("pendiente", []))
        rec("bs_%s_unauthorized" % lang, "adb_mock", S, "Dispositivo unauthorized no se respalda, queda en pendiente y sale con 3", "unauthorized" in pend and c == 3, c, "pendiente menciona unauthorized; exit 3", pend[:200])
        bad = e7.p("bad.json")
        with open(bad, "w") as fh:
            fh.write("{no json")
        c, o = backup_run(lang, e7, "-c", bad)
        rec("bs_%s_exit_config_invalida" % lang, "exit_codes", S, "Config JSON inválida", c == 1, c, 1, o.strip()[-160:])
        if lang == "sh":
            c, o = backup_run(lang, e7, "--zzz")
            rec("bs_sh_exit_opcion_desconocida", "exit_codes", S, "Opción desconocida", c == 2, c, 2, o.strip())
        # rclone profiles
        rc_cases = [("rclone_ausente", ("adb",), "gdrive", "gdrive", [], "rclone no instalado"),
                    ("remoto_placeholder", ("adb", "rclone"), "gdrive", "NOMBRE_REMOTO", [], "falta nombre del remoto"),
                    ("remoto_no_configurado", ("adb", "rclone"), "otro", "gdrive", [], "no está configurado"),
                    ("dry_run", ("adb", "rclone"), "gdrive", "gdrive", ["-n"], "dry-run: se ejecutaría rclone copy"),
                    ("copy_ok", ("adb", "rclone"), "gdrive", "gdrive", [], "ok: rclone copy")]
        for name, tools, remotes, remoto, extra, expect in rc_cases:
            er = Env("bs_%s_rc_%s" % (lang, name), fx.state(fx.device("MOCKXIAOMI01")), tools, remotes)
            dr = er.p("dest")
            cf = sync_cfg(er, dr, rclone={"habilitado": True, "remoto": remoto, "carpeta_remota": "AndroidUSB-Backups"})
            c, o = backup_run(lang, er, "-c", cf, *extra)
            stt = manifest(dr).get("rclone", {}).get("estado", "")
            rcc = [x["argv"] for x in er.calls() if x.get("tool") == "rclone" and x["argv"][0] in ("copy", "sync")]
            ok = expect in stt and c == 0
            if name == "copy_ok":
                ok = ok and rcc == [["copy", dr, "gdrive:AndroidUSB-Backups", "--exclude", "manifest_*.json"]]
            else:
                ok = ok and not rcc
            rec("bs_%s_rclone_%s" % (lang, name), "rclone", S, "Perfil rclone: %s" % name, ok, c, expect, "%s | copy/sync=%s" % (stt, rcc))
        er = Env("bs_%s_rc_fallo" % lang, fx.state(fx.device("MOCKXIAOMI01")), ("adb", "rclone"), "gdrive", rclone_exit="7")
        dr = er.p("dest")
        c, o = backup_run(lang, er, "-c", sync_cfg(er, dr, rclone={"habilitado": True, "remoto": "gdrive", "carpeta_remota": "B"}))
        stt = manifest(dr).get("rclone", {}).get("estado", "")
        rec("bs_%s_rclone_fallo_exit" % lang, "exit_codes", S, "Fallo de rclone => exit 4", c == 4 and "error rclone" in stt, c, 4,
            "exit=%d estado=%s" % (c, stt[:80]), "Fallo de rclone queda en el manifiesto pero el script sale con 0 (gap).")

# ---------------------------------------------------------------- adb-rclone-sync.ps1

def ars(e, *args):
    base = ["-LocalRoot", e.p("local"), "-LogDir", e.p("logs"), "-Root", e.p("root")]
    return e.ps("adb-rclone-sync.ps1", *(base + list(args)))


def t_adb_rclone_sync():
    S = "adb-rclone-sync.ps1"
    e = Env("ars_main", fx.state(fx.device("MOCKXIAOMI01")))
    c, o = ars(e, "-DryRun", "-SkipRclone")
    data = files_under(e.p("local")) if os.path.isdir(e.p("local")) else []
    pulls = [x for x in e.calls() if x["argv"][:1] == ["pull"]]
    rec("ars_dryrun", "dry_run", S, "DryRun: 0 archivos, 0 pulls, sin manifiesto", c == 0 and not data and not pulls and "(dry-run) No se escribe manifiesto" in o,
        c, "exit 0, 0/0", "archivos=%d pull=%d" % (len(data), len(pulls)))
    c, o = ars(e, "-SkipRclone")
    mp = [os.path.join(e.p("local", "_manifiestos"), x) for x in os.listdir(e.p("local", "_manifiestos"))]
    m = load_json(mp[0]); t = m["totales"]
    rec("ars_full_pull", "incremental", S, "Run 1: copia completa con SHA256", c == 0 and t["copiados"] == 10 and all(
        a.get("sha256") for d in m["dispositivos"] for a in d["archivos"]), c, "copiados=10 + sha256", "copiados=%s" % t["copiados"])
    nn = count_nulls(m)
    rec("ars_manifest_llp", "llp", S, "Manifiesto v3 sin null", nn == 0, c, 0, nn, "bwlimit=null cuando no se pasa -BwLimit (y sha256=null en dry-run).")
    c, o = ars(e, "-SkipRclone")
    m = load_json(sorted(os.path.join(e.p("local", "_manifiestos"), x) for x in os.listdir(e.p("local", "_manifiestos")))[-1])
    rec("ars_incremental", "incremental", S, "Run 2: omite 10 por tamaño", c == 0 and m["totales"]["omitidos_mismo_tamano"] == 10 and m["totales"]["copiados"] == 0,
        c, "omitidos=10", m["totales"])
    rec("ars_sin_mutaciones", "seguridad_movil", S, "Ningún comando mutante en el móvil", not e.mut(), c, 0, len(e.mut()))
    # rclone modes/profiles (local folder already populated)
    prof = {"small": "12", "large": "3", "slow": "2"}
    for mode, profile, extra, exp_cmd, exp_flags in [
            ("copy", "small", ["-DryRun"], "copy", ["--dry-run"]),
            ("incremental", "large", ["-DryRun"], "copy", ["--update", "--dry-run"]),
            ("copy", "slow", ["-DryRun", "-BwLimit", "1M"], "copy", ["--bwlimit", "--dry-run"]),
            ("sync", "small", ["-DryRun"], "sync", ["--dry-run"]),
            ("sync", "small", ["-Force"], "sync", []),
            ("copy", "auto", [], "copy", [])]:
        e.clear_log()
        c, o = ars(e, "-Mode", mode, "-Profile", profile, *extra)
        rc = [x["argv"] for x in e.calls() if x.get("tool") == "rclone" and x["argv"][0] in ("copy", "sync")]
        a = rc[0] if rc else []
        ok = c == 0 and len(rc) == 1 and a[0] == exp_cmd and all(f in a for f in exp_flags)
        if profile in prof:
            ok = ok and a[a.index("--transfers") + 1] == prof[profile]
        if profile == "auto":
            ok = ok and "Perfil auto -> small" in o and a[a.index("--transfers") + 1] == "12"
        if "-DryRun" not in extra:
            ok = ok and "--dry-run" not in a
        rec("ars_rclone_%s_%s%s" % (mode, profile, "_dry" if "-DryRun" in extra else ""), "rclone", S,
            "Modo %s perfil %s %s" % (mode, profile, " ".join(extra)), ok, c, "%s + %s" % (exp_cmd, exp_flags), " ".join(a)[:300])
    e.clear_log()
    c, o = ars(e, "-Mode", "sync")
    rc = [x for x in e.calls() if x.get("tool") == "rclone"]
    rec("ars_exit_sync_sin_force", "exit_codes", S, "sync sin -Force ni -DryRun => rechazo", c == 5 and not rc, c, 5, "rclone calls=%d" % len(rc))
    for name, tools, rem, rex, code in [("rclone_ausente", ("adb",), "gdrive", "0", 3), ("remoto_ausente", ("adb", "rclone"), "otro", "0", 3),
                                         ("rclone_fallo", ("adb", "rclone"), "gdrive", "7", 4)]:
        er = Env("ars_" + name, fx.state(fx.device("MOCKXIAOMI01")), tools, rem, rex)
        c, o = ars(er)
        rec("ars_exit_" + name, "exit_codes", S, name, c == code, c, code, o.strip().splitlines()[-1] if o.strip() else "")
    er = Env("ars_noadb", fx.state(), ("rclone",))
    c, o = ars(er, "-SkipRclone")
    rec("ars_exit_sin_adb", "exit_codes", S, "adb ausente", c == 1, c, 1, "")
    er = Env("ars_nodev", fx.state())
    c, o = ars(er, "-SkipRclone")
    rec("ars_exit_sin_dispositivo", "exit_codes", S, "Sin dispositivo => exit 3", c == 3, c, 3, c, "Sin móvil autorizado sale con 0 (gap).")
    er = Env("ars_listerr", fx.state(fx.device("MOCKXIAOMI01", files={})))
    st = er.read_state(); st["devices"][0]["dirs"] = []; er.write_state(st)
    c, o = ars(er, "-SkipRclone")
    rec("ars_exit_error_listado", "exit_codes", S, "Origen inexistente => 2", c == 2, c, 2, "")
    er = Env("ars_setup", fx.state())
    c, o = ars(er, "-Setup")
    kit = files_under(er.p("root", "kit")) if os.path.isdir(er.p("root", "kit")) else []
    rec("ars_setup", "instalar", S, "-Setup copia %d archivos del kit a Root/kit" % KIT_SETUP_N, c == 0 and len(kit) == KIT_SETUP_N, c, KIT_SETUP_N, len(kit))
    # BUG-12: ejecución REAL sin -LocalRoot/-LogDir/-Root (HOME y AUBO_DATA_DIR temporales): nada dentro del kit
    er = Env("ars_defecto", fx.state(fx.device("MOCKXIAOMI01")))
    before = tree_hash(KIT)
    c, o = er.ps(S, "-SkipRclone")
    dd = er.env["AUBO_DATA_DIR"]
    man_d = os.path.join(dd, "Dispositivos", "_manifiestos")
    ok = c == 0 and tree_hash(KIT) == before and os.path.isdir(man_d) and os.listdir(man_d) and os.path.isdir(os.path.join(dd, "logs"))
    rec("ars_rutas_por_defecto_fuera_del_kit", "seguridad_host", S, "Rutas por defecto en Linux/macOS fuera de la carpeta del kit (ejecutado)",
        bool(ok), c, "datos y logs en AUBO_DATA_DIR, kit sin cambios", "exit=%d kit_igual=%s datos=%s" % (c, tree_hash(KIT) == before, files_under(dd)[:6]),
        "En Linux/macOS, sin -LocalRoot/-LogDir, escribe datos y logs dentro de la carpeta del kit (y crea logs incluso con -DryRun).")

# ---------------------------------------------------------------- optimizador-android

def opt(e, script, *args, kit=None):
    return e.ps(os.path.join("optimizador-android", script), *args, kit=kit)


def respaldo(e, serial="MOCKXIAOMI01"):
    return opt(e, "respaldo_redmi.ps1", "-Serial", serial, "-Respaldos", e.p("respaldos"))


KIT_SETUP_N = 50  # archivos que -Setup copia a Root/kit en v3.1 ($KitFiles de adb-rclone-sync.ps1)


def t_diagnostico():
    S = "diagnostico_redmi.ps1"
    for oem, serial in (("xiaomi_hyperos", "MOCKXIAOMI01"), ("pixel_aosp", "MOCKPIXEL01"), ("samsung_oneui", "MOCKSAMSUNG01"), ("generic_android", "MOCKGENERIC01")):
        e = Env("diag_" + oem, fx.state(fx.device(serial, oem)))
        c, o = opt(e, S, "-Salida", e.p("diag"))
        js = [x for x in os.listdir(e.p("diag")) if x.endswith(".json")]
        j = load_json(os.path.join(e.p("diag"), js[0])) if js else {}
        dev = j.get("dispositivo", {})
        ok = c == 0 and dev.get("fabricante") == fx.OEM_PROPS[oem]["ro.product.manufacturer"] and j.get("paquetes", {}).get("usuario_total", -1) >= 1
        rec("diag_%s" % oem, "multi_oem", S, "Diagnóstico solo lectura con mock %s" % oem, ok and not e.mut(), c, "exit 0, 0 mutaciones",
            "fabricante=%s hyperos=%r mutantes=%d" % (dev.get("fabricante"), dev.get("hyperos"), len(e.mut())))
        if oem != "xiaomi_hyperos":
            pend = " ".join(j.get("pendiente", []))
            oemk = [k for k in dev if "oneui" in k or "oem" in k or "perfil" in k]
            rec("diag_%s_perfil_oem" % oem, "multi_oem", S, "Detecta OEM/ROM y no asume HyperOS", "HyperOS" not in pend and bool(oemk), c,
                "perfil OEM detectado, sin pendiente HyperOS", "claves_oem=%s pendiente_hyperos=%s" % (oemk, "HyperOS" in pend),
                "Sin detección de OEM/ROM (One UI/Pixel): campos hyperos/miui vacíos y pendiente fijo de HyperOS para cualquier marca.")
        nn = count_nulls(j)
        rec("diag_%s_llp" % oem, "llp", S, "JSON sin null", nn == 0, c, 0, nn, "Lista vacía (paquetes.deshabilitados) se serializa como null: PowerShell desenrolla @() vacío al asignarlo.")
        if oem == "xiaomi_hyperos":
            rec("diag_evidencia_formato", "llp", S, "Campo evidencia es un código E0-E6 (adb simulado => E2)", str(j.get("evidencia", "")) == "E2", c,
                "E2", str(j.get("evidencia", ""))[:60], "evidencia es una frase, no un código E0-E6.")
    e = Env("diag_nodev", fx.state())
    c, o = opt(e, S, "-Salida", e.p("diag"))
    rec("diag_exit_sin_dispositivo", "exit_codes", S, "Sin dispositivo", c == 1, c, 1, "")
    e = Env("diag_multi", fx.state(fx.device("MOCKA01"), fx.device("MOCKB01", "pixel_aosp")))
    c, o = opt(e, S, "-Salida", e.p("diag"))
    rec("diag_exit_varios_sin_serial", "exit_codes", S, "Varios móviles sin -Serial", c == 1 and "-Serial" in o, c, 1, "")


def t_respaldo():
    S = "respaldo_redmi.ps1"
    e = Env("resp_main", fx.state(fx.device("MOCKXIAOMI01")))
    c, o = respaldo(e)
    dirs = os.listdir(e.p("respaldos")) if os.path.isdir(e.p("respaldos")) else []
    d = os.path.join(e.p("respaldos"), dirs[0]) if dirs else ""
    exp = ["SHA256SUMS", "animaciones.txt", "appops.txt", "getprops.txt", "paquetes_deshabilitados_d.txt", "paquetes_habilitados_e.txt",
           "paquetes_instalados.txt", "paquetes_sistema_s.txt", "paquetes_todos_u.txt", "paquetes_usuario_3.txt", "respaldo.json", "settings_global.txt",
           "settings_secure.txt", "settings_system.txt"]
    exp = sorted(exp + ["estado_apps.json"])
    got = files_under(d) if d else []
    rec("resp_archivos", "respaldo", S, "Crea 15 archivos (incl. getprops, animaciones, paquetes, estado_apps.json, SHA256SUMS)", c == 0 and got == exp, c, ";".join(exp), ";".join(got))
    ck = subprocess.run(["sha256sum", "-c", "SHA256SUMS"], cwd=d, capture_output=True, text=True) if d else None
    rec("resp_sha256sums", "respaldo", S, "SHA256SUMS válido con sha256sum -c", bool(ck) and ck.returncode == 0, ck.returncode if ck else "", 0, (ck.stdout if ck else "")[-120:])
    anim = open(os.path.join(d, "animaciones.txt"), encoding="utf-8").read() if d else ""
    rec("resp_animaciones", "respaldo", S, "animaciones.txt con 3 escalas", anim.count("=1.0") == 3, c, "3 x =1.0", anim.strip().replace("\n", ";"))
    rec("resp_sin_mutaciones", "seguridad_movil", S, "Respaldo solo lectura", not e.mut(), c, 0, len(e.mut()))
    j = load_json(os.path.join(d, "respaldo.json")) if d else {}
    nn = count_nulls(j)
    rec("resp_llp", "llp", S, "respaldo.json sin null", nn == 0, c, 0, nn, "medios.modo=null cuando no se pide -IncluirMedios.")
    e = Env("resp_fallo", fx.state(fx.device("MOCKXIAOMI01")))
    st = e.read_state(); st["devices"][0]["fail_cmds"] = ["dumpsys appops"]; e.write_state(st)
    c, o = respaldo(e)
    rec("resp_exit_error_parcial", "exit_codes", S, "Comando fallido => exit 2 y respaldo igualmente escrito", c == 2 and bool(os.listdir(e.p("respaldos"))), c, 2, "")
    e = Env("resp_nodev", fx.state())
    c, o = respaldo(e)
    rec("resp_exit_sin_dispositivo", "exit_codes", S, "Sin dispositivo", c == 1, c, 1, "")


APPLY_CFG = {"metodo_debloat": "desinstalar_usuario", "mejoras": [
    {"id": "perf_animaciones_05", "area": "rendimiento", "tipo": "ajustes", "enabled": True, "ajustes": [
        {"namespace": "global", "clave": k, "valor": "0.5"} for k in ("window_animation_scale", "transition_animation_scale", "animator_duration_scale")]},
    {"id": "bat_standby", "area": "bateria", "tipo": "standby_bucket", "bucket": "restricted", "enabled": True, "paquetes": ["com.example.bg", "com.android.systemui"]},
    {"id": "bat_appops", "area": "bateria", "tipo": "appops", "op": "RUN_ANY_IN_BACKGROUND", "modo": "ignore", "enabled": True, "paquetes": ["com.example.bg", "com.google.android.gms"]},
    {"id": "alm_trim", "area": "almacenamiento", "tipo": "trim_caches", "enabled": True},
    {"id": "alm_informe", "area": "almacenamiento", "tipo": "informe_archivos", "umbral_mb": 1, "enabled": True},
    {"id": "priv_revocar", "area": "privacidad", "tipo": "revocar_permiso", "enabled": True, "items": [
        {"paquete": "com.example.bg", "permiso": "android.permission.ACCESS_FINE_LOCATION"},
        {"paquete": "com.example.cam", "permiso": "android.permission.CAMERA"}]},
    {"id": "debloat", "area": "privacidad_debloat", "tipo": "debloat", "enabled": True, "paquetes": [
        "com.miui.analytics", "com.android.vending", "com.miui.home", "com.android.providers.media.module",
        "com.example.theme.overlay", "com.notpresent", "bad;rm", "com.carrot.app"]},
    {"id": "seg", "area": "seguridad", "tipo": "informe_seguridad", "enabled": True}]}

EXPECTED_MUT = ["settings put global window_animation_scale 0.5", "settings put global transition_animation_scale 0.5",
                "settings put global animator_duration_scale 0.5", "am set-standby-bucket com.example.bg restricted",
                "cmd appops set com.example.bg RUN_ANY_IN_BACKGROUND ignore", "pm trim-caches 999G",
                "pm revoke --user 0 com.example.bg android.permission.ACCESS_FINE_LOCATION",
                "pm uninstall -k --user 0 com.miui.analytics", "pm uninstall -k --user 0 com.carrot.app"]  # com.carrot.app ya no es falso positivo de *rro* (BUG-03); CAMERA de com.example.cam no estaba concedido: no se revoca (BUG-01)


def apply(e, *args, cfg=None):
    return opt(e, "aplicar_mejoras.ps1", "-Serial", e.serial, "-Config", cfg or e.cfg, "-Respaldos", e.p("respaldos"),
               "-Cambios", e.p("cambios"), "-LogDir", e.p("logs"), *args)


def revert(e, *args):
    return opt(e, "revertir_mejoras.ps1", "-Cambios", e.p("cambios"), "-LogDir", e.p("logs"), *args)


def apply_env(name, oem="xiaomi_hyperos", serial="MOCKXIAOMI01", cfg=None):
    e = Env(name, fx.state(fx.device(serial, oem)))
    e.serial = serial; e.cfg = e.p("mejoras.json")
    with open(e.cfg, "w", encoding="utf-8") as f:
        json.dump(cfg or APPLY_CFG, f)
    return e


def snap(st):
    d = st["devices"][0]
    return {k: d[k] for k in ("settings", "packages", "granted_perms", "appops", "standby_buckets")}


def t_aplicar_revertir():
    S = "aplicar_mejoras.ps1"; R = "revertir_mejoras.ps1"
    e = apply_env("apl_cfg_missing")
    c, o = apply(e, "-Confirmar", cfg=e.p("noexiste.json"))
    rec("apl_exit_config_inexistente", "exit_codes", S, "-Config inexistente => 2 (0 mutaciones)", c == 2 and not e.mut(), c, 2, "mut=%d" % len(e.mut()))
    e2 = Env("apl_noadb", fx.state(), ("rclone",)); e2.serial = "X"; e2.cfg = e.cfg
    c, o = apply(e2)
    rec("apl_exit_sin_adb", "exit_codes", S, "adb ausente", c == 1, c, 1, "")
    e3 = Env("apl_nodev", fx.state()); e3.serial = "MOCKXIAOMI01"; e3.cfg = e.cfg
    c, o = apply(e3)
    rec("apl_exit_serial_no_conectado", "exit_codes", S, "Serial no conectado", c == 1, c, 1, "")
    e4 = apply_env("apl_default_cfg")
    c, o = opt(e4, S, "-Serial", e4.serial, "-Respaldos", e4.p("respaldos"), "-Cambios", e4.p("cambios"), "-LogDir", e4.p("logs"), "-Confirmar")
    rec("apl_config_repo_todo_false", "seguridad_movil", S, "Config del repo (todo enabled=false) con -Confirmar: nada que hacer",
        c == 0 and not e4.mut() and "Nada que hacer" in o, c, "exit 0, 0 mutaciones", "mut=%d" % len(e4.mut()))
    # DryRun (default) without backup
    e = apply_env("apl_main")
    pre = snap(e.read_state())
    c, o = apply(e)
    sims = len(re.findall(r"\(simulación\) (settings put|am set|cmd appops set|pm trim|pm revoke|pm uninstall)", o))
    rec("apl_dryrun_sin_confirmar", "dry_run", S, "Sin -Confirmar: simulación, 0 mutaciones, sin manifiesto",
        c == 0 and not e.mut() and not os.path.isdir(e.p("cambios")) and sims == 9 and "Con -Confirmar se rechazaría" in o,
        c, "exit 0, 0 mutaciones, 9 comandos simulados", "mut=%d simulados=%d" % (len(e.mut()), sims))
    blocked = re.findall(r"BLOQUEADO: (\S+) \(([^)]+)\)", o)
    exp_block = {("com.android.systemui", "lista NO TOCAR"), ("com.google.android.gms", "lista NO TOCAR"), ("com.android.vending", "lista NO TOCAR"),
                 ("com.miui.home", "lista NO TOCAR"), ("com.android.providers.media.module", "lista NO TOCAR"),
                 ("com.example.theme.overlay", "lista NO TOCAR"), ("bad;rm", "caracteres no permitidos")}
    rec("apl_no_revoca_no_concedido", "reversion", S, "Permiso no concedido (CAMERA en com.example.cam) no se revoca ni se registra para revertir",
        "pm revoke --user 0 com.example.cam" not in o, c, "omitido", "omitido" if "pm revoke --user 0 com.example.cam" not in o else "en el plan")
    rec("apl_no_tocar", "no_tocar", S, "NO TOCAR bloquea systemui/gms/vending/miui.home/providers.*/overlay + inyección", exp_block <= set(blocked),
        c, sorted(exp_block), sorted(set(blocked)))
    rec("apl_no_tocar_falso_positivo_rro", "no_tocar", S, "Patrón '*rro*' no debería bloquear paquetes legítimos (com.carrot.app)",
        ("com.carrot.app", "lista NO TOCAR") not in blocked, c, "no bloqueado", "bloqueado" if ("com.carrot.app", "lista NO TOCAR") in blocked else "no bloqueado",
        "Test-NoTocar usa -like '*rro*': bloquea cualquier paquete que contenga 'rro' (falso positivo, demasiado amplio).")
    # -Confirmar without backup
    e.clear_log()
    c, o = apply(e, "-Confirmar")
    rec("apl_confirmar_sin_respaldo", "respaldo_24h", S, "-Confirmar sin respaldo => RECHAZADO (6), 0 mutaciones", c == 6 and not e.mut(), c, 6, "mut=%d" % len(e.mut()))
    # stale backup (48h)
    stale = os.path.join(e.p("respaldos"), "respaldo_MOCKXIAOMI01_%s_1" % (datetime.now() - timedelta(hours=48)).strftime("%Y%m%d_%H%M%S"))
    os.makedirs(stale)
    with open(os.path.join(stale, "respaldo.json"), "w") as f:
        json.dump({"serial": "MOCKXIAOMI01"}, f)
    e.clear_log()
    c, o = apply(e, "-Confirmar")
    rec("apl_confirmar_respaldo_viejo", "respaldo_24h", S, "-Confirmar con respaldo de 48 h => 6", c == 6 and not e.mut() and "48" in o, c, 6, "mut=%d" % len(e.mut()))
    stale2 = os.path.join(e.p("respaldos"), "respaldo_MOCKXIAOMI01_%s_2" % (datetime.now() - timedelta(hours=1)).strftime("%Y%m%d_%H%M%S"))
    os.makedirs(stale2)
    e.clear_log()
    c, o = apply(e, "-Confirmar")
    rec("apl_respaldo_incompleto_sin_json", "respaldo_24h", S, "Carpeta de respaldo reciente SIN respaldo.json no cuenta", c == 6 and not e.mut(), c, 6, "")
    shutil.rmtree(stale2)
    # fresh backup via respaldo_redmi.ps1
    c0, _ = respaldo(e)
    e.clear_log()
    c, o = apply(e, "-Confirmar", "-HorasRespaldo", "0.00001")
    rec("apl_horas_respaldo_param", "respaldo_24h", S, "-HorasRespaldo muy bajo => respaldo no vigente (6)", c == 6 and not e.mut(), c, 6, "")
    e.clear_log()
    c, o = apply(e, "-Confirmar", "-DryRun")
    rec("apl_confirmar_y_dryrun", "dry_run", S, "-Confirmar -DryRun => DryRun gana (0 mutaciones)", c == 0 and not e.mut(), c, 0, "mut=%d" % len(e.mut()))
    e.clear_log()
    c, o = apply(e, "-Confirmar")
    mut = e.mut()
    rec("apl_confirmar_con_respaldo", "adb_mock", S, "-Confirmar + respaldo <24 h: comandos ADB exactos (9)", c == 0 and mut == EXPECTED_MUT, c,
        " | ".join(EXPECTED_MUT), " | ".join(mut))
    man = [os.path.join(dp, f) for dp, _, fs in os.walk(e.p("cambios")) for f in fs if f.startswith("cambios_")]
    mj = load_json(man[0]) if man else {}
    rec("apl_manifiesto", "reversion", S, "Manifiesto 'aplicado' con comando_revertir", mj.get("modo") == "aplicado" and len(mj.get("cambios", [])) == 9, c, "9 cambios", len(mj.get("cambios", [])))
    nn = count_nulls(mj)
    rec("apl_manifiesto_llp", "llp", S, "Manifiesto sin null", nn == 0, c, 0, nn, "comando_revertir/bucket_anterior_nombre=null en trim-caches, etc.")
    # revert dry-run
    e.clear_log()
    c, o = revert(e, "-Serial", e.serial)
    rec("rev_dryrun", "reversion", R, "Reversión en simulación: 0 mutaciones", c == 0 and not e.mut() and "Comandos de reversión: 8" in o, c, "0 mut, 8 comandos", "mut=%d" % len(e.mut()))
    e.clear_log()
    c, o = revert(e, "-Serial", e.serial, "-Confirmar")
    post = snap(e.read_state())
    diffs = [k for k in pre if pre[k] != post[k]]
    rec("rev_manifiesto_confirmar", "reversion", R, "Reversión desde manifiesto restaura el estado previo exacto", c == 0 and not diffs, c, "sin diferencias",
        "diferencias=%s cam=%s" % (diffs, post["granted_perms"].get("com.example.cam")),
        "revocar_permiso siempre revierte con 'pm grant' aunque el permiso NO estaba concedido antes: la reversión concede CAMERA de más.")
    mj2 = load_json(man[0])
    rec("rev_marca_revertido", "reversion", R, "Manifiesto marcado revertido=true", mj2.get("revertido") is True, c, True, mj2.get("revertido"))
    c, o = revert(e, "-Serial", e.serial, "-Confirmar")
    rec("rev_exit_sin_manifiesto_pendiente", "exit_codes", R, "Segunda reversión: no hay manifiesto pendiente => 2", c == 2, c, 2, "")
    # serial mismatch
    e5 = Env("rev_otro_serial", fx.state(fx.device("MOCKOTRO01")))
    c, o = opt(e5, R, "-Manifiesto", man[0], "-Serial", "MOCKOTRO01", "-Cambios", e5.p("c"), "-LogDir", e5.p("l"))
    rec("rev_exit_otro_serial", "exit_codes", R, "Manifiesto de otro serial => 2", c == 2, c, 2, "")
    c, o = opt(e5, R, "-DesdeRespaldo", e5.p("noexiste"), "-Cambios", e5.p("c"), "-LogDir", e5.p("l"))
    rec("rev_exit_respaldo_invalido", "exit_codes", R, "-DesdeRespaldo inválido => 2", c == 2, c, 2, "")
    # revert from backup
    e.clear_log()
    c, o = apply(e, "-Confirmar")
    bk = [os.path.join(e.p("respaldos"), x) for x in os.listdir(e.p("respaldos")) if os.path.exists(os.path.join(e.p("respaldos"), x, "respaldo.json")) and not x.endswith("_1")][0]
    e.clear_log()
    c, o = revert(e, "-DesdeRespaldo", bk, "-Confirmar")
    post2 = snap(e.read_state())
    rec("rev_respaldo_settings", "reversion", R, "Desde respaldo: restaura ajustes (animaciones 1.0)", post2["settings"] == pre["settings"], c, "settings == previos",
        post2["settings"]["global"])
    rec("rev_respaldo_paquetes", "reversion", R, "Desde respaldo: reinstala solo lo quitado después del respaldo",
        "com.preremoved" in post2["packages"]["removed_user0"] and "com.miui.analytics" not in post2["packages"]["removed_user0"], c,
        "com.miui.analytics reinstalado, com.preremoved sigue quitado", "removed_user0=%s" % post2["packages"]["removed_user0"],
        "Usa 'pm list packages -u' del respaldo: reinstala también paquetes que ya estaban quitados ANTES del respaldo.")
    rec("rev_respaldo_appops_bucket_permisos", "reversion", R, "Desde respaldo: restaura appops/standby/permisos",
        post2["appops"] == pre["appops"] and post2["standby_buckets"] == pre["standby_buckets"], c, "igual a previos",
        "appops=%s buckets=%s" % (post2["appops"], post2["standby_buckets"]),
        "La fuente 'respaldo' no restaura appops, standby buckets ni permisos (solo settings y paquetes).")
    # failure path
    e6 = apply_env("apl_fallo")
    respaldo(e6)
    st = e6.read_state(); st["devices"][0]["fail_cmds"] = ["am set-standby-bucket"]; e6.write_state(st)
    c, o = apply(e6, "-Confirmar")
    rec("apl_exit_fallo_comando", "exit_codes", S, "Comando ADB fallido => 2 (continúa el resto)", c == 2, c, 2, "")
    # multi-OEM NO TOCAR gap
    cfg = {"metodo_debloat": "desinstalar_usuario", "mejoras": [{"id": "d", "area": "x", "tipo": "debloat", "enabled": True,
                                                                 "paquetes": ["com.sec.android.app.launcher", "com.google.android.apps.nexuslauncher"]}]}
    for oem, serial in (("samsung_oneui", "MOCKSAMSUNG01"), ("pixel_aosp", "MOCKPIXEL01")):
        e7 = apply_env("apl_notocar_" + oem, oem, serial, cfg)
        c, o = apply(e7)
        sim = re.findall(r"\(simulación\) pm uninstall -k --user 0 (\S+)", o)
        rec("apl_no_tocar_%s" % oem, "no_tocar", S, "Lanzador crítico de %s protegido por NO TOCAR" % oem, not sim, c, "bloqueado", "plan=%s" % sim,
            "NO TOCAR solo cubre núcleo AOSP/Google/Xiaomi: launcher/servicios críticos de Samsung/Pixel quedarían en el plan.")


def t_no_tocar_paridad():
    # v3.0: todo paquete protegido en aubo_core/profiles/oem_profiles.json también lo bloquea el optimizador PowerShell
    S = "aplicar_mejoras.ps1"
    prof = load_json(os.path.join(KIT, "aubo_core", "profiles", "oem_profiles.json"))
    comun = prof.get("no_tocar_comun", {})
    pk = set(comun.get("exactos", [])) | set(x + "ejemplo" for x in comun.get("prefijos", []) if x.endswith("."))
    pk |= set("com.ejemplo" + x for x in comun.get("sufijos", []))
    for pf in prof.get("perfiles", []):
        pk |= set(x for x in pf.get("no_tocar_extra", []) if "*" not in x)
    cfg = {"metodo_debloat": "desinstalar_usuario", "mejoras": [{"id": "d", "area": "x", "tipo": "debloat", "enabled": True, "paquetes": sorted(pk)}]}
    e = apply_env("apl_notocar_paridad", "generic_android", "MOCKGENERIC01", cfg)
    c, o = apply(e)
    sim = re.findall(r"\(simulación\) pm (?:uninstall -k --user 0|disable-user --user 0) (\S+)", o)
    rec("apl_no_tocar_paridad_perfiles_json", "no_tocar", S, "Los %d paquetes NO TOCAR de oem_profiles.json quedan bloqueados en PowerShell" % len(pk),
        c == 0 and not sim and len(pk) > 0 and not e.mut(), c, "0 en el plan", "plan=%s" % sim)


def t_wrappers():
    # v3.0: aubo.sh / aubo.ps1 -> python -m aubo_core.cli (perfiles: solo lectura, JSON LLP sin null)
    e = Env("wrappers", fx.state())
    e.env["PATH"] = e.env["PATH"] + ":" + os.path.dirname(sys.executable)
    e.env["PYTHONDONTWRITEBYTECODE"] = "1"
    for lang in ("sh", "ps1"):
        c, o = e.sh("aubo.sh", "perfiles") if lang == "sh" else e.ps("aubo.ps1", "perfiles")
        try:
            j = json.loads(o.strip().splitlines()[-1]); ok = c == 0 and "samsung_oneui" in j.get("perfiles", []) and count_nulls(j) == 0
        except Exception:  # noqa
            ok = False
        rec("wrapper_aubo_%s" % lang, "multiplataforma", "aubo." + lang, "Envoltorio ejecuta aubo_core.cli perfiles", ok, c, "exit 0, JSON con 4 perfiles", o.strip()[-200:])


def wifi_state(serial="MOCKXIAOMI01"):
    st = fx.state(fx.device(serial)); st["wifi"] = {"192.0.2.10": {"de": serial}}
    return st


def wifi_calls(e):
    return [x["argv"] for x in e.calls() if x.get("argv", [""])[:1] in (["tcpip"], ["connect"])]


def t_wifi():
    """v3.1: WiFi ADB (adb tcpip + adb connect) en backup_sync.sh/.ps1, adb-rclone-sync.ps1, diagnóstico y guardias."""
    for lang in ("sh", "ps1"):
        S = "backup_sync." + lang
        W = (lambda *a: ["--wifi"] + list(a)) if lang == "sh" else (lambda *a: ["-Wifi"] + list(a))
        IP = "--wifi-ip" if lang == "sh" else "-WifiIp"
        PORT = "--wifi-puerto" if lang == "sh" else "-WifiPuerto"
        # DryRun: solo plan, sin ejecutar tcpip/connect
        e = Env("wifi_%s_dry" % lang, wifi_state()); d = e.p("dest")
        c, o = backup_run(lang, e, "-c", sync_cfg(e, d), "-n", *W(IP, "192.0.2.10"))
        m = manifest(d); t = m.get("transporte", {})
        rec("wifi_%s_dryrun" % lang, "wifi", S, "WiFi + DryRun: informa 'adb tcpip 5555' y 'adb connect' sin ejecutarlos",
            not wifi_calls(e) and t.get("comandos") == ["adb tcpip 5555", "adb connect 192.0.2.10:5555"] and t.get("ejecutado") is False and c == 3
            and count_nulls(m) == 0, c, "0 llamadas tcpip/connect, 2 comandos previstos, exit 3", "llamadas=%s transporte=%s" % (wifi_calls(e), t))
        # conexión real simulada, puerto por defecto
        e = Env("wifi_%s_ok" % lang, wifi_state()); d = e.p("dest")
        c, o = backup_run(lang, e, "-c", sync_cfg(e, d), *W(IP, "192.0.2.10"))
        m = manifest(d); t = m.get("transporte", {})
        ser = [x.get("serial") for x in m.get("dispositivos", [])]
        rec("wifi_%s_conectar" % lang, "wifi", S, "WiFi: adb tcpip 5555 + adb connect 192.0.2.10:5555 y respaldo SOLO del móvil por WiFi",
            c == 0 and wifi_calls(e) == [["tcpip", "5555"], ["connect", "192.0.2.10:5555"]] and t.get("conectado") is True and ser == ["192.0.2.10:5555"]
            and m["totales"]["copiados"] == 10 and count_nulls(m) == 0 and not e.mut(), c, "conectado, 1 dispositivo WiFi, 10 copiados",
            "llamadas=%s serials=%s totales=%s" % (wifi_calls(e), ser, m.get("totales")))
        # puerto personalizado
        e = Env("wifi_%s_puerto" % lang, wifi_state()); d = e.p("dest")
        c, o = backup_run(lang, e, "-c", sync_cfg(e, d), *W(IP, "192.0.2.10", PORT, "5556"))
        rec("wifi_%s_puerto_personalizado" % lang, "wifi", S, "WiFi con puerto 5556", c == 0 and wifi_calls(e) == [["tcpip", "5556"], ["connect", "192.0.2.10:5556"]],
            c, "tcpip 5556 + connect :5556", wifi_calls(e))
        # perfil wireless desde config (wifi_ip / wifi_puerto / perfil_transporte)
        e = Env("wifi_%s_cfg" % lang, wifi_state()); d = e.p("dest")
        cf = sync_cfg(e, d); cj = load_json(cf); cj.update({"perfil_transporte": "wireless", "wifi_ip": "192.0.2.10", "wifi_puerto": 5555})
        with open(cf, "w", encoding="utf-8") as fh:
            json.dump(cj, fh)
        c, o = backup_run(lang, e, "-c", cf)
        m = manifest(d)
        rec("wifi_%s_perfil_wireless_config" % lang, "wifi", S, "Perfil 'wireless' + wifi_ip/wifi_puerto en config_sync.json",
            c == 0 and m.get("transporte", {}).get("perfil") == "wireless" and [x.get("serial") for x in m.get("dispositivos", [])] == ["192.0.2.10:5555"],
            c, "wireless desde config", m.get("transporte"))
        c, o = backup_run(lang, e, "-c", cf, "--perfil-transporte" if lang == "sh" else "-PerfilTransporte", "usb")
        m = manifest(d)
        rec("wifi_%s_perfil_usb_sobrescribe" % lang, "wifi", S, "--perfil-transporte usb anula el perfil de la config", m.get("transporte", {}).get("perfil") == "usb", c, "usb", m.get("transporte"))
        # validación estricta: sin inyección, sin llamadas
        bad = 0
        for ip, port in (("192.0.2.10;reboot", "5555"), ("256.1.1.1", "5555"), ("$(id)", "5555"), ("192.0.2.10", "0"), ("192.0.2.10", "65536"), ("192.0.2.10", "55a")):
            e = Env("wifi_%s_bad" % lang, wifi_state()); d = e.p("dest")
            c, o = backup_run(lang, e, "-c", sync_cfg(e, d), *W(IP, ip, PORT, port))
            bad += int(c == 1 and not wifi_calls(e) and not e.mut())
        rec("wifi_%s_validacion_estricta" % lang, "seguridad_host", S, "IP/puerto no válidos (inyección, 256.x, puerto 0/65536/no numérico) => exit 1 sin llamar a adb",
            bad == 6, "", "6/6 rechazados", "%d/6" % bad)
        e = Env("wifi_%s_sin_ip" % lang, wifi_state()); d = e.p("dest")
        c, o = backup_run(lang, e, "-c", sync_cfg(e, d), *W())
        rec("wifi_%s_sin_ip" % lang, "wifi", S, "Perfil wireless sin IP => exit 1", c == 1 and not wifi_calls(e), c, 1, o.strip()[-120:])
        e = Env("wifi_%s_inalcanzable" % lang, wifi_state()); d = e.p("dest")
        c, o = backup_run(lang, e, "-c", sync_cfg(e, d), *W(IP, "198.51.100.7"))
        rec("wifi_%s_inalcanzable" % lang, "wifi", S, "IP inalcanzable => error en transporte y exit 3 (sin móvil)",
            c == 3 and manifest(d).get("transporte", {}).get("error", "") != "", c, 3, manifest(d).get("transporte", {}).get("error", ""))
    # adb-rclone-sync.ps1
    S = "adb-rclone-sync.ps1"
    e = Env("wifi_ars_dry", wifi_state())
    c, o = ars(e, "-Wifi", "-WifiIp", "192.0.2.10", "-DryRun", "-SkipRclone")
    rec("wifi_ars_dryrun", "wifi", S, "-Wifi -DryRun: comandos previstos sin ejecutar", c == 3 and not wifi_calls(e) and "se ejecutaría: adb connect 192.0.2.10:5555" in o, c, 3, wifi_calls(e))
    e = Env("wifi_ars_ok", wifi_state())
    c, o = ars(e, "-Wifi", "-WifiIp", "192.0.2.10", "-WifiPuerto", "5557", "-SkipRclone")
    mp = sorted(os.path.join(e.p("local", "_manifiestos"), x) for x in os.listdir(e.p("local", "_manifiestos"))) if os.path.isdir(e.p("local", "_manifiestos")) else []
    m = load_json(mp[-1]) if mp else {}
    rec("wifi_ars_conectar", "wifi", S, "-Wifi puerto 5557: conecta y respalda solo el móvil WiFi (manifiesto sin null)",
        c == 0 and m.get("transporte", {}).get("conectado") is True and [x.get("serial") for x in m.get("dispositivos", [])] == ["192.0.2.10:5557"] and count_nulls(m) == 0,
        c, "conectado", m.get("transporte"))
    e = Env("wifi_ars_bad", wifi_state())
    c, o = ars(e, "-Wifi", "-WifiIp", "-s", "-SkipRclone")
    c2, o2 = ars(e, "-Wifi", "-WifiIp", "192.0.2.10", "-WifiPuerto", "99999", "-SkipRclone")
    rec("wifi_ars_validacion", "seguridad_host", S, "IP '-s' o puerto 99999 => exit 1 sin llamar a adb", c == 1 and c2 == 1 and not wifi_calls(e), c2, "1 y 1", "exits=%d/%d llamadas=%s" % (c, c2, wifi_calls(e)))
    # diagnóstico + adbtop
    S = "diagnostico_redmi.ps1"
    e = Env("wifi_diag", wifi_state())
    c, o = opt(e, S, "-Salida", e.p("diag"), "-Wifi", "-WifiIp", "192.0.2.10", "-Adbtop")
    js = [x for x in os.listdir(e.p("diag")) if x.endswith(".json")] if os.path.isdir(e.p("diag")) else []
    j = load_json(os.path.join(e.p("diag"), js[0])) if js else {}
    rec("wifi_diag_wireless", "wifi", S, "Diagnóstico por WiFi (perfil wireless), solo lectura, JSON sin null",
        c == 0 and j.get("dispositivo", {}).get("serial") == "192.0.2.10:5555" and j.get("transporte", {}).get("conectado") is True and not e.mut() and count_nulls(j) == 0,
        c, "serial WiFi, 0 mutaciones, 0 null", "serial=%s mut=%d null=%d" % (j.get("dispositivo", {}).get("serial"), len(e.mut()), count_nulls(j)))
    a = j.get("adbtop", {})
    rec("adbtop_diag_ausente", "adbtop", S, "-Adbtop sin adbtop instalado: disponible=false + sugerencia, sin fallar", c == 0 and a.get("disponible") is False and bool(a.get("sugerencia")),
        c, "disponible=false", a)
    e = Env("wifi_diag_dry", wifi_state())
    c, o = opt(e, S, "-Salida", e.p("diag"), "-Wifi", "-WifiIp", "192.0.2.10", "-DryRun")
    rec("wifi_diag_dryrun", "wifi", S, "Diagnóstico -Wifi -DryRun: no conecta; sin móvil WiFi => exit 1", c == 1 and not wifi_calls(e) and "se ejecutaría: adb tcpip 5555" in o, c, 1, wifi_calls(e))
    e = Env("adbtop_diag", fx.state(fx.device("MOCKXIAOMI01")), ("adb", "rclone", "adbtop"))
    c, o = opt(e, S, "-Salida", e.p("d1"), "-Adbtop", "-AdbtopPaquete", "com.example.app", "-DryRun")
    j = load_json(os.path.join(e.p("d1"), [x for x in os.listdir(e.p("d1")) if x.endswith(".json")][0]))
    at = [x for x in e.calls() if x.get("tool") == "adbtop"]
    rec("adbtop_diag_dryrun", "adbtop", S, "-Adbtop -DryRun con adbtop presente: comandos previstos, no se ejecuta",
        c == 0 and j["adbtop"]["disponible"] is True and j["adbtop"]["ejecutado"] is False and not at and j["adbtop"]["comandos"] == ["adbtop devices", "adbtop snapshot -p com.example.app"],
        c, "no ejecutado", "llamadas=%d %s" % (len(at), j["adbtop"]["comandos"]))
    c, o = opt(e, S, "-Salida", e.p("d2"), "-Adbtop", "-AdbtopPaquete", "com.example.app")
    j = load_json(os.path.join(e.p("d2"), [x for x in os.listdir(e.p("d2")) if x.endswith(".json")][0]))
    at = [x for x in e.calls() if x.get("tool") == "adbtop"]
    rec("adbtop_diag_presente", "adbtop", S, "-Adbtop presente: solo 'adbtop devices' y 'snapshot -p' (sin interfaz), ANDROID_SERIAL del móvil",
        c == 0 and j["adbtop"]["ejecutado"] is True and [x["argv"] for x in at] == [["devices"], ["snapshot", "-p", "com.example.app"]]
        and all(x["env_android_serial"] == "MOCKXIAOMI01" for x in at) and count_nulls(j) == 0 and not e.mut(), c, "2 llamadas de lectura", [x["argv"] for x in at])
    # verificar_entorno: detección de adbtop
    for lang in ("sh", "ps1"):
        res = []
        for tools in (("adb", "rclone"), ("adb", "rclone", "adbtop")):
            e = Env("adbtop_ver_%s_%d" % (lang, len(tools)), fx.state(fx.device("MOCKXIAOMI01")), tools)
            out = e.p("out"); os.makedirs(out)
            c, o = e.sh("verificar_entorno.sh", "-o", out) if lang == "sh" else e.ps("verificar_entorno.ps1", "-Salida", out)
            j = load_json(os.path.join(out, os.listdir(out)[0]))
            res.append((c, j.get("adbtop", {}).get("disponible"), bool(j.get("adbtop", {}).get("sugerencia")), count_nulls(j)))
        rec("adbtop_verificar_%s" % lang, "adbtop", "verificar_entorno." + lang, "Detecta adbtop ausente (sugerencia) / presente (solo detección)",
            res == [(0, False, True, 0), (0, True, False, 0)], "", "[(0,False,True,0),(0,True,False,0)]", res)
    # guardias de seguridad intactas con un serial WiFi
    e = apply_env("wifi_apl_guardia")
    st = e.read_state(); st["wifi"] = {"192.0.2.10": {"de": "MOCKXIAOMI01"}}; st["devices"][0]["tcpip_port"] = "5555"; e.write_state(st)
    run([os.path.join(e.bin, "adb"), "connect", "192.0.2.10:5555"], e.env, e.dir)
    e.serial = "192.0.2.10:5555"; e.clear_log()
    c, o = apply(e, "-Confirmar")
    rec("wifi_apl_guardia_respaldo_24h", "respaldo_24h", "aplicar_mejoras.ps1", "Móvil por WiFi: -Confirmar sin respaldo < 24 h => 6 y 0 mutaciones", c == 6 and not e.mut(), c, 6, "mut=%d" % len(e.mut()))
    c, o = apply(e)
    rec("wifi_apl_guardia_no_tocar", "no_tocar", "aplicar_mejoras.ps1", "Móvil por WiFi: simulación por defecto y NO TOCAR activo", c == 0 and not e.mut() and "BLOQUEADO: com.android.systemui" in o, c, 0, "mut=%d" % len(e.mut()))


def t_bt_monitor_cli():
    """v3.1: aubo bt-detect / monitor / wifi-connect por los envoltorios (mocks)."""
    e = Env("v31_cli", fx.state(fx.device("MOCKXIAOMI01")), ("adb", "bluetoothctl"))
    e.env["PATH"] = e.env["PATH"] + ":" + os.path.dirname(sys.executable)
    e.env.update({"PYTHONDONTWRITEBYTECODE": "1", "AUBO_BT_STATE": e.p("bt.json"), "AUBO_SYSFS_USB": e.p("sysfs")})
    os.makedirs(e.p("sysfs", "1-1"))
    for f, v in (("idVendor", "18d1"), ("idProduct", "4ee7"), ("product", "Mock Phone")):
        with open(e.p("sysfs", "1-1", f), "w") as fh:
            fh.write(v + "\n")
    with open(e.p("bt.json"), "w") as fh:
        json.dump({"paired": [{"nombre": "Mock Phone", "mac": "02:00:00:00:00:01"}]}, fh)
    last = lambda o: json.loads(o.strip().splitlines()[-1]) if o.strip() else {}
    c, o = e.sh("aubo.sh", "bt-detect", "--so", "linux")
    j = last(o)
    bt = [x["argv"] for x in e.calls() if x.get("tool") == "bluetoothctl"]
    rec("bt_detect_linux", "bluetooth", "aubo.sh", "bt-detect Linux (bluetoothctl simulado): 1 emparejado, MAC enmascarada, solo lectura",
        c == 0 and [d["nombre"] for d in j.get("dispositivos", [])] == ["Mock Phone"] and j["dispositivos"][0]["direccion"] == "XX:XX:XX:XX:00:01"
        and j.get("transferencia_datos") is False and bt == [["devices", "Paired"]] and count_nulls(j) == 0, c, "1 dispositivo, 1 llamada de lectura", "%s %s" % (j.get("dispositivos"), bt))
    e2 = Env("v31_cli_nobt", fx.state(), ("adb",))
    e2.env["PATH"] = e2.env["PATH"] + ":" + os.path.dirname(sys.executable); e2.env["PYTHONDONTWRITEBYTECODE"] = "1"
    for so in ("linux", "macos", "windows"):
        c, o = e2.sh("aubo.sh", "bt-detect", "--so", so)
        j = last(o)
        rec("bt_detect_sin_herramienta_%s" % so, "bluetooth", "aubo.sh", "bt-detect sin herramienta (%s): [] + E2 + PENDIENTE, exit 0" % so,
            c == 0 and j.get("disponible") is False and j.get("dispositivos") == [] and j.get("evidencia") == "E2" and "PENDIENTE" in " ".join(j.get("pendiente", [])),
            c, "disponible=false", j.get("pendiente"))
    c, o = e.sh("aubo.sh", "monitor", "--once", "--fuentes", "adb,usb", "--sin-pyudev")
    lines = [json.loads(x) for x in o.strip().splitlines()] if o.strip() else []
    evs = sorted((x["evento"], x["fuente"]) for x in lines if x.get("tipo") == "aubo-monitor-evento")
    rec("usbmonitor_once", "usb_monitor", "aubo.sh", "monitor --once: eventos connect de adb + usb (sysfs simulado), JSON LLP",
        c == 0 and evs == [("connect", "adb"), ("connect", "usb")] and lines[-1].get("eventos") == 2 and all(count_nulls(x) == 0 for x in lines), c, "2 connect", evs)
    c, o = e.ps("aubo.ps1", "monitor", "--ciclos", "2", "--intervalo", "0", "--fuentes", "adb", "--sin-pyudev")
    lines = [json.loads(x) for x in o.strip().splitlines()] if o.strip() else []
    rec("usbmonitor_ciclos_ps1", "usb_monitor", "aubo.ps1", "monitor --ciclos 2 sin cambios: 1 connect inicial y resumen",
        c == 0 and [x.get("evento") for x in lines if x.get("tipo") == "aubo-monitor-evento"] == ["connect"] and lines[-1].get("ciclos") == 2, c, "1 evento", len(lines))
    c, o = e.sh("aubo.sh", "wifi-connect", "--ip=192.0.2.10;id", "--confirmar")
    rec("wifi_aubo_cli_invalido", "seguridad_host", "aubo.sh", "aubo wifi-connect con IP inyectada => exit 2 sin llamar a adb", c == 2 and not wifi_calls(e), c, 2, wifi_calls(e))
    c, o = e.sh("aubo.sh", "wifi-connect", "--ip", "192.0.2.10")
    j = last(o)
    rec("wifi_aubo_cli_simulacion", "wifi", "aubo.sh", "aubo wifi-connect sin --confirmar: simulación (comandos previstos)",
        c == 0 and j.get("transporte", {}).get("ejecutado") is False and len(j.get("transporte", {}).get("comandos", [])) == 2 and not wifi_calls(e), c, 0, j.get("transporte"))


def t_instalar():
    S = "instalar.ps1"
    snapdir = os.path.join(WORK, "kit_snapshot")
    shutil.rmtree(snapdir, ignore_errors=True)
    shutil.copytree(KIT, snapdir)
    e = Env("inst", fx.state(fx.device("MOCKXIAOMI01")))
    root = e.p("root")
    c, o = e.ps("instalar.ps1", "-Root", root, "-DryRun", kit=snapdir)
    rec("inst_dryrun", "instalar", S, "-DryRun: no crea nada", c == 0 and not os.path.exists(root), c, "exit 0, sin carpeta", os.path.exists(root))
    c, o = e.ps("instalar.ps1", "-Root", root, kit=snapdir)
    kit = files_under(os.path.join(root, "kit")) if os.path.isdir(os.path.join(root, "kit")) else []
    need = ["LICENSE", "LICENSE-DOCS.md", "optimizador-android/aplicar_mejoras.ps1", "optimizador-android/revertir_mejoras.ps1", "optimizador-android/redmi_comun.ps1"]
    dirs_ok = all(os.path.isdir(os.path.join(root, x)) for x in ("Dispositivos", "Dispositivos/_manifiestos", "logs", "kit"))
    rec("inst_setup", "instalar", S, "Instala %d archivos (licencias + optimizador-android + aubo_core + tests) y estructura" % KIT_SETUP_N, c == 0 and len(kit) == KIT_SETUP_N and all(n in kit for n in need) and dirs_ok
        and os.path.exists(os.path.join(root, "adb-rclone-sync.ps1")), c, "%d archivos + 4 carpetas" % KIT_SETUP_N, "%d archivos, carpetas=%s" % (len(kit), dirs_ok))
    c, o = e.ps("instalar.ps1", "-Root", root, kit=snapdir)
    rec("inst_idempotente", "instalar", S, "Segunda ejecución idempotente", c == 0 and ("copiados/actualizados=0 sin cambios=%d" % KIT_SETUP_N) in o, c, "0 copiados, %d sin cambios" % KIT_SETUP_N,
        (re.findall(r"Setup: [^\n]+", o) or [""])[0])
    c, o = e.ps("instalar.ps1", "-Root", root, "-RegisterTask", kit=snapdir)
    rec("inst_registertask_no_windows", "instalar", S, "-RegisterTask fuera de Windows: no registra, deja pendiente", c == 0 and "No es Windows" in o, c, 0, "")
    rec("inst_log_junto_al_script", "seguridad_host", S, "El Setup no escribe logs dentro de la carpeta del kit", not os.path.isdir(os.path.join(snapdir, "logs")), c,
        "sin kit/logs", "kit/logs existe=%s" % os.path.isdir(os.path.join(snapdir, "logs")),
        "instalar.ps1 llama a -Setup sin -LogDir: en Linux/macOS crea logs/ dentro de la carpeta del kit (por eso se probó en una copia temporal).")
    # IncluirMedios path (also needs snapshot because nested call has no -LocalRoot/-LogDir)
    c, o = e.ps(os.path.join("optimizador-android", "respaldo_redmi.ps1"), "-Serial", "MOCKXIAOMI01", "-Respaldos", e.p("resp"), "-IncluirMedios", kit=snapdir)
    rec("resp_incluir_medios_dryrun", "respaldo", "respaldo_redmi.ps1", "-IncluirMedios => adb-rclone-sync en DryRun (0 pulls)", c == 0 and "DryRun (no copia)" in o and
        not [x for x in e.calls() if x["argv"][:1] == ["pull"]], c, "código 0, DryRun", (re.findall(r"medios: [^\n]+", o) or [""])[0])


def main():
    os.makedirs(WORK, exist_ok=True)
    before = tree_hash(KIT)
    t0 = time.time()
    have_pwsh = os.path.exists(PWSH)
    t_static() if have_pwsh else rec("static_ps", "static", "*.ps1", "pwsh ausente", True, skipped=True)
    t_verificar(); t_backup_sync()
    if have_pwsh:
        t_adb_rclone_sync(); t_diagnostico(); t_respaldo(); t_aplicar_revertir(); t_no_tocar_paridad(); t_wrappers(); t_wifi(); t_bt_monitor_cli(); t_instalar()
    after = tree_hash(KIT)
    rec("kit_read_only", "integridad", "*", "El repositorio no se modificó (SHA256 de todos los archivos antes/después, sin __pycache__)", before == after and len(after) > 0
        and not [k for k in after if "__pycache__" in k or k.endswith((".bak", ".tmp", "~"))], "",
        "%d archivos idénticos" % len(before), "%d archivos, idénticos=%s" % (len(after), before == after))
    summary = {"tipo": "aubo-kit-test-report", "v": "3.0", "clase": "simulacion", "evidencia": "E2",
               "kit": os.path.basename(KIT), "pwsh": "presente" if have_pwsh else "ausente",
               "totales": {"casos": len(RESULTS), "pass": sum(r["resultado"] == "PASS" for r in RESULTS),
                           "fail": sum(r["resultado"] == "FAIL" for r in RESULTS), "skipped": sum(r["resultado"] == "SKIPPED" for r in RESULTS)},
               "duracion_s": round(time.time() - t0, 1), "casos": RESULTS}
    assert count_nulls(summary) == 0
    out = os.path.join(WORK, "kit_test_report.json")
    with open(out, "w", encoding="utf-8") as f:
        json.dump(summary, f, ensure_ascii=False, separators=(",", ":"))
    for r in RESULTS:
        print("%-8s %-48s exit=%-3s %s" % (r["resultado"], r["id"], r["exit_code"], r["hallazgo"][:90] if r["resultado"] == "FAIL" else ""))
    fails = {r["id"] for r in RESULTS if r["resultado"] == "FAIL"}
    unexpected = sorted(fails - KNOWN_GAPS); fixed = sorted(KNOWN_GAPS - fails)
    print(json.dumps(summary["totales"]), "->", out)
    print("fallos_inesperados=%s corregidos=%s" % (unexpected, fixed))
    # v3.0: cualquier FAIL o SKIPPED hace fallar la batería (--strict-known se acepta por compatibilidad)
    return 1 if (fails or summary["totales"]["skipped"]) else 0


if __name__ == "__main__":
    sys.exit(main())
