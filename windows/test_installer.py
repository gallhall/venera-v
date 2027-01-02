"""Run python -B windows/test_installer.py. Set VENERA_TEST_UI=1 for interactive checks."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import unittest
import uuid
from zipfile import ZipFile

from installer import HERE, check_runner, package_windows, stage_release

# No user profile access. Only the test fixture uses the PROBE variable.
RUNNER = r"""
using System.IO;
[assembly:System.Reflection.AssemblyFileVersion("VERSION.0")]
class Probe {
    static void Main() {
        File.AppendAllText(System.Environment.GetEnvironmentVariable("PROBE"), "VERSION\n");
    }
}
"""
APP = "venera-v.exe"
DLLS = ("flutter_windows.dll", "rhttp.dll", "sqlite3.dll", "libmpv-2.dll")
DATA = ("data/icudtl.dat", "data/flutter_assets/AssetManifest.bin")
ELF = b"\x7fELF\x02\x01" + bytes(12) + b"\x3e\x00"
FLAGS = ["/CURRENTUSER", "/VERYSILENT", "/NORESTART", "/SUPPRESSMSGBOXES",
         "/NOCLOSEAPPLICATIONS", "/TASKS=!desktopicon,!startmenuicon"]


class Staging(unittest.TestCase):
    def test_excludes_stale_files_and_rejects_foreign_manifest_paths(self):
        with tempfile.TemporaryDirectory() as tmp:
            base = Path(tmp)
            release = base / "runner/Release"
            (release / "data").mkdir(parents=True)
            for name in (APP, "flutter_windows.dll", "data/app.so", "obsolete.dll", "notes.txt"):
                (release / name).write_text(name)
            manifest = base / "install_manifest.txt"
            manifest.write_text(f"{release / 'flutter_windows.dll'}\n{release / 'data/app.so'}\n", encoding="utf8")
            payload = base / "payload"
            stage_release(release, payload)
            self.assertTrue((payload / APP).exists())
            self.assertFalse((payload / "obsolete.dll").exists())
            self.assertFalse((payload / "notes.txt").exists())
            manifest.write_text(str(base / "foreign.dll"), encoding="utf8")
            with self.assertRaises(ValueError):
                stage_release(release, base / "bad")


@unittest.skipUnless(os.name == "nt" and __name__ == "__main__", "temporary Inno registration")
class Integration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        tmp = tempfile.TemporaryDirectory(prefix="Venera QA ")
        cls.addClassCleanup(tmp.cleanup)
        cls.base = Path(tmp.name)
        template = cls.base / "test.iss"
        guid = str(uuid.uuid4()).upper()
        cls.name = f"Venera QA {guid[:8]}"
        cls.key = rf"Software\Microsoft\Windows\CurrentVersion\Uninstall\{{{guid}}}_is1"
        # Trigger an Inno error after file copy, during registry processing.
        # A registry key component over 255 characters is invalid on Windows.
        injection = r"""
