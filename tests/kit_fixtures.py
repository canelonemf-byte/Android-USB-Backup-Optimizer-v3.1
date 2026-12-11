# kit_fixtures.py - Synthetic device fixtures for the simulated test-suite (NO real device data).
# Autoría: Lázaro López Paz, El Prat de Llobregat, Barcelona, España, con asistencia de IA. Licencia: MIT.
import copy

BASE_FILES = {
    "/sdcard/DCIM/Camera/IMG_0001.jpg": "JPEGDATA-0001",
    "/sdcard/DCIM/Camera/foto con espacio.jpg": "JPEGDATA-espacio",
    "/sdcard/DCIM/Camera/sub dir/clip.mp4": "MP4DATA-clip",
    "/sdcard/Documents/punto final.": "trailing-dot",
    "/sdcard/Documents/espacio final ": "trailing-space",
    "/sdcard/Documents/bad:name?.txt": "windows-invalid-chars",
    "/sdcard/Documents/CON.txt": "reserved-name",
    "/sdcard/Documents/dup.txt": "duplicate-content",
    "/sdcard/Download/dup.txt": "duplicate-content",
    "/sdcard/Download/big.bin": {"size": 2 * 1024 * 1024},
}

BASE_PACKAGES = {
    "all": ["android", "com.android.systemui", "com.android.settings", "com.google.android.gms",
            "com.android.vending", "com.miui.home", "com.android.providers.media.module",
            "com.miui.analytics", "com.example.bg", "com.example.cam", "com.carrot.app",
            "com.example.theme.overlay", "com.preremoved"],
    "system": ["android", "com.android.systemui", "com.android.settings", "com.google.android.gms",
               "com.android.vending", "com.miui.home", "com.android.providers.media.module",
               "com.miui.analytics", "com.example.theme.overlay"],
    "removed_user0": ["com.preremoved"],
    "disabled": [],
}

OEM_PROPS = {
    "xiaomi_hyperos": {"ro.product.manufacturer": "Xiaomi", "ro.product.brand": "Redmi", "ro.product.model": "Mock Redmi Note",
                       "ro.mi.os.version.name": "OS2.0", "ro.mi.os.version.incremental": "OS2.0.0.0.MOCK",
                       "ro.miui.ui.version.name": "V816", "ro.miui.build.region": "global"},
    "pixel_aosp": {"ro.product.manufacturer": "Google", "ro.product.brand": "google", "ro.product.model": "Mock Pixel",
                   "ro.build.flavor": "mock_pixel-user"},
    "samsung_oneui": {"ro.product.manufacturer": "samsung", "ro.product.brand": "samsung", "ro.product.model": "Mock Galaxy",
                      "ro.build.version.oneui": "60100"},
    "generic_android": {"ro.product.manufacturer": "MockOEM", "ro.product.brand": "mockoem", "ro.product.model": "Mock Generic"},
}

COMMON_PROPS = {"ro.product.device": "mockdevice", "ro.build.version.release": "15", "ro.build.version.sdk": "35",
                "ro.build.version.incremental": "MOCK.1", "ro.build.version.security_patch": "2026-01-01",
                "ro.crypto.state": "encrypted", "ro.crypto.type": "file", "ro.boot.verifiedbootstate": "green",
                "ro.boot.flash.locked": "1"}


def device(serial, oem="xiaomi_hyperos", state="device", files=None):
    props = dict(COMMON_PROPS); props.update(OEM_PROPS[oem])
    pk = copy.deepcopy(BASE_PACKAGES)
    if oem == "samsung_oneui":
        pk["all"] += ["com.sec.android.app.launcher"]; pk["system"] += ["com.sec.android.app.launcher"]
    if oem == "pixel_aosp":
        pk["all"] += ["com.google.android.apps.nexuslauncher"]; pk["system"] += ["com.google.android.apps.nexuslauncher"]
    return {
        "serial": serial, "state": state, "props": props,
        "files": copy.deepcopy(BASE_FILES if files is None else files),
        "dirs": ["/sdcard/DCIM", "/sdcard/DCIM/Camera", "/sdcard/Documents", "/sdcard/Download"],
        "packages": pk,
        "settings": {"global": {"window_animation_scale": "1.0", "transition_animation_scale": "1.0",
                                "animator_duration_scale": "1.0", "adb_enabled": "1"},
                     "system": {"screen_brightness": "128"},
                     "secure": {"install_non_market_apps": "0"}},
        "granted_perms": {"com.example.bg": ["android.permission.ACCESS_FINE_LOCATION"], "com.example.cam": []},
        "appops": {"com.example.bg": {"RUN_ANY_IN_BACKGROUND": "allow"}},
        "standby_buckets": {"com.example.bg": "10"},
        "battery": {"level": 80, "status": 2, "health": 2, "temperature": 300},
    }


def state(*devices):
    return {"devices": list(devices)}
