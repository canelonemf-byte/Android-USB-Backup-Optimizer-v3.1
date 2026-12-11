"""Genera (NO instala) definiciones de tarea programada nativas por SO."""
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import shlex


def render(host_os: str, comando: list[str], hora: str = "09:00", nombre: str = "aubo-backup") -> dict:
    hh, mm = hora.split(":")
    cmd = " ".join(shlex.quote(c) for c in comando)
    if host_os == "windows":
        tr = " ".join('"%s"' % c if " " in c else c for c in comando)
        return {"so": "windows", "mecanismo": "task_scheduler", "archivos": [],
                "instalar": 'schtasks /Create /TN "AUBO\\%s" /SC DAILY /ST %s /TR "%s" /F' % (nombre, hora, tr.replace('"', '\\"'))}
    if host_os == "linux":
        svc = "[Unit]\nDescription=AUBO backup\n\n[Service]\nType=oneshot\nExecStart=%s\n" % cmd
        tim = "[Unit]\nDescription=AUBO backup diario\n\n[Timer]\nOnCalendar=*-*-* %s:%s:00\nPersistent=true\n\n[Install]\nWantedBy=timers.target\n" % (hh, mm)
        return {"so": "linux", "mecanismo": "systemd_user",
                "archivos": [{"ruta": "~/.config/systemd/user/%s.service" % nombre, "contenido": svc},
                             {"ruta": "~/.config/systemd/user/%s.timer" % nombre, "contenido": tim}],
                "instalar": "systemctl --user daemon-reload && systemctl --user enable --now %s.timer" % nombre,
                "alternativa_cron": "%d %d * * * %s" % (int(mm), int(hh), cmd)}
    if host_os == "macos":
        args = "".join("    <string>%s</string>\n" % c.replace("&", "&amp;").replace("<", "&lt;") for c in comando)
        plist = ('<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
                 '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0"><dict>\n  <key>Label</key><string>es.llp.%s</string>\n'
                 '  <key>ProgramArguments</key><array>\n%s  </array>\n  <key>StartCalendarInterval</key><dict><key>Hour</key><integer>%d</integer>'
                 '<key>Minute</key><integer>%d</integer></dict>\n</dict></plist>\n') % (nombre, args, int(hh), int(mm))
        return {"so": "macos", "mecanismo": "launchd", "archivos": [{"ruta": "~/Library/LaunchAgents/es.llp.%s.plist" % nombre, "contenido": plist}],
                "instalar": "launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/es.llp.%s.plist" % nombre}
    raise ValueError("so no soportado: " + host_os)