[Registry]
Root: HKCU; Subkey: "Software\VeneraQA-GUID\TOO_LONG"; ValueName: "QA"; ValueType: string; ValueData: "test"; Check: FileExists(ExpandConstant('{app}\fault'))
""".replace("GUID", guid).replace("TOO_LONG", "x" * 300)
        # Keep even the interactive test's links inside its temporary app folder.
        ui = (HERE / "installer_ui.iss").read_text(encoding="utf8")
        template.write_text((HERE / "build.iss").read_text(encoding="utf8")
                            .replace("CF527932-D0D5-4323-A7A9-5759CA5E2898", guid)
                            .replace('"Venera-V"', f'"{cls.name}"')
                            .replace("{autodesktop}", r"{app}\desktop")
                            .replace("{autoprograms}", r"{app}\programs")
                            .replace(r'#include RootPath + "\windows\installer_ui.iss"',
                                     ui.replace("Venera-V Setup", cls.name)) + injection, encoding="utf8")
        for version in ("7.1.0", "7.2.0"):
            out = cls.base / version
            payload = out / "payload"
            (payload / "data").mkdir(parents=True)
            source = out / "probe.cs"
            source.write_text(RUNNER.replace("VERSION", version))
            csc = Path(os.environ["SystemRoot"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
            subprocess.run([csc, "/nologo", "/target:winexe", "/platform:x64",
                            f"/out:{payload / APP}", source], check=True)
            for name in DLLS:
                shutil.copyfile(payload / APP, payload / name)
            for name in DATA:
                (payload / name).parent.mkdir(parents=True, exist_ok=True)
                (payload / name).write_text(version)
            (payload / "data/app.so").write_bytes(ELF + version.encode())
            package_windows(version, output=out, release=payload, template=template)

    def setUp(self):
        self.root = self.base / ("测试 " + self._testMethodName)
        self.root.mkdir()
        self.trace = self.root / "trace"
        self.env = dict(os.environ, PROBE=str(self.trace))
        self.addCleanup(self.uninstall)

    def launch(self):
        subprocess.run([self.root / APP], env=self.env, cwd=self.root, timeout=25, check=True)
        return self.trace.read_text().splitlines()[-1]

    def setup(self, version):
        exe, = (self.base / version).glob("*.exe")
        return subprocess.run([exe, "/DIR=" + str(self.root), *FLAGS], timeout=45).returncode

    def uninstall(self):
        exe = self.root / "unins000.exe"
        if exe.exists():
            subprocess.run([exe, *FLAGS], timeout=45, check=True)
            for _ in range(100):
                if not exe.exists():
                    break
                time.sleep(.1)

    def test_upgrade_repair_and_uninstall(self):
        personal = self.root / "user.db"
        personal.write_text("user")
        self.assertEqual(self.setup("7.1.0"), 0)
        self.assertEqual(self.launch(), "7.1.0")
        self.assertFalse((self.root / "versions").exists())
        extra = self.root / "my-plugin.dll"
        extra.write_bytes(b"mine")
        self.assertEqual(self.setup("7.2.0"), 0)
        self.assertEqual(self.launch(), "7.2.0")
        self.assertEqual(self.setup("7.2.0"), 0)
        self.assertEqual((self.root / "data/app.so").read_bytes(), ELF + b"7.2.0")
        self.assertEqual(self.launch(), "7.2.0")
        self.assertFalse(list(self.root.rglob("portable-update.exe")))
        self.uninstall()
        self.assertFalse((self.root / APP).exists())
        self.assertEqual(extra.read_bytes(), b"mine")
        self.assertEqual(personal.read_text(), "user")

    @unittest.skipUnless(os.getenv("VENERA_TEST_UI") == "1", "requires an interactive desktop")
    def test_interactive(self):
        from test_installer_ui import exercise
        exe, = (self.base / "7.1.0").glob("*.exe")
        exercise(self, exe)

    def test_locked_file_and_retry(self):
        self.assertEqual(self.setup("7.1.0"), 0)
        with (self.root / APP).open("rb"):
            self.assertNotEqual(self.setup("7.2.0"), 0)
        self.assertEqual(self.launch(), "7.1.0")
        self.assertEqual(self.setup("7.2.0"), 0)
        self.assertEqual(self.launch(), "7.2.0")

    def test_failure_after_copy_is_reported(self):
        self.assertEqual(self.setup("7.1.0"), 0)
        (self.root / "fault").touch()
        self.assertNotEqual(self.setup("7.2.0"), 0)
        # Inno may already have overwritten files when a later step fails.
        # Record the pre-retry state separately from the repair assertions.
        import winreg

        def registered_version():
            with winreg.OpenKey(winreg.HKEY_CURRENT_USER, self.key, 0,
                                winreg.KEY_READ | winreg.KEY_WOW64_64KEY) as key:
                return winreg.QueryValueEx(key, "DisplayVersion")[0]

        print("Before repair (EXE, data, registration):", self.launch(),
              (self.root / "data/app.so").read_bytes()[len(ELF):], registered_version())
        (self.root / "fault").unlink()
        self.assertEqual(self.setup("7.2.0"), 0)
        self.assertEqual(self.launch(), "7.2.0")
        self.assertEqual((self.root / "data/app.so").read_bytes(), ELF + b"7.2.0")
        self.assertEqual(registered_version(), "7.2.0")

    def test_portable_is_flat(self):
        with ZipFile(next((self.base / "7.1.0").glob("*.zip"))) as z:
            self.assertEqual(set(z.namelist()), {APP, "portable-update.exe",
                                                *DLLS, *DATA, "data/app.so"})
            z.extractall(self.root)
        self.assertEqual(self.launch(), "7.1.0")

    def test_package_version(self):
        with self.assertRaises(ValueError):
            check_runner(self.base / "7.1.0/payload", "7.3.0", "x64")

    def test_mixed_architectures_rejected(self):
        shutil.copytree(self.base / "7.1.0/payload", self.root, dirs_exist_ok=True)
        dll = self.root / "rhttp.dll"
        shutil.copyfile(self.root / "flutter_windows.dll", dll)
        with dll.open("r+b") as f:
            f.seek(60)
            f.seek(int.from_bytes(f.read(4), "little") + 4)
            f.write((0xaa64).to_bytes(2, "little"))
        with self.assertRaisesRegex(ValueError, "rhttp.dll"):
            check_runner(self.root, "7.1.0", "x64")

    def test_wrong_aot_and_missing_native_library(self):
        shutil.copytree(self.base / "7.1.0/payload", self.root, dirs_exist_ok=True)
        (self.root / "data/app.so").write_bytes(ELF[:18] + b"\xb7\x00")
        with self.assertRaisesRegex(ValueError, "app.so"):
            check_runner(self.root, "7.1.0", "x64")
        (self.root / "rhttp.dll").unlink()
        with self.assertRaisesRegex(ValueError, "rhttp.dll"):
            check_runner(self.root, "7.1.0", "x64")


if __name__ == "__main__":
    unittest.main(verbosity=2)
