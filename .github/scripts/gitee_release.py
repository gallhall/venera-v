"""Mirror published binaries only. Never expose credentials to download hosts."""
from concurrent.futures import ThreadPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import re
import time
from urllib.parse import quote

import requests
from requests_toolbelt.multipart.encoder import MultipartEncoder, MultipartEncoderMonitor

MARKER = "<!-- gallhall/venera-v automated mirror -->"


def version(tag):
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag):
        raise ValueError("Invalid tag")
    return tuple(map(int, tag[1:].split(".")))


def mirror_name(asset):
    # Match web uploads. Keep the original GitHub name for disk and checksums.
    return asset["name"].replace("+", " ")


class Mirror:
    def __init__(self, repository, token):
        if not re.fullmatch(r"[A-Za-z0-9_-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*", repository):
            raise ValueError("Set GITEE_REPO to owner/repository")
        if not token:
            raise ValueError("Missing GITEE_TOKEN secret")
        self.url = f"https://gitee.com/{repository}/releases/download"
        self.api = f"https://api.gitee.com/api/v5/repos/{repository}"
        self.headers = {"Authorization": f"token {token}"}

    def request(self, method, path, **kwargs):
        print(f"Gitee {method} {path}", flush=True)
        headers = self.headers.copy()
        if "files" in kwargs:
            # Stream in small writes: a timeout should bound inactivity, not
            # the total time it takes to send the whole installer.
            files = kwargs.pop("files")
            name = files["file"][0]
            encoder = MultipartEncoder(fields=files)
            headers["Content-Type"] = encoder.content_type
            reported = 0
            started = time.monotonic()

            def progress(monitor):
                nonlocal reported
                percent = monitor.bytes_read * 100 // monitor.len
                if percent >= reported + 5 or (reported == 0 and percent > 0):
                    reported = percent
                    speed = monitor.bytes_read / max(0.01, time.monotonic() - started) / 1024
                    print(f"{name}: {percent}% sent ({speed:.0f} KiB/s)", flush=True)

            kwargs["data"] = MultipartEncoderMonitor(encoder, progress)
        response = requests.request(method, self.api + path, headers=headers,
                                    timeout=(90, 180), allow_redirects=False, **kwargs)
        if response.status_code >= 500 or response.status_code == 429:
            response.raise_for_status()
        if not 200 <= response.status_code < 300:
            raise RuntimeError(f"Gitee {method} {path}: HTTP {response.status_code}")
        return response.json() if response.content and method != "DELETE" else None

    def verify(self, tag, asset):
        url = f"{self.url}/{tag}/{quote(mirror_name(asset), safe='')}"
        digest = hashlib.sha256()
        size = 0
        with requests.get(url, stream=True, timeout=(30, 120)) as response:
            response.raise_for_status()
            for chunk in response.iter_content(1024 * 256):
                size += len(chunk)
                if size > asset["size"]:
                    return False
                digest.update(chunk)
        return size == asset["size"] and "sha256:" + digest.hexdigest() == asset["digest"]

    def sync(self, release, outputs):
        tag = release["tag_name"]
        current = version(tag)
        if release["draft"] or release["prerelease"]:
            return
        releases = self.request("GET", "/releases", params={"per_page": 100})
        managed = {}
        for item in releases:
            if (item.get("body") or "").startswith(MARKER):
                managed[item["tag_name"]] = int(item["id"])
            elif item["tag_name"] == tag:
                raise ValueError("Refusing to modify an unmanaged release")
        if any(version(t) > current for t in managed):
            print("Skipping superseded release")
            return False
        assets = release["assets"]
        if len(assets) != 11:
            raise ValueError("Expected the complete 11-package release")
        for asset in assets:
            name = asset["name"]
            if not re.fullmatch(r"[A-Za-z0-9_.+-]+", name) or not 0 < asset["size"] <= 100_000_000:
                raise ValueError(f"Unsupported attachment: {name}")
            file = outputs / name
            with file.open("rb") as data:
                digest = hashlib.file_digest(data, "sha256").hexdigest()
            if file.stat().st_size != asset["size"] or "sha256:" + digest != asset["digest"]:
                raise ValueError(f"GitHub digest mismatch: {name}")

        if tag not in managed:
            branch = self.request("GET", "")["default_branch"]
            created = self.request("POST", "/releases", json={
                "tag_name": tag, "name": tag, "target_commitish": branch,
                "body": MARKER + "\n\n" + (release.get("body") or ""),
            })
            managed[tag] = int(created["id"])
        path = f"/releases/{managed[tag]}/attach_files"
        existing = {a["name"] for a in self.request("GET", path)}

        def transfer(asset):
            present = existing
            name = asset["name"]
            for attempt in range(3):
                try:
                    if attempt:
                        # An interrupted POST may already have stored the file.
                        time.sleep(5 * attempt)
                    # Local and cloud jobs can overlap. Recheck before a new
                    # upload, including when a prior POST lost its response.
                    if attempt or mirror_name(asset) not in present:
                        present = {a["name"] for a in self.request("GET", path)}
                    if mirror_name(asset) not in present:
                        print(f"Uploading {name}", flush=True)
                        with (outputs / name).open("rb") as data:
                            self.request("POST", path, files={"file": (mirror_name(asset), data)})
                    if not self.verify(tag, asset):
                        raise ValueError(f"Gitee digest mismatch: {name}")
                    print(f"Verified {name}", flush=True)
                    break
                except requests.RequestException as exc:
                    if attempt == 2:
                        raise
                    print(f"{name}: {type(exc).__name__}, retrying", flush=True)

        with ThreadPoolExecutor(max_workers=6) as pool:
            list(pool.map(transfer, sorted(assets, key=lambda a: -a["size"])))

        # Only retire our own older releases after all anonymous reads succeeded.
        for old, identifier in managed.items():
            if version(old) < current:
                self.request("DELETE", f"/releases/{identifier}")
        return True


if __name__ == "__main__":
    metadata = json.loads(Path("release.json").read_text(encoding="utf-8"))
    if metadata["tag_name"] != os.environ["MIRROR_TAG"]:
        raise ValueError("Unexpected GitHub release")
    Mirror(os.environ["GITEE_REPO"], os.environ["GITEE_TOKEN"]).sync(metadata, Path("outputs"))
