#!/usr/bin/env python3
"""Cuts every tie between the benchmark's DreaMail and the one a person uses
on the same Mac (docs/performance.md, "Other mail clients").

  isolate.py patch TREE       after `mailbox.py patch TREE`
  isolate.py check APP        refuses an app that still has one of them

What the bundle identifier `io.github.bateman.DreaMail.bench` (set by
mailbox.py) separates by itself: the sandbox container with the database, the
settings and the caches, and the Keychain services. What it does not, and is
cut here: the mailto: and dreamail: links, the update helper, the updates, the
question about notifications, and the local Ollama, one for every app.
"""
import plistlib
import re
import subprocess
import sys
from pathlib import Path

BUNDLE = "io.github.bateman.DreaMail.bench"


def replace_once(path, old, new):
    text = path.read_text()
    if text.count(old) != 1:
        sys.exit(f"{path}: expected one {old!r}, found {text.count(old)}: this version needs another look")
    path.write_text(text.replace(old, new))


def patch(tree):
    # No link scheme: macOS has no reason to hand it a mailto: or dreamail: link.
    info = tree / "Sources/DreaMail/Info.plist"
    values = plistlib.loads(info.read_bytes())
    if "CFBundleURLTypes" not in values:
        sys.exit("Info.plist: no CFBundleURLTypes, this version needs another look")
    del values["CFBundleURLTypes"]
    values["CFBundleDisplayName"] = "DreaMail Bench"
    info.write_bytes(plistlib.dumps(values))
    # No update helper inside: it is not sandboxed, has the released helper's
    # identifier, and looks for its orders in the released app's container.
    project = tree / "project.yml"
    text = project.read_text()
    text, count = re.subn(r"      # Embedded at Contents/Library/DreaMailRelauncher\.app[^\n]*\n      - target: DreaMailRelauncher\n(?:        [^\n]*\n)+", "", text)
    if count != 1:
        sys.exit(f"project.yml: the update helper found {count} times, expected 1")
    project.write_text(text)
    if (tree / "Config/Local.xcconfig").exists():
        sys.exit("Config/Local.xcconfig: a personal signing set-up must not be in this tree")
    # No question about notifications, which would stay in System Settings.
    replace_once(tree / "Sources/DreaMail/Support/Notifier.swift",
                 "        UNUserNotificationCenter.current().requestAuthorization(\n            options: [.alert, .badge, .sound]\n        ) { _, _ in resolved() }\n",
                 "        resolved()\n")
    # No Ollama: a port where nothing answers, as on a Mac without it.
    replace_once(tree / "Sources/DreaMail/Support/Ollama.swift", '"http://127.0.0.1:11434"', '"http://127.0.0.1:9"')


def check(app):
    info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
    problems = []
    if info.get("CFBundleIdentifier") != BUNDLE:
        problems.append(f"bundle identifier {info.get('CFBundleIdentifier')}")
    if info.get("CFBundleURLTypes"):
        problems.append("it still declares link schemes")
    if info.get("DreaMailUpdateChannel"):
        problems.append(f"update channel {info['DreaMailUpdateChannel']}")
    inside = [str(path.relative_to(app)) for path in app.rglob("*.app")]
    if inside:
        problems.append(f"apps inside: {inside}")
    rights = subprocess.run(["codesign", "-d", "--entitlements", "-", "--xml", str(app)], capture_output=True).stdout
    try:
        rights = plistlib.loads(rights)
    except Exception:
        rights = {}
    if rights.get("com.apple.security.app-sandbox") is not True:
        problems.append("no App Sandbox: its data would not be in a container of its own")
    if [key for key in rights if "keychain-access-groups" in key or "application-groups" in key]:
        problems.append("it shares a Keychain or app group")
    if problems:
        sys.exit("not separate from the real DreaMail: " + "; ".join(problems))
    print(f"separate: {BUNDLE}, no link schemes, no updates, no helper, sandboxed")


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in ("patch", "check"):
        sys.exit(__doc__)
    {"patch": patch, "check": check}[sys.argv[1]](Path(sys.argv[2]))
