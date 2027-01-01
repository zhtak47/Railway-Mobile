"""Export the two Android 0.50 APKs, unsigned. No signing credentials required."""
from pathlib import Path
import os
import shutil
import socket
import subprocess
import sys
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "out"
GODOT = os.environ.get("GODOT", "godot")
JAVA = Path(os.environ["JAVA_HOME"]).resolve()
SDK = Path(os.environ["ANDROID_HOME"]).resolve()
TEMPLATE = Path(os.environ["GODOT_ANDROID_TEMPLATE"]).resolve()


def run(*cmd):
    subprocess.run(cmd, check=True, timeout=1200)


def export(tmp):
    app = tmp / "game"
    shutil.copytree(ROOT / "game", app, ignore=shutil.ignore_patterns(".godot"))
    editor = tmp / "config" / "Godot"
    editor.mkdir(parents=True)
    os.environ.update(APPDATA=str(editor.parent), LOCALAPPDATA=str(tmp / "local"),
                      ANDROID_SDK_ROOT=str(SDK), ANDROID_USER_HOME=str(tmp / "android"))
    (editor / "editor_settings-4.7.tres").write_text(
        '[gd_resource type="EditorSettings" format=3]\n\n[resource]\n'
        f'export/android/java_sdk_path = "{JAVA.as_posix()}"\n'
        f'export/android/android_sdk_path = "{SDK.as_posix()}"\n'
        'export/android/shutdown_adb_on_exit = false\n', encoding="utf-8")
    preset = app / "export_presets.cfg"
    preset.write_text(preset.read_text("utf-8").replace(
        'custom_template/release=""', f'custom_template/release="{TEMPLATE.as_posix()}"'),
        encoding="utf-8", newline="\n")
    godot = [GODOT, "--headless", "--path", app]
    cfg = app / "project.godot"
    vulkan = cfg.read_text("utf-8")
    gl = vulkan.replace('renderer/rendering_method.android="mobile"',
                        'renderer/rendering_method.android="gl_compatibility"').replace(
                        'renderer/rendering_method.mobile="mobile"',
                        'renderer/rendering_method.mobile="gl_compatibility"')
    gl = gl.replace('rendering_device/driver.android="vulkan"\n', '').replace(
                    'rendering_device/fallback_to_opengl3=true\n', '')
    atlas = [sys.executable, "-B", Path(__file__).with_name("optimize.py"), app]
    run(*atlas)
    # Import the bundled font before Godot needs it as the project default.
    cfg.write_text(gl.replace('theme/custom_font="res://mobile/rail.ttf"', ''),
                   encoding="utf-8", newline="\n")
    run(*godot, "--import")
    cfg.write_text(gl, encoding="utf-8", newline="\n")
    run(*godot, "--import")
    run(*atlas, "--finish")
    for name, settings in (("Android", vulkan), ("GL", gl)):
        cfg.write_text(settings, encoding="utf-8", newline="\n")
        apk = tmp / f"Railway-0.50-{name}-unsigned.apk"
        run(*godot, "--export-release", "Android", apk)
        with zipfile.ZipFile(apk) as z:
            for entry in ("assets/mobile/phone.gdc", "assets/project.binary",
                          "lib/arm64-v8a/libgodot_android.so", "lib/x86_64/libgodot_android.so"):
                z.getinfo(entry)
            for f in (app / "data").rglob("*.json"):
                z.getinfo("assets/" + f.relative_to(app).as_posix())
        run(*atlas, "--verify")
        apk.replace(OUT / apk.name)
        print(OUT / apk.name, flush=True)


if __name__ == "__main__":
    adb = SDK / "platform-tools/adb.exe"
    for required in (JAVA / "bin/java.exe", SDK / "build-tools/36.0.0/aapt2.exe", adb, TEMPLATE):
        if not required.is_file():
            raise FileNotFoundError(required)
    OUT.mkdir(exist_ok=True)
    # Godot can start an adb daemon inside the temporary project. On Windows
    # that keeps the folder open. Use a separate local server for this build.
    with socket.socket() as sock:
        sock.bind(("127.0.0.1", 0))
        port = str(sock.getsockname()[1])
    os.environ["ANDROID_ADB_SERVER_PORT"] = port
    os.environ["ADB_SERVER_SOCKET"] = f"tcp:localhost:{port}"
    with tempfile.TemporaryDirectory(dir=OUT) as work:
        try:
            export(Path(work))
        finally:
            subprocess.run([adb, "-P", port, "kill-server"], timeout=20)
