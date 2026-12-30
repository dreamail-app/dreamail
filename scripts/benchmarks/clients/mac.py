#!/usr/bin/env python3
"""The mail client comparison on a Mac that somebody uses (docs/performance.md,
"Other mail clients"): DreaMail, Thunderbird and Betterbird.

  mac.py preflight WORK           looks, changes nothing
  mac.py prepare WORK             downloads and builds in WORK; the Mac stays usable
  mac.py measure WORK [APP...]    drives the desktop: leave the Mac alone until it ends
  mac.py clean WORK [--yes]       lists what is left of the runs; with --yes removes it

`make bench-mac-preflight` and so on call it. The rules it keeps:
- No sudo, no system setting, no certificate, no Keychain item, nothing in
  /Applications. Everything is in WORK, apart from what macOS itself keeps for
  an app that runs, which `clean` lists.
- It ends only processes that it started, by their number.
- It takes pictures of the measured app's windows only, and clicks only on
  them while that app is in front (BENCH_PID in ui.swift and screen.swift).
- A person who moves the mouse or presses a key ends the run; what is
  measured by then is kept.
- An app whose data is already on this Mac is left out, not shared.
"""
import ctypes
import hashlib
import json
import os
import platform
import plistlib
import re
import shutil
import signal
import socket
import subprocess
import sys
import time
from pathlib import Path

sys.dont_write_bytecode = True
HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import compare  # noqa: E402
import isolate  # noqa: E402

LIBRARY = Path.home() / "Library"
WINDOW = (40, 60, 1320, 800)
IMAP_PORT = 21143
RELEASE, COMMIT = "v0.14.6", "fd01fa80f0c66524d9bd63d44fd5a22200a8853b"
APPS = ("dreamail", "thunderbird", "betterbird")
MARK = ".dreamail-bench"
FILES = {
    "generate-benchmark-mailbox.py": (
        "https://raw.githubusercontent.com/flectar/mail/6830bd2c94409041706acbaeddb98de706c04a45/scripts/generate-benchmark-mailbox.py",
        "680bef6fc9c4f3e914617c6d095f23d5165c3861c3c2f3c5b13f25566e71ff41"),
    "greenmail.jar": (
        "https://repo1.maven.org/maven2/com/icegreen/greenmail-standalone/2.1.8/greenmail-standalone-2.1.8.jar",
        "332bfed79603101308927a951c4b56e89798edf614ed354a927ac9099e8ab4e4"),
    "jre.tar.gz": (
        "https://github.com/adoptium/temurin21-binaries/releases/download/jdk-21.0.13.1%2B2/OpenJDK21U-jre_aarch64_mac_hotspot_21.0.13.1_2.tar.gz",
        "848feb1906c7de79de4f8391636042193fbd46eff86e26299506c4656f62c260"),
}
LSREGISTER = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
# What the apps are told beyond the CI runs, and why.
QUIET_GECKO = {
    "ldap_2.servers.osx.dirType": -1,  # as if the macOS address book were removed: else it asks for the Contacts
    "mail.biff.show_alert": False, "mail.biff.play_sound": False, "mail.biff.show_badge": False,
    "datareporting.policy.dataSubmissionEnabled": False, "datareporting.healthreport.uploadEnabled": False,
}


def out(*command):
    try:
        return subprocess.run([str(part) for part in command], capture_output=True, text=True, timeout=60).stdout.strip()
    except (OSError, subprocess.TimeoutExpired):
        return ""


# ------------------------------------------------------------ what is there

def app_path(work, key):
    return work / "apps" / Path(compare.APPS[key]["app"]).name


def identifier(work, key):
    """The app's own identifier; before the download, the one it is known by."""
    try:
        return plistlib.loads((app_path(work, key) / "Contents/Info.plist").read_bytes())["CFBundleIdentifier"]
    except (OSError, KeyError, ValueError):
        return {"dreamail": isolate.BUNDLE, "thunderbird": "org.mozilla.thunderbird", "betterbird": "org.mozilla.betterbird"}[key]


