"""Summarize recurring vendor diagnostics after a successful macOS build."""

from collections import Counter
from pathlib import Path
import os
import re
import sys


def category(line):
    # Never fold app warnings, uninitialized values or new diagnostic classes.
    match = re.search(
        r"/(?:\.pub-cache/(?:git|hosted/[^/]+)|build/macos/Build/Products/Release)/"
        r"(flutter_qjs|zip_flutter|flutter_inappwebview|local_notifier)(?:-[^/]+)?/",
        line,
    )
    if not match:
        return None
    flag = re.search(r"\[(-W(?:shorten-64-to-32|comma|documentation|deprecated-declarations))\]", line)
    if flag:
        return match[1], flag[1]
    if " deprecated" in line:
        return match[1], "deprecated"
    return None


def report(lines, output):
    counts = Counter()
    warnings = []
    for line in lines:
        if "warning:" not in line:
            continue
        warnings.append(line)
        key = category(line)
        if key:
            counts[key] += 1
        if not key or counts[key] == 1:
            print(line.rstrip())
    if warnings:
        output.write_text("".join(warnings), encoding="utf-8")
    summary = [
        "### macOS compiler warnings",
        f"{len(warnings)} warnings, {sum(counts.values()) - len(counts)} repeated "
        "diagnostics grouped. See the macos_warnings artifact for every location.",
        "",
        *[f"- {pod} · {kind} × {n}" for (pod, kind), n in counts.most_common()],
    ]
    print("\n".join(summary))
    if os.getenv("GITHUB_STEP_SUMMARY"):
        with open(os.environ["GITHUB_STEP_SUMMARY"], "a", encoding="utf-8") as file:
            print(*summary, sep="\n", file=file)


if __name__ == "__main__":
    with open(sys.argv[1], encoding="utf-8", errors="replace") as log:
        report(log, Path(sys.argv[2]))
