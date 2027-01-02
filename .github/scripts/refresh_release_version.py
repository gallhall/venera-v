import argparse
from dataclasses import dataclass
from datetime import datetime, timezone
from email.utils import parsedate_to_datetime
from enum import Enum, auto
import json
import os
from pathlib import Path
from urllib.parse import unquote
import re
import subprocess
import time


VERSION = r"(0|[1-9][0-9]*)\.([0-9])\.([0-9])"
PUBSPEC_VERSION = re.compile(
    rf"^version:[ \t]+{VERSION}\+(0|[1-9][0-9]*)[ \t]*(?:#[^\r\n]*)?\r?$", re.M
)
MAX_SECONDS = 600
MAX_COMMAND_SECONDS = 20
BRANCH_REF = "refs/heads/master"


def release_version(tag):
    match = re.fullmatch(rf"v{VERSION}", tag)
    if not match:
        raise ValueError(f"Invalid release tag: {tag!r}")
    major, minor, patch = map(int, match.groups())
    return major, minor, patch, major * 100 + minor * 10 + patch


def pubspec_version(body):
    matches = PUBSPEC_VERSION.findall(body)
    if len(matches) != 1:
        raise ValueError("Expected one full version in pubspec.yaml")
    return tuple(map(int, matches[0]))


def version_text(version):
    return "{}.{}.{}+{}".format(*version) if version else "unavailable"


class RefreshError(Exception):
    pass


class DeadlineExceeded(RefreshError):
    pass


class MasterUpdate(Enum):
    SUPERSEDED = auto()
    UNCHANGED = auto()
    ADVANCED = auto()
    PENDING_REVIEW = auto()


class Budget:
    def __init__(self, seconds=MAX_SECONDS):
        self.seconds = seconds
        self.deadline = time.monotonic() + seconds

    def remaining(self):
        seconds = self.deadline - time.monotonic()
        if seconds <= 0:
            duration = f"{self.seconds // 60}-minute" if self.seconds % 60 == 0 else f"{self.seconds}-second"
            raise DeadlineExceeded(f"{duration} verification deadline reached")
        return seconds

    def sleep(self, seconds):
        time.sleep(min(seconds, self.remaining()))

    def run(self, command, *, cwd=None, timeout=MAX_COMMAND_SECONDS):
        return subprocess.run(
            command, cwd=cwd, text=True, encoding="utf-8", errors="replace",
            capture_output=True, timeout=min(timeout, self.remaining()),
        )


def update_master(repo, tag, expected, budget, metadata=None, *, wait_for_merge=True):
    def run(*command):
        try:
            result = budget.run(command, cwd=repo)
        except subprocess.TimeoutExpired as error:
            raise RefreshError(f"{' '.join(command[:2])} timed out") from error
        if result.returncode:
            raise RefreshError(result.stderr.strip() or f"{command[0]} failed")
        return result.stdout

    # The release operator merges the version and legacy manifest together.
    # Never push to master, even when rerunning a partially completed release.
    branch = f"release/metadata-{tag}"
    proposed = False
    while True:
        for delay in (2, 4, None):
            try:
                run("git", "fetch", "--no-tags", "--depth=1", "origin", BRANCH_REF)
                break
            except DeadlineExceeded:
                raise
            except RefreshError as error:
                if delay is None:
                    raise
                print(f"Git fetch failed. Retrying in {delay}s: {error}", flush=True)
                budget.sleep(delay)
        current = pubspec_version(run("git", "show", "FETCH_HEAD:pubspec.yaml"))
        if current[:3] > expected[:3]:
            print(f"Master has newer version {version_text(current)}. Skipping {tag}")
            return MasterUpdate.SUPERSEDED
        if current == expected and (not metadata or (
            run("git", "ls-tree", "--name-only", "FETCH_HEAD", "update.json").strip()
            and run("git", "show", "FETCH_HEAD:update.json").strip()
            == metadata.read_text(encoding="utf-8").strip()
        )):
            print(f"Confirmed master has {version_text(current)}")
            return MasterUpdate.ADVANCED if proposed else MasterUpdate.UNCHANGED
        if current > expected:
            raise RefreshError(
                f"Master has {version_text(current)} for {tag}. "
                f"Expected {version_text(expected)}. Refusing to lower the build number"
            )
        if proposed:
            budget.sleep(15)
            continue

        run("git", "checkout", "--detach", "--force", "FETCH_HEAD")
        run("bash", ".github/scripts/set_version.sh", tag)
        if metadata and metadata.is_file():
            (repo / "update.json").write_bytes(metadata.read_bytes())
            run("git", "add", "update.json")
        if pubspec_version((repo / "pubspec.yaml").read_text(encoding="utf-8")) != expected:
            raise RefreshError("set_version.sh generated an unexpected version")
        run(
            "git", "-c", "user.name=github-actions[bot]",
            "-c", "user.email=41898282+github-actions[bot]@users.noreply.github.com",
            "commit", "-am", f"chore: version {tag[1:]}",
        )
        ref = f"refs/heads/{branch}"
        if run("git", "ls-remote", "origin", ref).strip():
            run("git", "fetch", "--no-tags", "origin", ref)
            if run("git", "diff", "--name-only", "HEAD", "FETCH_HEAD", "--",
                   "pubspec.yaml", "lib/foundation/app.dart", "update.json").strip():
                raise RefreshError(f"Existing {branch} differs from expected release files")
        else:
            run("git", "push", "origin", f"HEAD:{ref}")
        if not wait_for_merge:
            return MasterUpdate.PENDING_REVIEW
        print(f"Waiting for PR from {branch} to master", flush=True)
        proposed = True