def traces(work, key):
    """Everything macOS or the app may keep outside WORK for it, if there."""
    name = identifier(work, key)
    places = [LIBRARY / "Containers" / name, LIBRARY / "Application Scripts" / name, LIBRARY / "Preferences" / f"{name}.plist",
              LIBRARY / "Saved Application State" / f"{name}.savedState", LIBRARY / "Caches" / name, LIBRARY / "HTTPStorages" / name,
              LIBRARY / "HTTPStorages" / f"{name}.binarycookies", LIBRARY / "WebKit" / name,
              *(LIBRARY / "Preferences/ByHost").glob(f"{name}.*.plist")]
    if key != "dreamail":  # both keep their common data under this name
        # The update folder is named after where the app is: only ours has this path.
        places += [LIBRARY / "Thunderbird", LIBRARY / "Caches/Thunderbird",
                   LIBRARY / "Caches/Mozilla/updates" / str(app_path(work, key).with_suffix("")).lstrip("/")]
    return [place for place in places if place.exists() or place.is_symlink()]


def manifest(work):
    try:
        return json.loads((work / "manifest.json").read_text())
    except (OSError, ValueError):
        return None


def foreign(work, key):
    """Data of an app that is not the benchmark's: from before it, or of a
    Thunderbird that somebody has set up since (ours never uses these two)."""
    known = manifest(work)
    there = known["before"].get(key, []) if known else [str(place) for place in traces(work, key)]
    if key != "dreamail" and not there and any((LIBRARY / "Thunderbird" / name).exists() for name in ("profiles.ini", "Profiles")):
        there = [str(LIBRARY / "Thunderbird")]
    return there


# --------------------------------------------------------------- preflight

def display():
    class Rect(ctypes.Structure):
        _fields_ = [(side, ctypes.c_double) for side in ("x", "y", "width", "height")]
    graphics = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
    graphics.CGDisplayBounds.restype = Rect
    box = graphics.CGDisplayBounds(graphics.CGMainDisplayID())
    return box.width, box.height


def allowed():
    services = ctypes.CDLL("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")
    services.AXIsProcessTrusted.restype = services.CGPreflightScreenCaptureAccess.restype = ctypes.c_bool
    return services.AXIsProcessTrusted(), services.CGPreflightScreenCaptureAccess()


def is_dark():
    return out("defaults", "read", "-g", "AppleInterfaceStyle") == "Dark"


