"""Bundle the updater only in portable releases, never in Inno Setup."""
import os
import subprocess
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile


def compile_updater(output, *extra):
    compiler = Path(os.environ["SystemRoot"]) / "Microsoft.NET/Framework64/v4.0.30319/csc.exe"
    subprocess.run([
        compiler, "/nologo", "/target:winexe", "/platform:x64",
        "/reference:System.IO.Compression.dll", "/reference:System.Windows.Forms.dll",
        "/reference:Microsoft.CSharp.dll", f"/out:{output}",
        Path(__file__).with_name("portable_update.cs"), *extra,
    ], check=True)


def package_portable(build, version):
    release = build / "x64/runner/Release"
    updater = build / "portable-update.exe"
    compile_updater(updater)
    with ZipFile(build / f"Venera-V-{version}-windows.zip", "w", ZIP_DEFLATED) as archive:
        for path in release.rglob("*"):
            if path.is_file() and path != release / updater.name:
                archive.write(path, path.relative_to(release))
        archive.write(updater, updater.name)
