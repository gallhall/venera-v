import subprocess
import os
import re
import sys
from pathlib import Path

from installer import package_windows

# Build-time credentials, written by CI from repository secrets.
DEFINES = (["--dart-define-from-file=dart_defines.json"]
           if os.path.exists("dart_defines.json") else [])

file = open('pubspec.yaml', 'r')
content = file.read()
file.close()

# Failures fail the script, so that CI does not upload empty packages.
command = ["flutter", "build", "windows"] + DEFINES
if os.getenv("GITHUB_ACTIONS") == "true":
    temp = Path(os.environ["RUNNER_TEMP"])
    log = temp / "windows-build.log"
    with log.open("wb") as output:
        result = subprocess.run(command, shell=True, stdout=output, stderr=subprocess.STDOUT)
    lines = log.read_text(encoding="utf-8", errors="replace").splitlines(True)
    if result.returncode:
        sys.stdout.buffer.write(log.read_bytes())
        sys.exit(result.returncode)
    seen = set()
    warnings = []
    for line in lines:
        if "warning " in line:
            warnings.append(line)
        # Collapse only repeated vendor diagnostics. Keep the first of each
        # kind per file and archive every original location for inspection.
        match = re.search(
            r"(flutter_qjs[\\/]cxx[\\/]quickjs-ng[\\/][^()]+|WebView2EnvironmentOptions\.h)"
            r"\(\d+,\d+\): warning (C4244|C4267|C4018|C4146|C4458):", line)
        if match:
            if match.groups() in seen:
                continue
            seen.add(match.groups())
        sys.stdout.buffer.write(line.encode("utf-8"))
    if warnings:
        (temp / "windows-warnings.txt").write_text("".join(warnings), encoding="utf-8")
        print(f"{len(warnings)} warnings. See windows_warnings for all locations.")
else:
    subprocess.run(command, shell=True, check=True)

version = str.split(str.split(content, 'version: ')[1], '+')[0]
package_windows(version)
