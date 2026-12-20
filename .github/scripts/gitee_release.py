"""Sync GitHub Release notes and READMEs to Gitee as text only with GitHub links."""
import argparse
import base64
import json
import os
from pathlib import Path
import re
import subprocess
import time

import requests

MARKER = "<!-- gallhall/venera-v automated mirror -->"
DEFAULT_GITHUB_REPO = "gallhall/venera-v"
README_FILES = ("README.md", "README.en.md")
README_SYNC_ATTEMPTS = 3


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


def rewrite_readme_for_gitee(text, github_repo=DEFAULT_GITHUB_REPO, branch="master", *, asset_ref=None):
    cdn_base = f"https://cdn.jsdelivr.net/gh/{github_repo}@{asset_ref or branch}/"
    blob_base = f"https://github.com/{github_repo}/blob/{branch}/"

    def is_relative(target):
        return bool(target) and not target.startswith(("//", "#")) and not re.match(r"^[a-zA-Z][a-zA-Z0-9+.-]*:", target)

    def replace_html_attr(match):
        attr, quote, target = match.groups()
        if not is_relative(target):
            return match.group(0)
        return f"{attr}={quote}{cdn_base}{target.removeprefix('./')}{quote}"

    def replace_md_link(match):
        prefix, target = match.groups()
        path = target.removeprefix("./")
        if not is_relative(target) or path in README_FILES:
            return match.group(0)
        # A clickable screenshot has two destinations: the preview and the full image.
        image = prefix.startswith("!") or re.search(
            r"\.(?:png|jpe?g|gif|webp|svg|avif)(?:\?|$)", path, re.I
        )
        return f"{prefix}{cdn_base if image else blob_base}{path}"

    updated = re.sub(r'\b(src|href)=(["\'])([^"\']+)\2', replace_html_attr, text)
    # Leave fragments, optional titles and closing parentheses in the original text.
    updated = re.sub(r'(!\[[^\]\n]*\]\(|\]\()([^)#\s]+)', replace_md_link, updated)
    return updated


class Mirror:
    def __init__(self, repository, token, github_repo=DEFAULT_GITHUB_REPO, *, asset_ref=None):
        if not re.fullmatch(r"[A-Za-z0-9_-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*", repository):
            raise ValueError("Set GITEE_REPO to owner/repository")
        if not re.fullmatch(r"[A-Za-z0-9_-]+/[A-Za-z0-9_-][A-Za-z0-9_.-]*", github_repo):
            raise ValueError("Invalid GitHub repository")
        if not token:
            raise ValueError("Missing GITEE_TOKEN secret")
        self.api = f"https://api.gitee.com/api/v5/repos/{repository}"
        self.github_repo = github_repo
        self.asset_ref = asset_ref
        self.session = requests.Session()
        self.headers = {"Authorization": f"token {token}"}

    def request(self, method, path, allow_not_found=False, **kwargs):
        print(f"Gitee {method} {path}", flush=True)
        response = self.session.request(
            method,
            self.api + path,
            headers=self.headers.copy(),
            timeout=(30, 60),
            allow_redirects=False,
            **kwargs,
        )
        if allow_not_found and response.status_code == 404:
            return None
        if response.status_code >= 500 or response.status_code == 429:
            response.raise_for_status()
        if not 200 <= response.status_code < 300:
            raise RuntimeError(f"Gitee {method} {path}: HTTP {response.status_code}")
        return response.json() if response.content and method != "DELETE" else None

    def sync_readmes_only(self, repo_root):
        # Re-read the remote SHA after a timeout, even if a write may have succeeded.
        for attempt in range(1, README_SYNC_ATTEMPTS + 1):
            try:
                branch = self.request("GET", "")["default_branch"]
                self.sync_readmes(repo_root, branch)
                return
            except (requests.Timeout, requests.ConnectionError, requests.HTTPError):
                if attempt == README_SYNC_ATTEMPTS:
                    raise
                time.sleep(5 * attempt)

    def sync_readmes(self, repo_root, branch):
        for filename in README_FILES:
            file_path = Path(repo_root) / filename
            if not file_path.is_file():
                continue
            desired = rewrite_readme_for_gitee(
                file_path.read_text(encoding="utf-8"),
                self.github_repo,
                asset_ref=self.asset_ref,
            )
            encoded = base64.b64encode(desired.encode("utf-8")).decode("ascii")
            existing = self.request("GET", f"/contents/{filename}", allow_not_found=True, params={"ref": branch})
            if isinstance(existing, dict) and existing.get("content"):
                current_text = base64.b64decode(existing["content"]).decode("utf-8", errors="replace")
                if current_text == desired:
                    print(f"Gitee {filename} is already up to date", flush=True)
                    continue
                self.request(
                    "PUT",
                    f"/contents/{filename}",
                    json={
                        "content": encoded,
                        "sha": existing["sha"],
                        "branch": branch,
                        "message": f"docs: sync {filename} from GitHub",
                    },
                )
                print(f"Updated Gitee {filename}", flush=True)
            else:
                self.request(
                    "POST",
                    f"/contents/{filename}",
                    json={
                        "content": encoded,
                        "branch": branch,
                        "message": f"docs: sync {filename} from GitHub",
                    },
                )
                print(f"Created Gitee {filename}", flush=True)

    def sync(self, release, repo_root=None):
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

        branch = None
        if repo_root is not None or tag not in managed:
            branch = self.request("GET", "")["default_branch"]

        if repo_root is not None:
            self.sync_readmes(repo_root, branch)

        body = render_body(release, self.github_repo)
        if tag not in managed:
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


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--readmes-only", action="store_true")
    args = parser.parse_args()
    mirror = Mirror(
        os.environ["GITEE_REPO"],
        os.environ["GITEE_TOKEN"],
        os.environ.get("GITHUB_REPOSITORY") or DEFAULT_GITHUB_REPO,
        # A screenshot-only commit must change the URL even when its filename stays the same.
        asset_ref=subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip(),
    )
    if args.readmes_only:
        mirror.sync_readmes_only(Path("."))
        return
    metadata = json.loads(Path("release.json").read_text(encoding="utf-8"))
    if metadata["tag_name"] != os.environ["MIRROR_TAG"]:
        raise ValueError("Unexpected GitHub release")
    mirror.sync(metadata, repo_root=Path("."))


if __name__ == "__main__":
    main()