@dataclass(frozen=True)
class Response:
    status: str
    body: str = ""
    retry_after: str = ""

    def version(self):
        if self.status == "HTTP 200":
            try:
                return pubspec_version(self.body)
            except ValueError:
                pass
        return None


def request(url, budget):
    try:
        result = budget.run([
            "curl", "-q", "--silent", "--show-error",
            "--location", "--proto-redir", "=https",
            "--max-time", str(min(MAX_COMMAND_SECONDS, budget.remaining())),
            "--write-out", "\n%{http_code}\t%header{retry-after}", url,
        ])
    except subprocess.TimeoutExpired:
        return Response("timeout")
    if result.returncode == 28:
        return Response("timeout")
    if result.returncode:
        return Response(f"curl exit {result.returncode}")
    body, metadata = result.stdout.rsplit("\n", 1)
    status, retry_after = metadata.split("\t", 1)
    return Response(f"HTTP {status}", body, retry_after.strip())


def retry_delay(value):
    if value.isascii() and value.isdecimal():
        return int(value)
    if value:
        try:
            deadline = parsedate_to_datetime(value)
            if deadline.tzinfo is None:
                deadline = deadline.replace(tzinfo=timezone.utc)
            return max(0, (deadline - datetime.now(timezone.utc)).total_seconds())
        except (ValueError, OverflowError):
            pass
    return 0


def check_purge(response, path):
    if response.status != "HTTP 200":
        return False, response.status == "HTTP 429", response.status
    try:
        body = json.loads(response.body)
        status = body["status"]
        result = body["paths"][path]
        throttled, providers = result["throttled"], result["providers"]
    except (ValueError, KeyError, TypeError):
        return False, False, "HTTP 200 with an invalid purge response or missing path"
    accepted = (
        status == "finished" and throttled is False
        and isinstance(providers, dict) and providers
        and all(value is True for value in providers.values())
    )
    details = f"HTTP 200, status={status!r}, throttled={throttled!r}, providers={providers!r}"
    return bool(accepted), throttled is True, details


def refresh_cdn(repository, expected, budget, *, master_advanced=False):
    upstream_url = f"https://raw.githubusercontent.com/{repository}/master/pubspec.yaml"
    path = f"/gh/{repository}@master/pubspec.yaml"
    cdn_url = f"https://cdn.jsdelivr.net{path}"
    purge_url = f"https://purge.jsdelivr.net{path}"
    upstream, cdn = Response("not requested"), Response("not requested")
    last_cdn_version = None
    purge_ok, purge_status = True, "not requested"
    upstream_checks = cdn_checks = purges = 0
    next_purge = 0
    poll_delay = 15

    def confirm_upstream():
        nonlocal upstream, upstream_checks
        delay = 15
        while True:
            upstream = request(upstream_url, budget)
            upstream_checks += 1
            current = upstream.version()
            print(f"GitHub read {upstream_checks}: {upstream.status}, {version_text(current)}", flush=True)
            if current == expected:
                return True
            if current is not None and current[:3] > expected[:3]:
                print(f"Newer version {version_text(current)} published. Skipping refresh")
                return False
            budget.sleep(max(delay, retry_delay(upstream.retry_after)))
            delay = min(delay * 2, 60)

    try:
        if not confirm_upstream():
            return
        while True:
            cdn = request(cdn_url, budget)
            cdn_checks += 1
            current = cdn.version()
            if current is not None:
                last_cdn_version = current
            print(f"CDN read {cdn_checks}: {cdn.status}, {version_text(current)}", flush=True)
            if current == expected and purge_ok and (not master_advanced or purges > 0):
                budget.remaining()
                print(f"Verified jsDelivr serves {version_text(expected)} at {cdn_url}")
                return
            if current is not None and current[:3] > expected[:3]:
                if not confirm_upstream():
                    return
            purgeable = (
                (master_advanced and purges == 0)
                or cdn.status == "HTTP 404"
                or (cdn.status == "HTTP 200" and (current is None or current[:3] <= expected[:3]))
            )
            if purgeable and purges < 3 and time.monotonic() >= next_purge:
                if purges and not confirm_upstream():
                    return
                purge = request(purge_url, budget)
                purges += 1
                purge_ok, throttled, purge_status = check_purge(purge, path)
                prefix = "" if purge_ok else "::warning::"
                print(f"{prefix}jsDelivr purge {purges}: {purge_status}", flush=True)
                # Poll the client URL independently. Escalate the minimum gap
                # between purge requests and honor any longer server delay.
                cooldown = max(120 * purges, 300 if throttled else 0)
                cooldown = max(cooldown, retry_delay(purge.retry_after))
                next_purge = time.monotonic() + cooldown
                if not purge_ok:
                    print(f"Wait at least {cooldown:.0f}s from this attempt before repeating a purge")
                continue
            budget.sleep(max(poll_delay, retry_delay(cdn.retry_after)))
            poll_delay = min(poll_delay * 2, 60)
    except DeadlineExceeded as error:
        raise RefreshError(
            f"{error}. Expected={version_text(expected)}, "
            f"last CDN version={version_text(last_cdn_version)} ({cdn.status}, reads={cdn_checks}), "
            f"GitHub={version_text(upstream.version())} ({upstream.status}, reads={upstream_checks}), "
            f"purges={purges}, last purge={purge_status}"
        ) from error


