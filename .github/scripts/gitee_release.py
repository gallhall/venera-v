"""Sync GitHub Release notes to Gitee as text only with a GitHub download link."""
import json
import os
from pathlib import Path
import re

import requests

MARKER = "<!-- gallhall/venera-v automated mirror -->"
DEFAULT_GITHUB_REPO = "gallhall/venera-v"


def version(tag):
    if not re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+", tag):
        raise ValueError("Invalid tag")
    return tuple(map(int, tag[1:].split(".")))


def release_url(release, github_repo=DEFAULT_GITHUB_REPO):
    tag = release["tag_name"]
    expected_prefix = f"https://github.com/{github_repo}/releases/"
    html_url = release.get("html_url") or ""
    if html_url.startswith(expected_prefix):
        return html_url
    return f"https://github.com/{github_repo}/releases/tag/{tag}"


def render_body(release, github_repo=DEFAULT_GITHUB_REPO):
    notes = (release.get("body") or "").strip()
    link = release_url(release, github_repo)
    download_section = (
        "## 下载\n\n"
        f"安装包请前往 GitHub 仓库下载：{link}"
    )
    parts = [MARKER]
    if notes:
        parts.append(notes)
    parts.append(download_section)
    return "\n\n".join(parts)


class Mirror:
    def __init__(self, repository, token, github_repo=DEFAULT_GITHUB_REPO):
        if not re.fullmatch(r"[A-Za-z0-9_-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*", repository):
            raise ValueError("Set GITEE_REPO to owner/repository")
        if not re.fullmatch(r"[A-Za-z0-9_-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*", github_repo):
            raise ValueError("Invalid GitHub repository")
        if not token:
            raise ValueError("Missing GITEE_TOKEN secret")
        self.api = f"https://api.gitee.com/api/v5/repos/{repository}"
        self.github_repo = github_repo
        self.headers = {"Authorization": f"token {token}"}

    def request(self, method, path, **kwargs):
        print(f"Gitee {method} {path}", flush=True)
        response = requests.request(
            method,
            self.api + path,
            headers=self.headers.copy(),
            timeout=(30, 60),
            allow_redirects=False,
            **kwargs,
        )
        if response.status_code >= 500 or response.status_code == 429:
            response.raise_for_status()
        if not 200 <= response.status_code < 300:
            raise RuntimeError(f"Gitee {method} {path}: HTTP {response.status_code}")
        return response.json() if response.content and method != "DELETE" else None

    def sync(self, release):
        tag = release["tag_name"]
        current = version(tag)
        if release["draft"] or release["prerelease"]:
            return False

        releases = self.request("GET", "/releases", params={"per_page": 100})
        managed = {}
        for item in releases:
            body = item.get("body") or ""
            if body.startswith(MARKER):
                managed[item["tag_name"]] = (int(item["id"]), body)
            elif item["tag_name"] == tag:
                raise ValueError("Refusing to modify an unmanaged release")

        if any(version(t) > current for t in managed):
            print("Skipping superseded release", flush=True)
            return False

        body = render_body(release, self.github_repo)
        if tag not in managed:
            branch = self.request("GET", "")["default_branch"]
            self.request(
                "POST",
                "/releases",
                json={
                    "tag_name": tag,
                    "name": tag,
                    "target_commitish": branch,
                    "body": body,
                },
            )
            print(f"Created text-only Gitee release {tag}", flush=True)
        else:
            identifier, existing_body = managed[tag]
            if existing_body != body:
                self.request(
                    "PATCH",
                    f"/releases/{identifier}",
                    json={"name": tag, "body": body},
                )
                print(f"Updated text-only Gitee release {tag}", flush=True)
            else:
                print(f"Gitee release {tag} is already up to date", flush=True)

        for old, (identifier, _) in managed.items():
            if version(old) < current:
                self.request("DELETE", f"/releases/{identifier}")
        return True


if __name__ == "__main__":
    metadata = json.loads(Path("release.json").read_text(encoding="utf-8"))
    if metadata["tag_name"] != os.environ["MIRROR_TAG"]:
        raise ValueError("Unexpected GitHub release")
    Mirror(
        os.environ["GITEE_REPO"],
        os.environ["GITEE_TOKEN"],
        os.environ.get("GITHUB_REPOSITORY") or DEFAULT_GITHUB_REPO,
    ).sync(metadata)
