#!/usr/bin/env python3
"""Memory, speed and use at rest of DreaMail and other mail clients on one
macOS machine (docs/performance.md, "Other mail clients").

  compare.py WORK probe APP...     sets each app up, takes pictures, measures nothing
  compare.py WORK measure APP...   sets up and measures each app, one after the other
  compare.py WORK report           the tables of WORK/results.json

WORK holds the tools and inputs that .github/workflows/inbox-latency.yml
prepares: bin/ui, bin/screen, Maildir, nothing else. Throwaway CI runners
only: it installs apps, trusts a certificate and drives the desktop.
"""
import ctypes
import difflib
import hashlib
import json
import os
import re
import signal
import statistics
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import mailbox  # noqa: E402  (scripts/benchmarks/clients/mailbox.py)

USER, PASSWORD = "testuser@bench.test", "bench"
IMAP, IMAPS, SMTP, SMTPS = 143, 993, 587, 465
WINDOW = (0, 40, 1320, 800)
LAUNCHES, MEMORY_RUNS = 5, 2
# Seven messages, one after the other and jumping around; each was opened before.
CLICKS = [1, 2, 3, 4, 5, 6, 0, 3, 1, 5, 2, 4]
GITHUB = "https://github.com"

APPS = {
    "dreamail": {"name": "DreaMail (this commit)", "app": "/Applications/DreaMailBench.app", "signposts": True, "env": ["DREAMAIL_DEMO=1"]},
    "dreamail-release": {
        "name": "DreaMail 0.14.5 (released, demo mailbox)", "app": "/Applications/DreaMail.app", "env": ["DREAMAIL_DEMO=1"],
        # Its own demo mail: the released app cannot open the benchmark's.
        "subjects": ["Re: Design review Monday", "Draft ready for your review", "[dreamail] CI passed on main", "Your receipt from Anthropic",
                     "The State of Local AI", "Reminder: Board sync at 2pm", "Hacker Newsletter #742", "Your invoice from the App Store",
                     "Dinner Saturday?", "Garden plot rota", "Documents for the quarterly review"],
        "html": "[dreamail] CI passed on main",
        "url": f"{GITHUB}/dreamail-app/dreamail/releases/download/v0.14.5/DreaMail-0.14.5.dmg", "sha256": "7d9cb9327883264cdb6ff936b4c2de42a45fe17458c60b8cb228705a2205324a"},
    "thunderbird": {
        "name": "Thunderbird", "app": "/Applications/Thunderbird.app", "gecko": True,
        "url": "https://download-installer.cdn.mozilla.net/pub/thunderbird/releases/162.0/mac/en-US/Thunderbird%20162.0.dmg",
        "sha256": "99a10e67ac44332e05f3a199965e1fc05e07b9584a251bc75b55b1c2b2a38832"},
    "betterbird": {
        "name": "Betterbird", "app": "/Applications/Betterbird.app", "gecko": True,
        "url": "https://www.betterbird.eu/downloads/MacDiskImage/betterbird-153.9.0esr-bb15.en-US.mac-arm64.dmg",
        "sha256": "9b6302babbdd0988145fa3e9d099d1149aab7e9e12ad57ebcd725ca4c9ad5a0f"},
    "flectar": {
        "name": "Flectar Mail", "app": "/Applications/Flectar Mail.app", "wizard": True,
        "url": f"{GITHUB}/flectar/mail/releases/download/v0.1.0-beta.2/flectar-mail-0.1.0-beta.2-macos-arm64.dmg",
        "sha256": "ca80791a798d38ac5fdbd873afa88eb45fb40ba91da8f4c6416cbdf583d4d110"},
    "nimbra": {
        "name": "Nimbra", "app": "/Applications/Nimbra.app", "wizard": True,
        "url": f"{GITHUB}/nimbra-mail/desktop/releases/download/v0.1.89/Nimbra-0.1.89.dmg",
        "sha256": "4b1981f173eab89abb0b5ebd13718dc5ffbf1b775cdde68b1d76b357e21f7d33"},
    "hyperbox": {
        "name": "Hyperbox", "app": "/Applications/Hyperbox.app", "wizard": True,
        "url": f"{GITHUB}/daedlock/hyperbox/releases/download/v0.1.85/Hyperbox-0.1.85-macos-arm64.dmg",
        "sha256": "c3400cdbb5fe53b2b22b2f6c3d14df30ab5b69bc079c8657fb265819e2214956"},
    "mailspring": {
        "name": "Mailspring", "app": "/Applications/Mailspring.app", "wizard": True,
        "url": f"{GITHUB}/Foundry376/Mailspring/releases/download/2.0.3/Mailspring-AppleSilicon.zip",
        "sha256": "faf15dbab115a46316cb989c40fc6812dfda5718db2518b8513bda043ebead22"},
}