def preflight(work, measuring=False):
    """Prints one line for each thing; True if nothing stands in the way."""
    fine = True

    def say(level, text):
        nonlocal fine
        fine = fine and level != "STOP"
        print(f"{level:5} {text}")

    def need(ok, text, otherwise):
        say("ok" if ok else "STOP", text if ok else otherwise)

    version = platform.mac_ver()[0]
    need(version.split(".")[0].isdigit() and int(version.split(".")[0]) >= 27 and platform.machine() == "arm64",
         f"macOS {version} on {out('sysctl', '-n', 'machdep.cpu.brand_string')}", f"macOS {version} {platform.machine()}: needs macOS 27 on Apple silicon")
    need(sys.version_info >= (3, 9), f"Python {platform.python_version()}", "needs Python 3.9 or later")
    parent = next(folder for folder in (work, *work.parents) if folder.exists())
    free = shutil.disk_usage(parent).free / 1e9
    need(free > 12 or measuring, f"{free:.0f} GB free", f"{free:.0f} GB free, the build and the apps need about 12")
    if work.exists() and any(work.iterdir()) and not (work / MARK).exists():
        say("STOP", f"{work} holds other files: choose a new folder")
    if not measuring:
        for tool in ("git", "xcodebuild", "xcodegen", "swiftc", "codesign"):
            need(shutil.which(tool), f"{tool}: {shutil.which(tool)}", f"{tool} not found")

    power = out("pmset", "-g", "batt")
    say("ok" if "AC Power" in power else "WARN", "on mains power" if "AC Power" in power else "on battery: speeds may be lower, plug it in")
    if re.search(r"^\s*(lowpowermode|powermode)\s+1", out("pmset", "-g"), re.M):
        say("WARN", "Low Power Mode is on: speeds will be lower")
    locked = "CGSSessionScreenIsLocked\"=Yes" in out("ioreg", "-n", "Root", "-d1", "-w0").replace(" ", "")
    say("STOP" if locked and measuring else "WARN" if locked else "ok", "the screen is locked" if locked else "the screen is unlocked")
    clicks, pictures = allowed()
    asker = compare.LIBC.responsibility_get_pid_responsible_for_pid(os.getpid())
    asker = out("ps", "-o", "comm=", "-p", asker) or "the app that runs this"
    for ok, name in ((clicks, "Accessibility"), (pictures, "Screen Recording")):
        say("ok" if ok else "STOP" if measuring else "WARN", f"{name}: {'allowed' if ok else 'not allowed'} for {asker}"
            + ("" if ok else ". Only the owner can allow it, in System Settings › Privacy & Security"))
    width, height = display()
    need(width >= WINDOW[0] + WINDOW[2] and height >= WINDOW[1] + WINDOW[3], f"main display {width:.0f} x {height:.0f} points",
         f"main display {width:.0f} x {height:.0f} points: a 1320 x 800 window does not fit")
    if is_dark():
        say("note", "Dark Mode is on: the measured apps are told to be light, the setting stays")
    load, cores = os.getloadavg()[0], os.cpu_count()
    say("ok" if load < cores * 0.25 else "WARN", f"load average {load:.1f} on {cores} cores" + ("" if load < cores * 0.25 else ": something is working, wait for it"))
    running = sorted({match.group(1) for match in re.finditer(
        r"/(DreaMail[^/]*|Mail|Thunderbird|Betterbird|Microsoft Outlook|Mimestream|Spark[^/]*|Airmail[^/]*|Canary Mail|Mailspring)\.app/Contents/MacOS/",
        out("ps", "-axo", "comm="))})
    say("note", f"mail apps running now: {', '.join(running) or 'none'}. They are left alone; closing them gives steadier figures")
    with socket.socket() as probe:
        need(probe.connect_ex(("127.0.0.1", IMAP_PORT)) != 0, f"port {IMAP_PORT} is free", f"port {IMAP_PORT} is in use")
    for key in APPS:
        there = foreign(work, key)
        if there and key == "dreamail":
            say("STOP", f"data of an earlier benchmark build is here: {', '.join(there)}. Run clean, or look at it first")
        elif there:
            say("OUT", f"{compare.APPS[key]['name']} is left out: this Mac has its data already ({', '.join(there)})")
        else:
            say("ok", f"{compare.APPS[key]['name']}: nothing of it on this Mac yet, as {identifier(work, key)}")
    if (work / "bin/ui").exists():
        say("note", f"mailto: links open {out(work / 'bin/ui', 'handler')}")
    return fine


# ----------------------------------------------------------------- prepare

def fetch(work, name, url, digest):
    target = work / "downloads" / name
    if not target.exists() or hashlib.sha256(target.read_bytes()).hexdigest() != digest:
        print("  downloading", name, flush=True)
        compare.run("curl", "--fail", "--silent", "--show-error", "--location", "--retry", "3", "--max-time", "600", "--proto", "=https",
                    "--proto-redir", "=https", "-o", target, url, timeout=1900)
        found = hashlib.sha256(target.read_bytes()).hexdigest()
        if found != digest:
            target.unlink()
            sys.exit(f"{name} has SHA-256 {found}, expected {digest}")
    return target


