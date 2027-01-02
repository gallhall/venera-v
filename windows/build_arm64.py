import subprocess
from pathlib import Path

from installer import package_windows

# Flutter chooses the target from Dart's ABI, not the Python process.
sdk = subprocess.check_output(["dart", "--version"], shell=True, text=True,
                              stderr=subprocess.STDOUT)
if "windows_arm64" not in sdk.lower():
    raise SystemExit("Build on Windows ARM64 with the native ARM64 Flutter SDK.")

command = ["flutter", "build", "windows"]
if Path("dart_defines.json").is_file():
    command.append("--dart-define-from-file=dart_defines.json")
subprocess.run(command, shell=True, check=True)

version = Path("pubspec.yaml").read_text(encoding="utf8").split("version: ")[1].split("+")[0]

package_windows(version, "arm64")