def run(*command, check=True, timeout=180, **options):
    result = subprocess.run([str(part) for part in command], capture_output=True, text=True, timeout=timeout, **options)
    if check and result.returncode:
        raise RuntimeError(f"{' '.join(map(str, command))[:300]}: {result.stderr.strip()[-600:] or result.stdout.strip()[-600:]}")
    return result.stdout.strip()


# ------------------------------------------------------------- processes

class Usage(ctypes.Structure):
    """rusage_info_v4 of <sys/resource.h>."""
    _fields_ = [("uuid", ctypes.c_uint8 * 16)] + [(name, ctypes.c_uint64) for name in (
        "user_time system_time pkg_idle_wkups interrupt_wkups pageins wired_size resident_size phys_footprint start exit "
        "child_user child_system child_idle child_interrupt child_pageins child_elapsed disk_read disk_written "
        "qos_default qos_maintenance qos_background qos_utility qos_legacy qos_initiated qos_interactive billed serviced "
        "logical_writes max_footprint instructions cycles billed_energy serviced_energy interval_max_footprint runnable").split()]


LIBC = ctypes.CDLL(None)


def usage(pid):
    info = Usage()
    return info if LIBC.proc_pid_rusage(int(pid), 4, ctypes.byref(info)) == 0 else None


def tick_seconds():
    """rusage counts CPU time in Mach ticks on Apple silicon."""
    base = (ctypes.c_uint32 * 2)()
    LIBC.mach_timebase_info(base)
    return base[0] / base[1] / 1e9


def family(main):
    """{pid: name} of every process of an app: itself, its descendants, and
    the processes the system holds it responsible for (`com.apple.WebKit.*`
    and other XPC services, which launchd starts), with their descendants."""
    table = {}
    for line in run("ps", "-axo", "pid=,ppid=,comm=").splitlines():
        pid, parent, name = line.split(None, 2)
        table[int(pid)] = (int(parent), name)
    responsible = LIBC.responsibility_get_pid_responsible_for_pid
    mine = {pid for pid in table if pid == main or responsible(pid) == main}
    grown = True
    while grown:
        more = {pid for pid, (parent, _) in table.items() if parent in mine} - mine
        mine |= more
        grown = bool(more)
    return {pid: Path(table[pid][1]).name for pid in mine if pid in table}


def totals(main):
    found = {pid: (name, usage(pid)) for pid, name in family(main).items()}
    return {pid: pair for pid, pair in found.items() if pair[1]}