def prepare(work):
    if not preflight(work):
        sys.exit("Not started: see STOP above.")
    for folder in ("bin", "apps", "downloads", "out", "profiles"):
        (work / folder).mkdir(parents=True, exist_ok=True)
    (work / MARK).write_text("Made by scripts/benchmarks/clients/mac.py. `make bench-mac-clean` removes it.\n")
    print("measuring tools", flush=True)
    for tool in ("ui", "screen"):
        compare.run("swiftc", "-O", "-D", "IN_USE", "-swift-version", "5", "-parse-as-library", "-suppress-warnings", "-module-cache-path", work / "module-cache",
                    "-o", work / "bin" / tool, HERE / f"{tool}.swift", timeout=600)
    print("mailbox and mail server", flush=True)
    files = {name: fetch(work, name, *source) for name, source in FILES.items()}
    if not (work / "mail.json").exists():
        shutil.rmtree(work / "Maildir", ignore_errors=True)
        compare.run(sys.executable, "-B", files["generate-benchmark-mailbox.py"], work / "Maildir", timeout=300)
        (work / "mail.json").write_text(json.dumps(compare.mailbox.rows(work / "Maildir")))
    if not (work / "jre").exists():
        (work / "jre").mkdir()
        compare.run("tar", "xzf", files["jre.tar.gz"], "-C", work / "jre", "--strip-components", "1")

    for key in ("thunderbird", "betterbird"):
        if foreign(work, key):
            print(f"  {key} left out: its data is on this Mac already")
        elif not app_path(work, key).exists():
            spec = compare.APPS[key]
            package = fetch(work, f"{key}.dmg", spec["url"], spec["sha256"])
            mount = work / f"mount-{key}"
            compare.run("hdiutil", "attach", "-nobrowse", "-readonly", "-mountpoint", mount, package, stdin=subprocess.DEVNULL)
            try:
                compare.run("ditto", next(mount.glob("*.app")), app_path(work, key), timeout=600)
            finally:
                compare.run("hdiutil", "detach", mount, check=False)
    build(work)
    if not manifest(work):
        # Before any of them runs: what is here now is not ours to remove.
        before = {key: [str(place) for place in traces(work, key)] for key in APPS}
        handler = out(work / "bin/ui", "handler")
        (work / "manifest.json").write_text(json.dumps({"before": before, "mailto": handler, "made": time.strftime("%F %T")}, indent=1))
    left = [key for key in APPS if not foreign(work, key)]
    print(f"\nReady: {', '.join(left)}. Next: measure, with nobody at the Mac.")


