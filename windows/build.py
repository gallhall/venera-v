import subprocess
import os
import re
import sys
import urllib.request
from pathlib import Path

# Build-time credentials, written by CI from repository secrets.
DEFINES = (["--dart-define-from-file=dart_defines.json"]
           if os.path.exists("dart_defines.json") else [])

file = open('pubspec.yaml', 'r')
content = file.read()
file.close()

# Failures fail the script, so that CI does not upload empty packages.
if "--no-pub" in sys.argv:
    DEFINES.append("--no-pub")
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

if os.path.exists("build/app-windows.zip"):
    os.remove("build/app-windows.zip")

version = str.split(str.split(content, 'version: ')[1], '+')[0]

subprocess.run(["tar", "-a", "-c", "-f", f"build/windows/Venera-V-{version}-windows.zip", "-C", "build/windows/x64/runner/Release", "*"]
               , shell=True, check=True)

issContent = ""
file = open('windows/build.iss', 'r')
issContent = file.read()
newContent = issContent
newContent = newContent.replace("{{version}}", version)
newContent = newContent.replace("{{root_path}}", os.getcwd())
file.close()
file = open('windows/build.iss', 'w')
file.write(newContent)
file.close()

if not os.path.exists("windows/ChineseSimplified.isl"):
    # download ChineseSimplified.isl
    url = "https://cdn.jsdelivr.net/gh/kira-96/Inno-Setup-Chinese-Simplified-Translation@latest/ChineseSimplified.isl"
    urllib.request.urlretrieve(url, 'windows/ChineseSimplified.isl')

try:
    subprocess.run(["iscc", "windows/build.iss"], shell=True, check=True)
finally:
    with open('windows/build.iss', 'w') as file:
        file.write(issContent)