def memory(main, raw):
    """MB (a million bytes, as Flectar counts them) over every process."""
    found = totals(main)
    out = raw.with_suffix(".json")
    run("sudo", "footprint", "-j", out, *found, check=False)
    tool = {}
    try:
        tool = {p["pid"]: p["footprint"] / 1e6 for p in json.loads(out.read_text())["processes"]}
    except (OSError, ValueError, KeyError) as error:
        print("footprint gave no JSON:", error)
    raw.with_suffix(".txt").write_text(run("sudo", "footprint", *found, check=False))
    parts = [{"pid": pid, "name": name, "footprint": tool.get(pid), "rusage_footprint": u.phys_footprint / 1e6, "rss": u.resident_size / 1e6}
             for pid, (name, u) in found.items()]
    return {"footprint": sum(p["footprint"] or 0 for p in parts) if len(tool) == len(parts) else None,
            "rusage_footprint": sum(p["rusage_footprint"] for p in parts), "rss": sum(p["rss"] for p in parts),
            "processes": len(parts), "parts": parts}


def at_rest(main, seconds=60):
    before, began = totals(main), time.monotonic()
    time.sleep(seconds)
    after, passed = totals(main), time.monotonic() - began
    kept = before.keys() & after.keys()
    difference = lambda field: sum(getattr(after[pid][1], field) - getattr(before[pid][1], field) for pid in kept)
    return {"cpu_ms_per_s": (difference("user_time") + difference("system_time")) * tick_seconds() * 1000 / passed,
            "wakeups_per_s": difference("interrupt_wkups") / passed, "idle_wakeups_per_s": difference("pkg_idle_wkups") / passed,
            "seconds": passed, "processes_changed": len(before.keys() ^ after.keys())}


def wait_quiet(main, limit=150, below=0.03, need=8):
    """Until the app uses less than `below` of a core for `need` seconds."""
    began, calm = time.monotonic(), 0
    while time.monotonic() - began < limit:
        rest = at_rest(main, 2)
        calm = calm + 2 if rest["cpu_ms_per_s"] < below * 1000 else 0
        if calm >= need:
            break
    waited = time.monotonic() - began
    print(f"  quiet after {waited:.0f} s" if calm >= need else f"  still busy after {waited:.0f} s")
    return calm >= need


# ------------------------------------------------------------------- app