def build(work):
    app = app_path(work, "dreamail")
    if app.exists():
        isolate.check(app)
        return
    print("building DreaMail, at low priority", flush=True)
    tree, products = work / "tree", work / "dd"
    shutil.rmtree(tree, ignore_errors=True)
    # A clone of its own: the checkout this runs from is not touched.
    compare.run("git", "clone", "--quiet", "--depth", "1", "--branch", RELEASE, "https://github.com/dreamail-app/dreamail.git", tree, timeout=900,
                env={**os.environ, "GIT_TERMINAL_PROMPT": "0"})
    if compare.run("git", "-C", tree, "rev-parse", "HEAD") != COMMIT:
        sys.exit(f"{RELEASE} is not {COMMIT} any more")
    compare.mailbox.patch(tree, work / "mail.json")
    isolate.patch(tree)
    compare.run("xcodegen", "generate", cwd=tree)
    log = work / "out/build.log"
    with log.open("w") as sink:
        done = subprocess.run(
            ["nice", "-n", "15", "xcodebuild", "build", "-project", "DreaMail.xcodeproj", "-scheme", "DreaMail", "-configuration", "Release",
             "-destination", "platform=macOS,arch=arm64", "-derivedDataPath", str(products), "-clonedSourcePackagesDirPath", str(work / "packages"),
             "-packageCachePath", str(work / "package-cache"), "-quiet", "CODE_SIGN_STYLE=Manual", "CODE_SIGN_IDENTITY=-", "DEVELOPMENT_TEAM=",
             "DREAMAIL_APP_ENTITLEMENTS=Sources/DreaMail/DreaMail.entitlements", "DREAMAIL_UPDATE_CHANNEL=",
             "DREAMAIL_AI_FEATURES=YES", "DREAMAIL_PGP=YES", "DREAMAIL_CALENDAR=YES", "DREAMAIL_CHAT=YES"],
            cwd=tree, stdout=sink, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
    product = products / "Build/Products/Release/DreaMail.app"
    if done.returncode or not product.exists():
        sys.exit(f"the build failed, see {log}:\n" + "\n".join(log.read_text().splitlines()[-25:]))
    isolate.check(product)
    compare.run("ditto", product, app, timeout=300)
    # Xcode tells macOS about what it builds; this copy is about to go.
    compare.run(LSREGISTER, "-u", product, check=False)
    for folder in (tree, products, work / "packages", work / "package-cache"):
        shutil.rmtree(folder, ignore_errors=True)


# ----------------------------------------------------------------- measure

class MacApp(compare.App):
    """An app in WORK. Its tools know which process they may touch."""

    def __init__(self, work, key):
        super().__init__(work, key)
        self.path = str(app_path(work, key))
        if self.spec.get("gecko"):
            self.arguments = ["MOZ_CRASHREPORTER_DISABLE=1", "MOZ_DISABLE_UPDATE_PROCESSING=1", "--", "-no-remote", "-profile", str(work / "profiles" / key)]
        elif is_dark():
            self.arguments += ["--", "-NSRequiresAquaSystemAppearance", "YES"]

    def guarded(self):
        return {**os.environ, "BENCH_ONLY": "1", "BENCH_PID": str(self.pid or "")}

    def ui(self, *args, **options):
        # No question of macOS is answered here, and no key is let go of that this did not press.
        return "" if args[0] in ("decline", "release") else super().ui(*args, env=self.guarded(), **options)

    def screen(self, *args, **options):
        return super().screen(*args, env=self.guarded(), **options)

    def ensure_place(self):
        self.ui("raise", self.pid)  # its own window only; for every app alike
        super().ensure_place()

    def place(self):
        frame = super().place()
        self.ui("raise", self.pid)
        return frame

    def install(self):
        if self.key == "dreamail":
            isolate.check(Path(self.path))
        info = plistlib.loads((Path(self.path) / "Contents/Info.plist").read_bytes())
        self.version = info["CFBundleShortVersionString"]
        print(f"  {self.name}: version {self.version}")
        if self.spec.get("gecko"):
            prefs = {**QUIET_GECKO, "app.update.lastUpdateTime.background-update-timer": int(time.time())}
            if is_dark():
                prefs["ui.systemUsesDarkTheme"] = 0
            compare.run(sys.executable, "-B", HERE / "gecko.py", self.work / "profiles" / self.key, IMAP_PORT, compare.USER,
                        *(f"{name}={json.dumps(value)}" for name, value in prefs.items()))


def serve(work, helpers):
    """The local mail server: ours, on 127.0.0.1 only."""
    log = (work / "out/greenmail.log").open("w")
    java = next((work / "jre").glob("**/bin/java"))
    server = subprocess.Popen([str(java), "-Xmx512m", "-Dgreenmail.imap.hostname=127.0.0.1", f"-Dgreenmail.imap.port={IMAP_PORT}",
                               "-Dgreenmail.users=testuser:bench@bench.test", "-Dgreenmail.users.login=email", "-jar", str(work / "downloads/greenmail.jar")],
                              stdout=log, stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL)
    helpers.append(server)
    for _ in range(60):
        with socket.socket() as probe:
            if probe.connect_ex(("127.0.0.1", IMAP_PORT)) == 0:
                break
        time.sleep(0.5)
    else:
        raise RuntimeError("the mail server did not start, see out/greenmail.log")
    compare.run(sys.executable, "-B", HERE / "fill_imap.py", work / "Maildir", IMAP_PORT, timeout=300)


def conditions():
    width, height = display()
    return "\n".join([
        f"- {out('sysctl', '-n', 'hw.model')}, {out('sysctl', '-n', 'machdep.cpu.brand_string')}, {int(out('sysctl', '-n', 'hw.memsize') or 0) / 2**30:.0f} GB, "
        f"macOS {platform.mac_ver()[0]}, main display {width:.0f} x {height:.0f} points, {time.strftime('%F %H:%M')}",
        "- A Mac in daily use, with its other apps left as they were. A window of 1320 x 800 points.",
        "- Memory is phys_footprint from `proc_pid_rusage`. CI run 52531291234 used the `footprint` tool on a virtual Mac: "
        "**do not put the two in one table.**",
        "- DreaMail reads its mail from a database filled before and does not sync; the others stay connected to a mail server on this Mac, without TLS.",
        "- DreaMail is the v0.14.6 source with the release's switches, an ad-hoc signature, and without notifications and Ollama.",
        *(["- The Mac is in Dark Mode; the three apps were told to be light, by a start argument or a profile setting."] if is_dark() else []),
        "- A message counts only when its text is on the screen."])


def measure(work, keys):
    if not (work / MARK).exists() or not manifest(work):
        sys.exit("Run prepare first.")
    if not preflight(work, measuring=True):
        sys.exit("Not started: see STOP above.")
    keys = [key for key in (keys or APPS) if not foreign(work, key)]
    compare.USE_FOOTPRINT_TOOL = False
    compare.WINDOW, compare.IMAP = WINDOW, IMAP_PORT
    # A run of its own: nothing of an earlier one is taken for its result.
    for key in keys:
        shutil.rmtree(work / "out" / key, ignore_errors=True)
        shutil.rmtree(work / "profiles" / key, ignore_errors=True)
    results, failed, ended = [], {}, "stopped by an error"
    folder = work / "results" / time.strftime("%Y%m%d-%H%M%S")
    folder.mkdir(parents=True)

    def owner_is_back(*_):
        raise compare.OwnerIsBack("the mouse or a key was used")

    signal.signal(signal.SIGUSR1, owner_is_back)
    signal.signal(signal.SIGTERM, owner_is_back)
    helpers, app = [], None
    try:
        serve(work, helpers)
        # Keeps the display on while this runs; no setting changes.
        helpers.append(subprocess.Popen(["caffeinate", "-di", "-w", str(os.getpid())]))
        print("\nHands off the mouse and the keyboard: it starts in 10 seconds. Using either ends the run.", flush=True)
        time.sleep(10)
        watcher = subprocess.Popen([str(work / "bin/ui"), "watch", str(os.getpid())], stdout=subprocess.PIPE, text=True)
        helpers.append(watcher)
        if watcher.stdout.readline().strip() != "watching":
            raise RuntimeError("it could not notice you coming back")
        # First every app's set-up and one try, then the figures.
        for step in ("setup", "measure"):
            for key in keys:
                if key in failed:
                    continue
                print(f"\n== {step} {key}, load {os.getloadavg()[0]:.1f}", flush=True)
                app = MacApp(work, key)
                try:
                    if step == "setup":
                        app.setup()
                    else:
                        app.load()
                        result = {}
                        try:
                            app.measure(result)
                        finally:
                            results.append(result)
                        if app.spec.get("signposts"):
                            app.signposts()
                except Exception as error:  # one app that fails must not stop the others
                    failed[key] = f"{step}: {error}"
                    print("FAILED:", error)
                    try:
                        app.shot(f"failed-{step}")
                        (app.out / f"failed-{step}.txt").write_text(app.ui("tree", app.pid, check=False))
                    except Exception as again:
                        print("no picture of it:", again)
                finally:
                    signal.signal(signal.SIGUSR1, signal.SIG_IGN)  # let it tidy up
                    app.clean_up()
                    signal.signal(signal.SIGUSR1, owner_is_back)
                    if watcher.poll() is not None:
                        owner_is_back()
        ended = "complete"
    except (compare.OwnerIsBack, KeyboardInterrupt) as reason:
        ended = f"stopped early: {reason or 'Ctrl-C'}"
    finally:
        signal.signal(signal.SIGUSR1, signal.SIG_IGN)
        for helper in helpers:
            helper.terminate()
            try:
                helper.wait(10)
            except subprocess.TimeoutExpired:
                helper.kill()
        if app:
            app.clean_up()
        done = [result for result in results if len(result.get("rest", [])) == compare.MEMORY_RUNS]
        (folder / "results.json").write_text(json.dumps(results, indent=1))
        text = "\n".join([f"Run {ended}.", "", conditions(), "", compare.report(done) if done else "No app was measured completely.", "",
                          *(f"- {key} not measured, {why}" for key, why in failed.items())])
        (folder / "report.md").write_text(text + "\n")
        print("\n" + text + f"\n\nIn {folder}")
        handler = out(work / "bin/ui", "handler")
        if handler != manifest(work)["mailto"]:
            print(f"WARNING: mailto: links opened {manifest(work)['mailto']} before, now {handler}")
    if ended != "complete" or not done:
        sys.exit(1)


# ------------------------------------------------------------------- clean

def clean(work, sure):
    if not (work / MARK).exists():
        sys.exit(f"{work} was not made by this tool: nothing removed.")
    known = manifest(work)
    if known is None and any(app_path(work, key).exists() for key in APPS):
        print("No manifest: prepare did not finish, so no app has run and only the work folder is listed.")
    ours = out("pgrep", "-f", f"^{re.escape(str(work))}/")
    if ours:
        sys.exit(f"still running from {work}: process {', '.join(ours.split())}. Nothing removed.")
    places = [work]
    if known:
        for key in APPS:
            places += [place for place in traces(work, key)
                       if str(place) not in foreign(work, key) and place not in places]
    print("Removes:" if sure else "Would remove (nothing is removed without --yes, or YES=1 with make):")
    for place in places:
        # Looking into a container would make macOS ask about it.
        print(f"  {place}  {'' if 'Containers' in place.parts else out('du', '-sh', place).split(chr(9))[0]}")
    if any("Containers" in place.parts for place in places):
        print("macOS may ask whether this may touch data of another app: that is the DreaMail Bench container above.")
    if not sure:
        return
    for key in APPS:
        if app_path(work, key).exists():
            out(LSREGISTER, "-u", app_path(work, key))
    for place in reversed(places):  # the work folder, with the list, last
        try:
            shutil.rmtree(place) if place.is_dir() and not place.is_symlink() else place.unlink()
            for above in place.parents if "updates" in place.parts else []:
                if above.name == "updates" or any(above.iterdir()):
                    break
                above.rmdir()  # the empty folders of that long path
        except OSError as error:
            print(f"  NOT removed: {place}: {error}. macOS protects it: move it to the Bin in the Finder")


if __name__ == "__main__":
    if len(sys.argv) < 3 or sys.argv[1] not in ("preflight", "prepare", "measure", "clean"):
        sys.exit(__doc__)
    if platform.system() != "Darwin" or os.geteuid() == 0:
        sys.exit("For a Mac, and never as root.")
    folder = Path(sys.argv[2]).expanduser().resolve()
    if folder in (Path.home(), Path("/")) or folder in Path.home().parents:
        sys.exit("WORK must be a new folder.")
    if sys.argv[1] == "preflight":
        sys.exit(0 if preflight(folder) else 1)
    elif sys.argv[1] == "prepare":
        prepare(folder)
    elif sys.argv[1] == "measure":
        unknown = set(sys.argv[3:]) - set(APPS)
        if unknown:
            sys.exit(f"not measured here: {', '.join(sorted(unknown))}")
        measure(folder, sys.argv[3:])
    else:
        clean(folder, "--yes" in sys.argv[3:])
