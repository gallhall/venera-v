"""Run with python -B windows/test_portable_update.py on Windows."""
import hashlib
import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path
from zipfile import ZipFile

from portable_package import compile_updater, package_portable

ARCH = "arm64" if os.environ.get("RUNNER_ARCH") == "ARM64" else "x64"


class PortableUpdateTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="便携版 test ")
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        self.app = self.base / "venera-v.exe"
        compile_updater(self.app, "/main:PortableTests", Path(__file__).with_name("portable_update_test.cs"), arch=ARCH)

    def test_rename_custom_folder_conflict_rollback_locked_file_and_shortcut(self):
        with tempfile.TemporaryDirectory(prefix="Venera shortcuts ") as shortcuts:
            result = subprocess.run([self.app, "tests", shortcuts], cwd=self.base, timeout=25)
        if result.returncode:
            self.fail((self.base / "failure.txt").read_text())

    def prepare_release(self):
        work = self.base / "work"
        work.mkdir()
        root = self.base / "Venera-V-3.6.6-windows"
        root.mkdir()
        shutil.copy(self.app, root / self.app.name)
        release = self.base / ARCH / "runner/Release"
        (release / "data").mkdir(parents=True)
        shutil.copy(self.app, release / self.app.name)
        (release / "flutter_windows.dll").write_bytes(b"plugin")
        (release / "data/app.so").write_bytes(b"data")
        long_name = "data/" + "a" * 115 + ".dat"
        (release / long_name).write_bytes(b"long")
        package_portable(self.base, "3.6.7", arch=ARCH)
        helper = "portable-update.exe"
        compile_updater(work / helper, "/define:TEST", arch=ARCH)
        package, = self.base.glob("Venera-V-3.6.7-windows*.zip")
        with ZipFile(package) as archive:
            self.assertIn(helper, archive.namelist())
            self.assertIn("data/app.so", archive.namelist())
        digest = hashlib.sha256(package.read_bytes()).hexdigest()
        return root, work, package, digest

    def test_cancel_leaves_old_application_untouched(self):
        root, work, package, digest = self.prepare_release()
        subprocess.run([root / self.app.name, "cancel", package, digest], cwd=root, timeout=25, check=True)
        self.assertTrue((work / "ready").exists())
        self.assertEqual(list(root.iterdir()), [root / self.app.name])

    def test_reject_bad_checksum_and_unsafe_or_incomplete_zip(self):
        root, work, package, digest = self.prepare_release()
        for entry in [None, "../outside.txt", "data/app.so"]:
            if entry:
                with ZipFile(package, "w") as archive:
                    archive.writestr(entry, b"bad")
                digest = hashlib.sha256(package.read_bytes()).hexdigest()
            else:
                digest = "0" * 64
            result = subprocess.run([root / self.app.name, "parent", package, digest], cwd=root, timeout=25)
            self.assertEqual(result.returncode, 2)
            self.assertFalse((work / "ready").exists())
            self.assertEqual((work / "error").read_text(), "invalid")
            (work / "error").unlink()
            self.assertEqual(list(root.iterdir()), [root / self.app.name])

    def test_slow_failure_before_first_frame_restores_old_application(self):
        root, work, package, digest = self.prepare_release()
        (root / "fail-before-frame").touch()
        subprocess.run([root / self.app.name, "parent", package, digest],
                       cwd=root, timeout=25, check=True)
        for _ in range(160):
            if (root / "started").exists() and (root / "started").read_text() == "restored":
                break
            time.sleep(.1)
        self.assertTrue((work / "error").exists())
        self.assertEqual((root / "started").read_text(), "restored")
        self.assertFalse((root / "data/app.so").exists())
        self.assertFalse((self.base / "Venera-V-3.6.7-windows").exists())

    def test_real_helper_waits_for_exit_and_restarts(self):
        root, work, package, digest = self.prepare_release()
        result = subprocess.run([root / self.app.name, "parent", package, digest],
                                cwd=root, timeout=25)
        if result.returncode:
            self.fail((work / "error").read_text() if (work / "error").exists() else "Updater failed")
        root = self.base / "Venera-V-3.6.7-windows"
        for _ in range(150):
            if (root / "started").exists() and not list(root.glob(".venera-update-*")):
                break
            time.sleep(.1)
        if (work / "error").exists():
            time.sleep(1)
            self.fail((work / "error").read_text())
        self.assertTrue((root / "started").exists())
        self.assertEqual((root / "data/app.so").read_bytes(), b"data")
        self.assertEqual((root / ("data/" + "a" * 115 + ".dat")).read_bytes(), b"long")
        self.assertFalse(list(root.glob(".venera-update-*")))
        time.sleep(1)


if __name__ == "__main__":
    unittest.main()