class App:
    def __init__(self, work, key):
        self.work, self.key, self.spec = Path(work), key, APPS[key]
        self.path, self.name = self.spec["app"], self.spec["name"]
        self.out = self.work / "out" / key
        self.out.mkdir(parents=True, exist_ok=True)
        self.pid = None
        self.arguments = list(self.spec.get("env", []))
        if self.spec.get("gecko"):
            self.arguments += ["--", "-profile", str(self.work / "profiles" / key)]

    def ui(self, *args, **options):
        return run(self.work / "bin/ui", *args, **options)

    def screen(self, *args, **options):
        return run(self.work / "bin/screen", *args, **options)

    def shot(self, name):
        path = self.out / f"{name}.png"
        self.screen("shot", path)
        return path

    def install(self):
        if "url" in self.spec:
            package = self.work / Path(self.spec["url"].replace("%20", "-")).name
            run("curl", "--fail", "--silent", "--show-error", "--location", "--retry", "5", "--retry-all-errors", "--max-time", "300",
                "--proto", "=https", "--proto-redir", "=https", "-o", package, self.spec["url"], timeout=900)
            digest = hashlib.sha256(package.read_bytes()).hexdigest()
            if digest != self.spec["sha256"]:
                raise RuntimeError(f"{package.name} has SHA-256 {digest}, expected {self.spec['sha256']}")
            if package.suffix == ".zip":
                run("ditto", "-x", "-k", package, "/Applications")
            else:
                mount = self.work / f"mount-{self.key}"
                run("hdiutil", "attach", "-nobrowse", "-readonly", "-mountpoint", mount, package, input="Y\n")
                try:
                    run("ditto", next(mount.glob("*.app")), self.path)
                finally:
                    run("hdiutil", "detach", "-force", mount, check=False)
        info = f"{self.path}/Contents/Info.plist"
        self.version = run("plutil", "-extract", "CFBundleShortVersionString", "raw", info)
        print(f"  {self.name}: version {self.version}, build {run('plutil', '-extract', 'CFBundleVersion', 'raw', info, check=False)}")
        if self.spec.get("gecko"):
            libraries = f"{self.path}/Contents/MacOS"
            try:
                run(sys.executable, HERE / "gecko.py", self.work / "profiles" / self.key, f"{libraries}/libnss3.dylib", IMAP, USER, PASSWORD,
                    env={**os.environ, "DYLD_LIBRARY_PATH": libraries})
            except RuntimeError as error:
                print("  the password is not in the profile, the app will ask for it:", error)

    def launch(self):
        self.pid = int(self.ui("launch", self.path, *self.arguments))
        return self.pid

    def quit(self):
        if not self.pid:
            return
        mine = family(self.pid)
        self.ui("quit", self.pid, check=False)
        for _ in range(60):
            if self.pid not in family(self.pid):
                break
            time.sleep(0.25)
        else:
            print("  did not quit when asked, killed")
        for pid in mine:
            try:
                if pid != self.pid or usage(pid):
                    os.kill(pid, signal.SIGKILL)
            except (ProcessLookupError, PermissionError):
                pass
        self.pid = None
        time.sleep(2)

    def place(self):
        for _ in range(40):
            try:
                frame = self.ui("frame", self.pid, *WINDOW)
                print("  window:", frame)
                return tuple(map(int, frame.split()))
            except RuntimeError as error:
                last = error
                time.sleep(0.5)
        raise RuntimeError(f"no window to place: {last}")

    def read(self, name):
        return json.loads(self.screen("text", self.shot(name)))

    # -------------------------------------------------------- the account

    def wizard(self):
        """Adds the IMAP account through the app's own set-up pages, found by
        their accessibility labels. It never accepts terms or licences and
        never signs up for anything: those pages stop it."""
        values = [(r"smtp.*port|outgoing.*port", str(SMTPS)), (r"imap.*port|incoming.*port", str(IMAPS)),
                  (r"smtp|outgoing", "localhost"), (r"imap|incoming", "localhost"),
                  (r"password", PASSWORD), (r"user", USER), (r"mail|address", USER), (r"name", "Test User")]
        ports = [str(IMAPS), str(SMTPS)]
        for step in range(9):
            time.sleep(3)
            self.shot(f"setup-{step}")
            tree = self.ui("tree", self.pid, check=False)
            (self.out / f"setup-{step}.txt").write_text(tree)
            if self.find_rows(f"setup-{step}-rows", quiet=True):
                print(f"  the mail list shows after {step} set-up steps")
                return
            fields, port = json.loads(self.ui("fields", self.pid) or "[]"), 0
            for field in fields:
                name, value = field["label"].lower(), None
                if name.strip(" *:") == "port":
                    value, port = ports[min(port, 1)], port + 1
                else:
                    value = next((v for pattern, v in values if re.search(pattern, name)), None)
                    if field["secure"]:
                        value = PASSWORD
                if value is not None and field["value"] != value:
                    print(f"  field {field['index']} [{field['label']}] = {value}:", self.ui("fill", self.pid, field["index"], value, check=False)[-60:])
            order = ([] if fields else [r"another provider|other provider|^other|imap|manual"]) + [
                r"^(connect account|connect|continue|next|add account|sign in|log in|check|save|finish|done|start)\b",
                r"manual|set up yourself|enter .*server|imap", r"get started|add .*account|skip|not now|later"]
            for pattern in order:
                pressed = self.ui("press", self.pid, pattern, check=False)
                if pressed:
                    print(f"  step {step}: {pressed}")
                    break
            else:
                print(f"  step {step}: nothing to press")
        raise RuntimeError("the set-up pages did not lead to the mail list")

    def answer_password(self):
        secure = [field for field in json.loads(self.ui("fields", self.pid, check=False) or "[]") if field["secure"]]
        if secure:
            self.shot("password")
            self.ui("fill", self.pid, secure[0]["index"], PASSWORD, check=False)
            print("  password asked:", self.ui("press", self.pid, "password manager", check=False), self.ui("press", self.pid, "^(ok|sign in)$", check=False))
            time.sleep(5)

    # ---------------------------------------------------------- the rows

    def targets(self):
        """[(subject, is it an HTML newsletter)], newest first."""
        if "subjects" in self.spec:
            return [(subject, subject == self.spec["html"]) for subject in self.spec["subjects"]]
        inbox = [message for _, message, labels in mailbox.read_maildir(self.work / "Maildir") if "INBOX" in labels][:16]
        pages = [message.get_body(("html",)) for message in inbox]
        return [(message["Subject"], bool(page and 'class="wrap"' in page.get_content())) for message, page in zip(inbox, pages)]

    def find_rows(self, name, quiet=False):
        """The rows of the newest messages: [{subject, html, x, y}, ...]."""
        lines = self.read(name)
        rows = []
        for subject, newsletter in self.targets():
            best = None
            forms = [subject, subject.split(": ", 1)[-1]]
            for line in lines:
                seen = line["text"].strip()
                if len(seen) < 10 or line["y"] < WINDOW[1] + 40:
                    continue
                for form in forms:
                    size = min(len(seen), len(form))
                    score = difflib.SequenceMatcher(None, seen[:size].lower(), form[:size].lower()).ratio()
                    # The list is left of the reading pane, which may show the same subject.
                    if size >= 10 and score > 0.86 and (best is None or line["x"] < best["x"] - 20):
                        best = line
            if best:
                rows.append({"subject": subject, "newsletter": newsletter,
                             "x": best["x"], "y": best["y"], "width": best["width"], "height": best["height"]})
        if not quiet:
            for row in rows:
                print(f"  row at {row['x']:.0f},{row['y']:.0f}: {row['subject']}")
        return sorted(rows, key=lambda row: row["y"]) if len(rows) >= 3 else []

    def setup(self):
        self.install()
        self.launch()
        self.place()
        if self.spec.get("wizard"):
            self.wizard()
        time.sleep(5)
        if self.spec.get("gecko"):
            self.answer_password()
        wait_quiet(self.pid)
        if self.spec.get("gecko"):
            inbox = next((line for line in self.read("folders") if line["text"].strip().lower().startswith("inbox") and line["x"] < 400), None)
            if inbox:
                self.ui("click", int(inbox["x"] + 20), int(inbox["y"] + inbox["height"] / 2))
            time.sleep(5)
            wait_quiet(self.pid)
        self.frame = self.place()
        self.rows = self.find_rows("inbox")
        if len(self.rows) < 7:
            raise RuntimeError(f"only {len(self.rows)} of the seven messages found in the list")


    # ------------------------------------------------------ measurements

    def center(self, index):
        row = self.rows[index]
        return int(row["x"] + min(row["width"], 80) / 2), int(row["y"] + row["height"] / 2)

    def find_pane(self):
        """Where the message shows: what differs between two messages below
        the seven rows, where the list stays as it is. The last 20 points are
        left out: scroll bars live there."""
        newsletter = next((i for i in range(7) if self.rows[i]["newsletter"]), 0)
        other = next((i for i in range(7) if not self.rows[i]["newsletter"]), 1)
        self.newsletter = newsletter
        shots = []
        for index in (other, newsletter):
            self.ui("click", *self.center(index))
            time.sleep(4)
            shots.append(self.shot(f"message-{index}"))
        left, top, width, height = self.frame
        below = int(self.rows[6]["y"] + self.rows[6]["height"] + 30)
        box = self.screen("diff", *shots, f"{left},{below},{width},{top + height - 10 - below}").split()
        x, wide = int(box[0]), int(box[2])
        self.pane = (x, top + 90, wide - 20, height - 100)
        print("  reading pane:", self.pane)

    def area(self, box):
        return ",".join(str(int(part)) for part in box)

    def measure(self, result):
        result.update(app=self.name, version=self.version, window=self.frame, pane=self.pane, rows=self.rows)
        self.quit()
        # Where the window and its list come back after a quit; not timed.
        self.launch()
        time.sleep(self.spec.get("seconds", 10))
        opened = tuple(map(int, self.ui("frame", self.pid).split()))
        rows = self.find_rows("reopened", quiet=True)
        if opened != self.frame:
            print(f"  the window comes back at {opened}, not {self.frame}")
        if len(rows) < 3:
            raise RuntimeError("the app does not open with the mail list")
        self.quit()
        first = rows[:3]
        x, y = min(row["x"] for row in first) - 10, first[0]["y"] - 24
        rows_area = (x, y, max(row["x"] + row["width"] for row in first) + 10 - x, first[2]["y"] + first[2]["height"] + 24 - y)
        words = {word for row in first for word in re.findall(r"[a-z]+", row["subject"].lower()) if len(word) > 3}
        result["launches"] = []
        for number in range(LAUNCHES):
            saved = ["--save", self.out] if number == 0 else []
            launch = json.loads(self.screen("start", self.area(opened), "--list", self.area(rows_area), "--words", ",".join(sorted(words)),
                                            "--seconds", self.spec.get("seconds", 10), *saved, "--", self.path, *self.arguments))
            self.pid = launch["pid"]
            launch["frame"] = self.ui("frame", self.pid, check=False)
            print("  launch:", json.dumps(launch))
            result["launches"].append(launch)
            if number < LAUNCHES - 1:
                self.quit()
        self.place()
        wait_quiet(self.pid, limit=60)
        points = [self.center(i) for i in [0, *range(7), *CLICKS]]
        clicks = json.loads(self.screen("clicks", self.area(self.pane), "--save", self.out, "--points", ";".join(f"{x},{y}" for x, y in points)))
        for index, click in zip([0, *range(7), *CLICKS], clicks):
            click["row"] = index
            print(f"  click on row {index}: {click['first_ms']} / {click['complete_ms']} ms, {click['pictures']} pictures: {click['text'][:110]}")
        result["clicks"] = clicks[-len(CLICKS):]
        self.quit()
        result["memory"], result["rest"] = [], []
        for number in range(MEMORY_RUNS):
            began = time.monotonic()
            self.launch()
            time.sleep(8)
            self.place()
            time.sleep(3)
            self.ui("click", *self.center(self.newsletter))
            time.sleep(max(0, 60 - (time.monotonic() - began)))
            sample = memory(self.pid, self.out / f"memory-{number}")
            print("  memory:", json.dumps(sample))
            result["memory"].append(sample)
            rest = at_rest(self.pid)
            print("  at rest:", json.dumps(rest))
            result["rest"].append(rest)
            self.shot(f"memory-{number}")
            self.quit()

    def signposts(self):
        """DreaMail only, and never in a table with other apps: what its own
        timers say about one more launch and seven clicks."""
        began = time.time()
        pid = int(self.ui("launch", self.path, *self.arguments, "DREAMAIL_PERF=1"))
        self.pid = pid
        time.sleep(8)
        clicked = []
        for index in range(7):
            clicked.append(time.time() - began)
            self.ui("click", *self.center(index))
            time.sleep(2)
        lines = run("log", "show", "--info", "--style", "ndjson", "--last", "2m", "--predicate",
                    f'processID == {pid} AND subsystem == "io.github.bateman.DreaMail.perf"', check=False).splitlines()
        text = [f"launch at {time.strftime('%H:%M:%S', time.localtime(began))}.{int(began % 1 * 1000):03d}, "
                f"clicks after {', '.join(f'{at:.2f}' for at in clicked)} s"]
        for line in lines:
            try:
                entry = json.loads(line)
                text.append(f"{entry['timestamp']} {entry.get('eventMessage', '')}")
            except (ValueError, KeyError):
                continue
        (self.out / "signposts.txt").write_text("\n".join(text))
        print("\n".join(text))
        self.quit()


