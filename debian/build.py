import subprocess
import sys
import os

# Build-time credentials, written by CI from repository secrets.
DEFINES = (["--dart-define-from-file=dart_defines.json"]
           if os.path.exists("dart_defines.json") else [])

arch = sys.argv[1]
if "--no-pub" in sys.argv:
    DEFINES.append("--no-pub")
debianContent = ''
desktopContent = ''
version = ''

with open('debian/debian.yaml', 'r') as f:
    debianContent = f.read()
with open('debian/gui/venera-v.desktop', 'r') as f:
    desktopContent = f.read()
with open('pubspec.yaml', 'r') as f:
    version = str.split(str.split(f.read(), 'version: ')[1], '+')[0]

with open('debian/debian.yaml', 'w') as f:
    content = debianContent.replace('{{Version}}', version)
    if arch == 'x64':
        content = content.replace('{{Arch}}', 'x64')
        content = content.replace('{{Architecture}}', 'amd64')
    elif arch == 'arm64':
        content = content.replace('{{Arch}}', 'arm64')
        content = content.replace('{{Architecture}}', 'arm64')
    f.write(content)
with open('debian/gui/venera-v.desktop', 'w') as f:
    f.write(desktopContent.replace('{{Version}}', version))

# A failed build fails the script, so that CI does not pass without a package.
try:
    subprocess.run(["flutter", "build", "linux"] + DEFINES, check=True)

    subprocess.run(["$HOME/.pub-cache/bin/flutter_to_debian"], shell=True, check=True)
finally:
    with open('debian/debian.yaml', 'w') as f:
        f.write(debianContent)
    with open('debian/gui/venera-v.desktop', 'w') as f:
        f.write(desktopContent)