def manifest(body, tag):
    """Compare only installer fields used by the app, independent of order."""
    try:
        data = json.loads(body)
        if (data["tag_name"] != tag or data["draft"] is not False
                or data["prerelease"] is not False):
            return None
        version = tag.removeprefix("v")
        build = version.replace(".", "")
        expected = {
            f"venera-v-{version}+{build}.dmg",
            f"venera-v-ios-{version}+{build}.ipa",
            f"Venera-V-{version}-windows.zip",
            f"Venera-V-{version}-windows-installer.exe",
            f"venera-v_{version}_amd64.deb",
            f"venera-v_{version}_arm64.deb",
            f"venera-v-{version}-{build}-x86_64.pkg.tar.zst",
            *(f"venera-v-{version}{suffix}.apk" for suffix in ("", "-arm64-v8a", "-armeabi-v7a", "-x86_64")),
        }
        # Windows ARM64 is optional as a pair, just as in check_release_assets.sh.
        with_arm64 = expected | {
            f"Venera-V-{version}-windows-arm64.zip",
            f"Venera-V-{version}-windows-arm64-installer.exe",
        }
        assets = {}
        for item in data["assets"]:
            if item["name"] == "update.json":
                continue
            name = item["name"]
            if (name not in with_arm64 or name in assets
                    or not isinstance(item["browser_download_url"], str)
                    or unquote(item["browser_download_url"]) != f"https://github.com/gallhall/venera-v/releases/download/{tag}/{name}"
                    or item["state"] != "uploaded" or type(item["size"]) is not int
                    or item["size"] <= 0 or not re.fullmatch(r"sha256:[a-fA-F0-9]{64}", item["digest"])):
                return None
            assets[item["name"]] = (item["size"], item["digest"], item["browser_download_url"])
        return assets if assets.keys() in (expected, with_arm64) else None
    except (ValueError, TypeError, KeyError):
        return None


def github_latest(repository, budget):
    response = request(f"https://api.github.com/repos/{repository}/releases/latest", budget)
    if response.status not in ("HTTP 403", "HTTP 429") or not os.environ.get("GH_TOKEN"):
        return response
    # Hosted runners share egress IPs. Only authenticate to the repository API,
    # never to a mirror or a release asset redirect.
    print(f"::warning::Anonymous GitHub latest returned {response.status}. Retrying with gh api")
    try:
        result = budget.run(["gh", "api", f"repos/{repository}/releases/latest"])
    except subprocess.TimeoutExpired:
        return Response("timeout")
    return Response("HTTP 200", result.stdout) if result.returncode == 0 else response