def spread(values, digits=0):
    values = [value for value in values if value is not None]
    if not values:
        return "–"
    return f"{statistics.median(values):.{digits}f} ({min(values):.{digits}f} – {max(values):.{digits}f}, n={len(values)})"


def report(results):
    lines = ["### Memory, MB (a million bytes), every process of the app", "",
             "| App | Footprint | RSS, summed | Processes |", "|---|---:|---:|---:|"]
    for r in results:
        lines.append(f"| {r['app']} {r['version']} | {spread([m['footprint'] for m in r['memory']], 1)} | {spread([m['rss'] for m in r['memory']], 1)} "
                     f"| {spread([m['processes'] for m in r['memory']])} |")
    lines += ["", "### Speed, ms, median (fastest – slowest, samples)", "",
              "| App | Launch to window | Launch to list | Click to first change | Click to whole message |", "|---|---:|---:|---:|---:|"]
    for r in results:
        lines.append(f"| {r['app']} | {spread([x['window_ms'] for x in r['launches']])} | {spread([x['list_ms'] for x in r['launches']])} "
                     f"| {spread([x['first_ms'] for x in r['clicks']])} | {spread([x['complete_ms'] for x in r['clicks']])} |")
    lines += ["", "### At rest, per second over 60 s", "", "| App | CPU, ms | Wakeups | Idle wakeups |", "|---|---:|---:|---:|"]
    for r in results:
        lines.append(f"| {r['app']} | {spread([x['cpu_ms_per_s'] for x in r['rest']], 2)} | {spread([x['wakeups_per_s'] for x in r['rest']], 1)} "
                     f"| {spread([x['idle_wakeups_per_s'] for x in r['rest']], 1)} |")
    return "\n".join(lines)


