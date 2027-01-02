"""Build an Inno Setup installer and a separate flat portable ZIP."""
import ctypes
import os
from pathlib import Path
import shutil
import re
import subprocess
import tempfile

from portable_package import package_portable


def compiler():
    explicit = os.getenv("ISCC")
    candidates = [explicit] if explicit else [
        str(Path(os.environ[base]) / folder / "ISCC.exe")
        for base in ("ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA")
        if base in os.environ
        for folder in ("Inno Setup 7", "Programs/Inno Setup 7")
    ] + [shutil.which("iscc")]
    for item in candidates:
        if item and Path(item).is_file() and (
            Path(item).parent / "Languages/ChineseSimplified.isl"
        ).is_file():
            return item
    raise FileNotFoundError(
        "Install Inno Setup 7 with ChineseSimplified.isl, or set ISCC to its ISCC.exe."
    )


def check_runner(release, version, arch):
    runner = (release / "venera-v.exe").resolve()
    for name in ("flutter_windows.dll", "rhttp.dll", "sqlite3.dll", "libmpv-2.dll",
                 "data/icudtl.dat", "data/flutter_assets/AssetManifest.bin"):
        file = release / name
        if not file.is_file() or not file.stat().st_size:
            raise ValueError(f"Missing or empty component: {name}")
    with (release / "data/app.so").open("rb") as f:
        header = f.read(20)
    # Dart AOT on Windows is a little-endian ELF64 image, not a PE DLL.
    if (header[:6] != b"\x7fELF\x02\x01" or
            int.from_bytes(header[18:20], "little") != {"x64": 62, "arm64": 183}[arch]):
        raise ValueError(f"data/app.so: expected {arch} ELF64")
    api = ctypes.windll.version
    size = api.GetFileVersionInfoSizeW(str(runner), None)
    data = ctypes.create_string_buffer(size)
    info = ctypes.POINTER(ctypes.c_uint32)()
    length = ctypes.c_uint()
    if not size or not api.GetFileVersionInfoW(str(runner), 0, size, data) or not api.VerQueryValueW(
        data, "\\", ctypes.byref(info), ctypes.byref(length)
    ) or length.value < 16:
        raise ValueError(f"Missing version: {runner}")
    actual = f"{info[2] >> 16}.{info[2] & 65535}.{info[3] >> 16}"
    if actual != version:
        raise ValueError(f"Expected {version}, got {actual}")
    # The runner alone cannot detect an x64 plugin in an ARM64 payload.
    for binary in (runner, *release.rglob("*.dll")):
        with binary.open("rb") as f:
            f.seek(60)
            f.seek(int.from_bytes(f.read(4), "little"))
            if f.read(4) != b"PE\0\0":
                raise ValueError(f"Invalid Windows binary: {binary.name}")
            machine = int.from_bytes(f.read(2), "little")
        if machine != {"x64": 0x8664, "arm64": 0xaa64}[arch]:
            raise ValueError(f"{binary.name}: expected {arch}, got {machine:x}")


HERE = Path(__file__).resolve().parent


def stage_release(release, payload):
    # CMake may leave DLLs from removed plugins in an incremental build.
    # Only the runner is linked directly into the destination, so it can
    # be absent from install_manifest.txt.
    release = release.resolve()
    if release.parent.name.lower() == "runner":
        manifest = release.parent.parent / "install_manifest.txt"
        files = {Path(line).resolve() for line in manifest.read_text(encoding="utf8").splitlines() if line}
        files.add(release / "venera-v.exe")
    else:
        # Explicit standalone payload, e.g. an integration test fixture.
        files = {file for file in release.rglob("*") if file.is_file()}
    for file in files:
        relative = file.relative_to(release)
        if file.name.lower() == "portable-update.exe" or file.suffix.lower() == ".pdb":
            continue
        dest = payload / relative
        dest.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(file, dest)
    for required in ("flutter_windows.dll", "data/app.so", "venera-v.exe"):
        if not (payload / required).is_file():
            raise ValueError(f"Missing packaged component: {required}")


def package_windows(version, arch="x64", *, output=None, release=None, template=None):
    if arch not in ("x64", "arm64") or not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise ValueError((version, arch))
    output = (output or HERE.parent / "build/windows").resolve()
    output.mkdir(parents=True, exist_ok=True)
    release = release or output / arch / "runner/Release"
    suffix = "-arm64" if arch == "arm64" else ""
    template = template or HERE / "build.iss"
    with tempfile.TemporaryDirectory(dir=output) as tmp:
        work = Path(tmp)
        payload = work / "payload"
        stage_release(release, payload)
        check_runner(payload, version, arch)
        subprocess.run([
            compiler(), "/Q", f"/O{work}", f"/DRootPath={HERE.parent}",
            f"/DMyAppVersion={version}", f"/DPayload={payload}",
            *(["/DArmBuild"] if arch == "arm64" else []), template,
        ], check=True)
        package_portable(work, version, arch=arch, release=payload)
        stem = f"Venera-V-{version}-windows{suffix}"
        for extension in (".zip", "-installer.exe"):
            (work / (stem + extension)).replace(output / (stem + extension))