def verify_sources(repository, tag, published, mirror, *, legacy=True):
    """Check the actual client URLs, not a cache-busted variant."""
    budget = Budget(seconds=240)
    pending = {
        "GitHub latest": f"https://api.github.com/repos/{repository}/releases/latest",
        "Release attachment": f"https://github.com/{repository}/releases/latest/download/update.json",
    }
    if mirror:
        if not re.fullmatch(r"https://[A-Za-z0-9.-]+(?::[0-9]+)?", mirror):
            raise RefreshError("Invalid update mirror origin")
        pending["Cloudflare"] = f"{mirror}/update.json"
    for delay in (0, 15, 30, 45):
        if delay:
            budget.sleep(delay)
        for label, url in list(pending.items()):
            response = github_latest(repository, budget) if label == "GitHub latest" else request(url, budget)
            if response.status == "HTTP 200" and manifest(response.body, tag) == published:
                print(f"{label} verified {tag}, {len(published)} installers", flush=True)
                del pending[label]
            else:
                print(f"{label} not synchronized ({response.status})", flush=True)
        if not pending:
            break

    if legacy:
        try:
            refresh_legacy_manifest(repository, tag, published)
        except DeadlineExceeded as error:
            print(f"::warning::Legacy update.json refresh failed: {error}")
    if pending:
        raise RefreshError("Update endpoints not synchronized: " + ", ".join(pending))


def refresh_legacy_manifest(repository, tag, published):
    budget = Budget(seconds=180)
    path = f"/gh/{repository}@master/update.json"
    upstream = f"https://raw.githubusercontent.com/{repository}/master/update.json"
    for delay in (0, 10, 20, 30):
        if delay:
            budget.sleep(delay)
        result = request(upstream, budget)
        if result.status == "HTTP 200" and manifest(result.body, tag) == published:
            break
    else:
        print("::warning::Legacy master/update.json is not synchronized")

    accepted, _, status = check_purge(request(f"https://purge.jsdelivr.net{path}", budget), path)
    print(("" if accepted else "::warning::") + f"Metadata purge: {status}", flush=True)
    # Older clients retry Gcore on a connection failure. Its separate cache
    # may lag even after the public purge succeeds.
    legacy_budget = Budget(seconds=75)
    legacy = request(f"https://cdn.jsdelivr.net{path}", legacy_budget)
    if legacy.status != "HTTP 200" or manifest(legacy.body, tag) != published:
        print(f"::warning::Legacy jsDelivr update.json has not synchronized to {tag}")
    for filename in ("pubspec.yaml", "update.json"):
        response = request(f"https://gcore.jsdelivr.net/gh/{repository}@master/{filename}", legacy_budget)
        matches = (response.version() == release_version(tag) if filename == "pubspec.yaml"
                   else manifest(response.body, tag) == published)
        if response.status != "HTTP 200" or not matches:
            print(f"::warning::Legacy Gcore {filename} has not synchronized to {tag}")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("repo", type=Path)
    parser.add_argument("repository")
    parser.add_argument("tag")
    parser.add_argument("--metadata", type=Path)
    parser.add_argument("--validate-only", action="store_true")
    args = parser.parse_args()
    if not re.fullmatch(r"[\w.-]+/[\w.-]+", args.repository, re.ASCII):
        parser.error("Invalid GitHub repository name")

    budget = Budget()
    try:
        expected = release_version(args.tag)
        if args.metadata:
            published = manifest(args.metadata.read_text(encoding="utf-8"), args.tag)
            if published is None:
                raise RefreshError("Invalid or incomplete release metadata")
        if args.validate_only:
            if not args.metadata:
                raise RefreshError("Missing release metadata")
            return
        update = update_master(args.repo, args.tag, expected, budget, args.metadata,
                               wait_for_merge=not args.metadata)
        if update is MasterUpdate.PENDING_REVIEW:
            # GitHub Actions cannot open PRs in this repository. A human review
            # has no deadline. Verify the live release independently of master.
            url = f"https://github.com/{args.repository}/compare/master...release/metadata-{args.tag}?expand=1"
            print(f"::warning::Legacy update.json awaits a PR: {url}", flush=True)
            if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
                with open(summary, "a", encoding="utf-8") as output:
                    print(f"Legacy manifest pending review. [Open PR for {args.tag}]({url})", file=output)
            verify_sources(args.repository, args.tag, published,
                           os.environ.get("UPDATE_METADATA_URL") or os.environ.get("UPDATE_MIRROR_URL", ""),
                           legacy=False)
            return
        if update is not MasterUpdate.SUPERSEDED:
            # Bound legacy cache refresh separately so it cannot exhaust the verification budget.
            try:
                refresh_cdn(
                    args.repository, expected, Budget(seconds=120),
                    master_advanced=update is MasterUpdate.ADVANCED,
                )
            except RefreshError as error:
                if not args.metadata:
                    raise
                print(f"::warning::Legacy pubspec refresh failed: {error}")
            if args.metadata:
                verify_sources(
                    args.repository, args.tag, published,
                    os.environ.get("UPDATE_METADATA_URL") or os.environ.get("UPDATE_MIRROR_URL", ""),
                )
    except (RefreshError, ValueError) as error:
        parser.exit(
            1, f"::error::Installers were published. Update metadata failed: {error}\n"
        )


if __name__ == "__main__":
    main()