def main():
    if len(sys.argv) < 3 or os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit(__doc__)
    work, mode, keys = Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3:]
    store = work / "results.json"
    results = json.loads(store.read_text()) if store.exists() else []
    if mode == "report":
        print(report([r for r in results if r.get("rest")]))
        return
    before, spent, busy = usage(os.getpid()), time.process_time(), 0
    while time.process_time() - spent < 1:
        busy += 1
    after = usage(os.getpid())
    seen = (after.user_time + after.system_time - before.user_time - before.system_time) * tick_seconds()
    print(f"check of the CPU clock: 1 s of work reads as {seen:.3f} s")
    failed = {}
    # The job ends after 60 minutes; one app takes about ten.
    started = float((work / "started").read_text()) if (work / "started").exists() else time.time()
    for key in keys:
        if mode == "measure" and time.time() - started > 46 * 60:
            failed[key] = "no time left in this job"
            continue
        print(f"::group::{key}", flush=True)
        app = App(work, key)
        try:
            app.setup()
            app.find_pane()
            if mode == "probe":
                print(json.dumps(memory(app.pid, app.out / "memory"), indent=1))
                print(json.dumps(at_rest(app.pid, 10)))
                app.quit()
            else:
                result = {}
                try:
                    app.measure(result)
                finally:
                    results.append(result)
                    store.write_text(json.dumps(results, indent=1))
            if app.spec.get("signposts"):
                app.signposts()
        except Exception as error:  # one app that fails must not stop the others
            failed[key] = str(error)
            print("FAILED:", error)
            try:
                app.shot("failed")
                (app.out / "failed.txt").write_text(app.ui("tree", app.pid, check=False))
            except Exception as again:
                print("no picture of it:", again)
        finally:
            try:
                app.quit()
            except Exception as error:
                print("quit:", error)
        print("::endgroup::", flush=True)
    for key, why in failed.items():
        print(f"::warning::{key} not measured: {why[:400]}")


if __name__ == "__main__":
    main()
