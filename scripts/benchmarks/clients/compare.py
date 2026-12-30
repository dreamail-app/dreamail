#!/usr/bin/env python3
"""Memory, speed and use at rest of DreaMail and other mail clients on one
macOS machine (docs/performance.md, "Other mail clients").

  compare.py WORK paint            does WebKit paint here, and an HTML message in DreaMail?
                                   fails if DreaMail's stays empty
  compare.py WORK setup APP...     installs each app, adds the account, finds the rows
                                   and takes one sample of everything, to see that it works
  compare.py WORK measure APP...   measures each app, after its set-up if it had none
  compare.py WORK report           the tables of WORK/results.json; fails if there are none

WORK holds the tools and inputs that .github/workflows/inbox-latency.yml
prepares: bin/ui, bin/screen and Maildir. Throwaway CI runners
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
    "dreamail": {"name": "DreaMail (v0.14.6 source, same mailbox)", "app": "/Applications/DreaMailBench.app", "signposts": True, "seconds": 7, "env": ["DREAMAIL_DEMO=1"]},
    "dreamail-release": {
        "name": "DreaMail (released app, demo mailbox)", "app": "/Applications/DreaMail.app", "env": ["DREAMAIL_DEMO=1"],
        # Its own demo mail: the released app cannot open the benchmark's.
        "subjects": ["Re: Design review Monday", "Draft ready for your review", "[dreamail] CI passed on main", "Your receipt from Anthropic",
                     "The State of Local AI", "Reminder: Board sync at 2pm", "Hacker Newsletter #742", "Your invoice from the App Store",
                     "Dinner Saturday?", "Garden plot rota", "Documents for the quarterly review"],
        "html": "[dreamail] CI passed on main",
        "url": f"{GITHUB}/dreamail-app/dreamail/releases/download/v0.14.6/DreaMail-0.14.6.dmg", "sha256": "bbb8847878479b5fdbcbad6e07d376602b84f94adefcc0d32a4bcfd009dabfb3"},
    "thunderbird": {
        "name": "Thunderbird", "app": "/Applications/Thunderbird.app", "gecko": True,
        "url": "https://download-installer.cdn.mozilla.net/pub/thunderbird/releases/162.0/mac/en-US/Thunderbird%20162.0.dmg",
        "sha256": "99a10e67ac44332e05f3a199965e1fc05e07b9584a251bc75b55b1c2b2a38832"},
    "betterbird": {
        "name": "Betterbird", "app": "/Applications/Betterbird.app", "gecko": True,
        "url": "https://www.betterbird.eu/downloads/MacDiskImage/betterbird-153.9.0esr-bb15.en-US.mac-arm64.dmg",
        "sha256": "9b6302babbdd0988145fa3e9d099d1149aab7e9e12ad57ebcd725ca4c9ad5a0f"},
    "flectar": {
        "name": "Flectar Mail", "seconds": 7, "app": "/Applications/Flectar Mail.app", "wizard": True,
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


class OwnerIsBack(BaseException):
    """A person uses the Mac again (mac.py): everything stops, whatever is
    being done. Not an Exception, so that no step takes it for a failure."""


# mac.py: `footprint` needs sudo, which a Mac in use is not asked for.
USE_FOOTPRINT_TOOL = True


def run(*command, check=True, timeout=180, **options):
    result = subprocess.run([str(part) for part in command], capture_output=True, text=True, timeout=timeout, **options)
    if result.returncode == 77 and "BENCH_PID" in (options.get("env") or {}):
        raise OwnerIsBack(result.stderr.strip() or "the measured app is not in front")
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
    out, tool = raw.with_suffix(".json"), {}
    if USE_FOOTPRINT_TOOL:
        run("sudo", "footprint", "-j", out, *found, check=False)
        raw.with_suffix(".txt").write_text(run("sudo", "footprint", *found, check=False))
    try:
        tool = {p["pid"]: p["footprint"] / 1e6 for p in json.loads(out.read_text())["processes"]}
    except (OSError, ValueError, KeyError) as error:
        if USE_FOOTPRINT_TOOL:
            print("footprint gave no JSON:", error)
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
                run("hdiutil", "attach", "-nobrowse", "-readonly", "-mountpoint", mount, package, stdin=subprocess.DEVNULL)
                try:
                    run("ditto", next(mount.glob("*.app")), self.path)
                finally:
                    run("hdiutil", "detach", "-force", mount, check=False)
        info = f"{self.path}/Contents/Info.plist"
        self.version = run("plutil", "-extract", "CFBundleShortVersionString", "raw", info)
        print(f"  {self.name}: version {self.version}, build {run('plutil', '-extract', 'CFBundleVersion', 'raw', info, check=False)}")
        if self.spec.get("gecko"):
            run(sys.executable, HERE / "gecko.py", self.work / "profiles" / self.key, IMAP, USER)

    def labels(self, on):
        """Gecko builds its accessibility tree only for some clients: always
        for finding the rows, never different from the default when timed."""
        if self.spec.get("gecko"):
            settings = self.work / "profiles" / self.key / "user.js"
            lines = [line for line in settings.read_text().splitlines() if "accessibility.force_disabled" not in line]
            settings.write_text("\n".join([*lines, f'user_pref("accessibility.force_disabled", {-1 if on else 0});', ""]))

    def launch(self):
        self.ui("release")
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

    def clean_up(self):
        """Nothing of this app may be left for the next one: no process, no
        question of macOS on the screen."""
        self.quit()
        for pid in run("pgrep", "-f", f"^{re.escape(self.path)}/", check=False).split():
            print("  left over, killed:", run("ps", "-o", "comm=", "-p", pid, check=False))
            run("kill", "-9", pid, check=False)
        self.ui("release")
        answered = self.ui("decline", 1, check=False)
        if answered:
            print("  ", answered.replace("\n", " / "))

    def bounds(self):
        return tuple(map(int, self.ui("bounds", self.pid).split()))

    def ensure_place(self):
        """The window at its place. Asks the window server, not the app: an
        app that is asked by an accessibility client may load more code."""
        remedy = self.work / "remedy"
        if remedy.exists() and remedy.read_text() == "raised":
            self.ui("raise", self.pid)  # for every app alike, see paint()
        if self.bounds() != WINDOW:
            print("  the window is at", self.bounds(), "and is moved")
            self.place()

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
        # On a file this tool wrote itself: no need for the guards of screen().
        done = subprocess.run([str(self.work / "bin/screen"), "text", str(self.shot(name))], capture_output=True, text=True, timeout=120)
        if done.stderr.strip():
            print("  ", done.stderr.strip()[:300].replace("\n", " / "))
        return json.loads(done.stdout or "[]")

    # -------------------------------------------------------- the account

    def wizard(self):
        """Adds the IMAP account through the app's own set-up pages, found by
        their accessibility labels. It never accepts terms or licences and
        never signs up for anything: those pages stop it."""
        values = [(r"smtp.*port|outgoing.*port", str(SMTPS)), (r"imap.*port|incoming.*port", str(IMAPS)),
                  (r"smtp|outgoing", "localhost"), (r"imap|incoming|^(host|server)", "localhost"),
                  (r"password", PASSWORD), (r"user|login", USER), (r"mail|address", USER), (r"name", "Test User")]
        go = (r"^(connect account|connect|continue|next|add account|add|sign in|log in|check settings|save|finish|done|start|"
              r"trust this certificate|type settings)( \||$)")
        by_hand = False
        for step in range(14):
            time.sleep(3)
            self.ui("decline", 0, check=False)
            self.shot(f"setup-{step:02d}")
            tree = self.ui("tree", self.pid, check=False)
            (self.out / f"setup-{step:02d}.txt").write_text(tree)
            if len(self.rows_in(tree)) >= 3:
                print(f"  the mail list shows after {step} set-up steps")
                return
            if not by_hand:
                by_hand = bool(self.ui("press", self.pid, r"^set up manually", check=False))
                if by_hand:
                    print(f"  step {step}: set up manually")
                    continue
            fields, ports = json.loads(self.ui("fields", self.pid, check=False) or "[]"), [str(IMAPS), str(SMTPS)]
            for field in fields:
                name, value = field["label"].lower().strip(" *:"), None
                if re.fullmatch(r"port( \| port)*", name):
                    value = ports.pop(0) if ports else None
                else:
                    value = next((v for pattern, v in values if re.search(pattern, name)), None)
                    if field["secure"]:
                        value = PASSWORD
                # A password reads as dots of its length.
                if value is not None and field["value"] != value and not (value == PASSWORD and len(field["value"]) == len(PASSWORD)):
                    print(f"  field {field['index']} [{field['label']}] = {value}:", self.ui("fill", self.pid, field["index"], value, check=False)[-60:])
            pressed = self.ui("press", self.pid, go, check=False) if fields else ""
            if fields and not pressed:
                # The button may be below the edge of the window.
                left, top, width, height = self.bounds()
                self.ui("scroll", left + width // 2, top + height // 2, -100)
                time.sleep(1)
                pressed = self.ui("press", self.pid, go, check=False)
            for pattern in (r"another provider|other provider|another address|^other|^imap", go, r"manual|set up yourself|enter .*server|imap",
                            r"get started|add .*account|skip|not now|later"):
                pressed = pressed or self.ui("press", self.pid, pattern, check=False)
            print(f"  step {step}: {pressed or 'nothing to press'}")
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
        """[(subject, is it an HTML newsletter)], newest first. Also
        fills self.plain: the subjects of the messages without HTML."""
        if "subjects" in self.spec:
            self.plain = set()
            return [(subject, subject == self.spec["html"]) for subject in self.spec["subjects"]]
        inbox = [message for _, message, labels in mailbox.read_maildir(self.work / "Maildir") if "INBOX" in labels][:16]
        pages = [message.get_body(("html",)) for message in inbox]
        self.plain = {message["Subject"] for message, page in zip(inbox, pages) if page is None}
        return [(message["Subject"], bool(page and 'class="wrap"' in page.get_content())) for message, page in zip(inbox, pages)]

    def rows_in(self, tree):
        """The rows by their accessibility labels."""
        spots = []
        for line in tree.splitlines():
            found = re.search(r"@(-?\d+),(-?\d+) (\d+)x(\d+)$", line)
            if found:
                spots.append((line, *map(int, found.groups())))
        rows = []
        for subject, newsletter in self.targets():
            mine = [spot for spot in spots if subject[:32] in spot[0] and spot[3] > 20 and 8 < spot[4] < 160
                    and WINDOW[1] + 40 < spot[2] < WINDOW[1] + WINDOW[3] - 20]
            if mine:
                # The list is left of the reading pane; a row holds its texts.
                _, x, y, width, height = min(mine, key=lambda spot: (spot[1] > min(m[1] for m in mine) + 60, -spot[3]))
                rows.append({"subject": subject, "newsletter": newsletter, "x": x, "y": y, "width": width, "height": height, "by": "accessibility"})
        return rows

    def rows_on(self, name):
        """The rows by the text on a picture, for an app without labels."""
        lines, rows = self.read(name), []
        (self.out / f"{name}-text.json").write_text(json.dumps(lines))
        for subject, newsletter in self.targets():
            best = None
            for line in lines:
                seen = line["text"].strip()
                if len(seen) < 10 or line["y"] < WINDOW[1] + 40:
                    continue
                for form in (subject, subject.split(": ", 1)[-1]):
                    size = min(len(seen), len(form))
                    score = difflib.SequenceMatcher(None, seen[:size].lower(), form[:size].lower()).ratio()
                    if size >= 10 and score > 0.86 and (best is None or line["x"] < best["x"] - 20):
                        best = line
            if best:
                rows.append({"subject": subject, "newsletter": newsletter, "x": best["x"], "y": best["y"], "width": best["width"],
                             "height": best["height"], "by": "picture"})
        return rows

    def find_rows(self, name):
        """The rows of the newest messages, from the top: [{subject, x, y, ...}, ...]."""
        self.ui("tree", self.pid, check=False)  # some apps build their tree only once somebody asks
        time.sleep(2)
        tree = self.ui("tree", self.pid, check=False)
        (self.out / f"{name}.txt").write_text(tree)
        rows = max(self.rows_in(tree), self.rows_on(name), key=len)
        return sorted(rows, key=lambda row: row["y"])

    def click_inbox(self):
        """Opens the Inbox of an app that starts elsewhere."""
        tree = self.ui("tree", self.pid, check=False)
        (self.out / "folders.txt").write_text(tree)
        for line in tree.splitlines():
            found = re.search(r"(?:\[|= |\| )Inbox\b.*@(-?\d+),(-?\d+) (\d+)x(\d+)$", line)
            if found:
                x, y, width, height = map(int, found.groups())
                if x < WINDOW[0] + 400 and y > WINDOW[1] + 40 and 8 < height < 80:
                    self.ui("click", x + width // 2, y + height // 2)
                    return "accessibility"
        for line in self.read("folders"):
            if line["text"].strip().lower().startswith("inbox") and line["x"] < WINDOW[0] + 400:
                self.ui("click", int(line["x"] + 20), int(line["y"] + line["height"] / 2))
                return "picture"
        return "not found"

    def setup(self):
        self.install()
        self.labels(True)
        self.launch()
        print(self.ui("decline", 30 if self.spec.get("gecko") else 2, check=False))
        self.place()
        if self.spec.get("wizard"):
            self.wizard()
        time.sleep(5)
        if self.spec.get("gecko"):
            self.answer_password()
            wait_quiet(self.pid)
            print("  Inbox opened by:", self.click_inbox())
            time.sleep(5)
        wait_quiet(self.pid)
        self.frame = self.place()
        self.rows = self.find_rows("inbox")
        for row in self.rows:
            print(f"  row at {row['x']:.0f},{row['y']:.0f} {row['width']:.0f}x{row['height']:.0f} by {row['by']}: {row['subject']}")
        if len(self.rows) < 5:
            raise RuntimeError(f"only {len(self.rows)} of the messages found in the list")
        # Seven to click, as in Flectar's method, and the plain-text ones
        # further down that this window shows.
        self.plain_rows = [row for row in self.rows if row["subject"] in self.plain][:2]
        self.rows = self.rows[:7]
        self.find_pane()
        (self.out / "state.json").write_text(json.dumps({key: getattr(self, key) for key in ("version", "frame", "rows", "plain_rows", "pane", "newsletter")}))
        self.try_out()

    def load(self):
        state = json.loads((self.out / "state.json").read_text())
        self.targets()  # fills self.plain
        for key, value in state.items():
            setattr(self, key, value)

    def has_body(self, row, seen):
        """Is the message of that row really there? A pane that stays empty,
        or shows a summary instead, gives no figure."""
        if "subjects" in self.spec:  # the demo mail: only its HTML message is long enough to tell
            return not row["newsletter"] or seen["dark_pixels"] >= 1000
        if row["newsletter"]:
            return seen["newsletter_pixels"] >= 5000
        return seen["dark_pixels"] >= 1500

    def body_on_screen(self, name, index):
        seen = json.loads(self.screen("body", self.shot(name), self.area(self.pane)))
        there = self.has_body(self.rows[index], seen)
        print(f"  {name}: message {'on the screen' if there else 'NOT on the screen'} {seen}")
        return there

    # ------------------------------------------------------ measurements

    def center(self, index):
        row = index if isinstance(index, dict) else self.rows[index]
        # The middle: a row has its star and its check box at the ends.
        return int(row["x"] + row["width"] * 0.55), int(row["y"] + row["height"] / 2)

    def find_pane(self):
        """Where the message shows: what differs between two messages below
        the seven rows, where the list stays as it is. The last 20 points are
        left out: scroll bars live there."""
        count = len(self.rows)
        newsletter = next((i for i in range(count) if self.rows[i]["newsletter"]), 0)
        other = next((i for i in range(count) if not self.rows[i]["newsletter"]), 1)
        self.newsletter = newsletter
        shots = []
        for index in (other, newsletter):
            self.ui("click", *self.center(index))
            time.sleep(4)
            shots.append(self.shot(f"message-{index}"))
        left, top, width, height = self.frame
        below = int(self.rows[-1]["y"] + self.rows[-1]["height"] + 30)
        edge = int(max(row["x"] + row["width"] for row in self.rows)) + 4
        if edge > left + width * 0.75:  # rows across the window: the message is under them
            edge = int(min(row["x"] for row in self.rows))
            x, y, wide, tall = map(int, self.screen("diff", *shots, f"{edge},{below},{left + width - 20 - edge},{top + height - 30 - below}").split())
            self.pane = (x, y, wide, tall)
        else:
            x, _, wide, _ = map(int, self.screen("diff", *shots, f"{edge},{below},{left + width - edge},{top + height - 10 - below}").split())
            self.pane = (x, top + 90, wide - 20, height - 100)
        print("  reading pane:", self.pane)
        if self.pane[2] < 300 or self.pane[3] < 200:
            raise RuntimeError(f"no reading pane found: {self.pane}")

    def area(self, box):
        return ",".join(str(int(part)) for part in box)

    def reopen(self):
        """Where the window and its list come back after a quit. Not timed."""
        self.quit()
        self.labels(True)
        self.launch()
        time.sleep(self.spec.get("seconds", 10))
        self.opened = self.bounds()
        rows = self.find_rows("reopened")
        print(f"  the window comes back at {self.opened}, {len(rows)} rows found")
        if len(rows) < 3:
            raise RuntimeError("the app does not open with the mail list")
        self.quit()
        self.labels(False)
        first = rows[:3]
        x, y = min(row["x"] for row in first) - 10, first[0]["y"] - 24
        self.first_rows = (x, y, max(row["x"] + row["width"] for row in first) + 10 - x, first[2]["y"] + first[2]["height"] + 24 - y)

    def time_launch(self, save):
        saved = ["--save", self.out] if save else []
        launch = json.loads(self.screen("start", self.area(self.opened), "--list", self.area(self.first_rows),
                                        "--seconds", self.spec.get("seconds", 10), *saved, "--", self.path, *self.arguments))
        self.pid = launch["pid"]
        launch["frame"] = self.bounds()
        print("  launch:", json.dumps(launch), flush=True)
        return launch

    def time_clicks(self, order):
        points = ";".join("{},{}".format(*self.center(index)) for index in order)
        clicks = json.loads(self.screen("clicks", self.area(self.pane), "--save", self.out, "--points", points))
        for index, click in zip(order, clicks):
            row = index if isinstance(index, dict) else self.rows[index]
            click["row"] = row["subject"]
            click["newsletter"], click["plain"] = row["newsletter"], row["subject"] in self.plain
            print(f"  click on {row['subject'][:40]}: {click['first_ms']} / {click['complete_ms']} ms, pictures at {click['changes_ms']}, {click['body']}", flush=True)
            if not self.has_body(row, click["body"]):
                print("    no message on the screen: no figure")
                click["first_ms"], click["complete_ms"], click["no_body"] = None, None, True
        return clicks

    def try_out(self):
        """One sample of each kind, to show early whether the app can be
        measured. The build may be running beside it: never a result."""
        self.reopen()
        sample = {"launch": self.time_launch(True)}
        self.ensure_place()
        time.sleep(3)
        sample["clicks"] = self.time_clicks([0, 1, 2])
        self.ui("click", *self.center(self.newsletter))
        time.sleep(4)
        sample["body"] = self.body_on_screen("try-body", self.newsletter)
        sample["memory"] = memory(self.pid, self.out / "try-memory")
        sample["rest"] = at_rest(self.pid, 5)
        print("  memory:", json.dumps(sample["memory"]))
        print("  at rest:", json.dumps(sample["rest"]))
        (self.out / "try.json").write_text(json.dumps(sample, indent=1))
        if not sample["body"]:
            raise RuntimeError("the message is not on the screen: no figure can be taken")
        if sample["launch"]["list_ms"] is None or None in [click["complete_ms"] for click in sample["clicks"][1:]]:
            print("  WARNING: a time is missing in the first try")
        self.quit()

    def measure(self, result):
        result.update(app=self.name, version=self.version, window=self.frame, pane=self.pane, rows=self.rows)
        self.reopen()
        result["launches"] = []
        for number in range(LAUNCHES):
            result["launches"].append(self.time_launch(number == 0))
            if number < LAUNCHES - 1:
                self.quit()
        self.ensure_place()
        wait_quiet(self.pid, limit=60)
        count = len(self.rows)
        sequence = CLICKS if count == 7 else [(number + 1) % count for number in range(len(CLICKS))]
        result["clicks"] = self.time_clicks([0, *range(count), *sequence])[-len(sequence):]
        result["plain_clicks"] = []
        if len(self.plain_rows) == 2:  # two, in turn: a click on the open message changes nothing
            result["plain_clicks"] = self.time_clicks([*self.plain_rows, *(self.plain_rows * (len(CLICKS) // 2))])[2:]
        self.quit()
        result["memory"], result["rest"] = [], []
        for number in range(MEMORY_RUNS):
            began = time.monotonic()
            self.launch()
            time.sleep(10)
            self.ensure_place()
            self.ui("click", *self.center(self.newsletter))
            time.sleep(12)
            if not self.body_on_screen(f"body-{number}", self.newsletter):
                raise RuntimeError("the message is not on the screen: no memory figure")
            time.sleep(max(0, 60 - (time.monotonic() - began)))
            sample = memory(self.pid, self.out / f"memory-{number}")
            print("  memory:", json.dumps(sample), flush=True)
            rest = at_rest(self.pid)
            print("  at rest:", json.dumps(rest), flush=True)
            print("  state:", self.ui("state", self.pid, check=False))
            if not self.body_on_screen(f"memory-{number}", self.newsletter):
                raise RuntimeError("the message left the screen: no memory figure")
            result["memory"].append(sample)
            result["rest"].append(rest)
            self.quit()

    def signposts(self):
        """DreaMail only, and never in a table with other apps: what its own
        timers say about one more launch and seven clicks."""
        began = time.time()
        pid = int(self.ui("launch", self.path, "DREAMAIL_PERF=1", *self.arguments))
        self.pid = pid
        time.sleep(8)
        clicked = []
        for index in range(len(self.rows)):
            clicked.append(self.ui("click", *self.center(index)))
            time.sleep(2)
        lines = run("log", "show", "--info", "--style", "ndjson", "--last", "2m", "--predicate",
                    f'processID == {pid} AND subsystem == "io.github.bateman.DreaMail.perf"', check=False).splitlines()
        clock = lambda at: f"{time.strftime('%H:%M:%S', time.localtime(at))}.{int(at % 1 * 1000):03d}"
        downs = [float(found) for found in re.findall(r"mouse down at ([\d.]+)", " ".join(clicked))]
        text = [f"launch at {clock(began)}, mouse down at {', '.join(map(clock, downs))}"]
        for line in lines:
            try:
                entry = json.loads(line)
                text.append(f"{entry['timestamp']} {entry.get('eventMessage', '')}")
            except (ValueError, KeyError):
                continue
        (self.out / "signposts.txt").write_text("\n".join(text))
        print("\n".join(text))
        self.quit()


def colour_share(work, picture, area, colour):
    share = run(work / "bin/screen", "share", picture, area, colour, check=False)
    return round(float(share), 2) if share else None


def paint(work):
    """Where does an HTML page show: in bare web views, in Safari, in DreaMail;
    on ScreenCaptureKit's pictures and on `screencapture`'s?"""
    out = work / "out/paint"
    out.mkdir(parents=True, exist_ok=True)
    ui = lambda *args: run(work / "bin/ui", *args, check=False)
    found = {}

    def both(name):
        run(work / "bin/screen", "shot", out / f"{name}.png", check=False)
        run("screencapture", "-x", out / f"{name}-screencapture.png", check=False)
        return {"ScreenCaptureKit": out / f"{name}.png", "screencapture": out / f"{name}-screencapture.png"}

    views = ["bare", "no background", "clipped", "clipped, no background", "private store", "no GPU process"]
    colours = ["c00000", "00a000", "0000c0", "c000c0", "00a0a0", "c08000"]
    for kind in ("webtest", "webtest-sandboxed"):
        app, log = work / f"bin/{kind}.app", out / f"{kind}.log"
        run("open", "-n", "--stdout", log, "--stderr", log, app, check=False)
        time.sleep(12)
        pid = int((run("pgrep", "-f", f"{kind}.app/", check=False).split() or ["0"])[0])
        for moment in ("loaded", "resized"):
            if moment == "resized":
                ui("frame", pid, 0, 60, 1220, 460)
                time.sleep(3)
            box = [int(part) for part in (ui("bounds", pid) or "0 0 1200 430").split()]
            for way, picture in both(f"{kind}-{moment}").items():
                shares = {}
                for index, view in enumerate(views):
                    column = f"{box[0] + index * 200 + 20},{box[1] + 100},160,220"
                    shares[view] = colour_share(work, picture, column, colours[index])
                found[f"{kind}, {moment}, {way}"] = shares
        found[f"{kind}, processes"] = sorted(family(pid).values()) if pid else "did not start"
        if pid:
            run("kill", "-9", pid, check=False)
        print((log.read_text() if log.exists() else "")[:4000])

    page = out / "page.html"
    page.write_text("<html><body style='margin:0;background:#c000c0'><h1>Paint test</h1></body></html>")
    run("open", "-a", "Safari", page, check=False)
    time.sleep(12)
    ui("decline", 1)
    for way, picture in both("safari").items():
        found[f"Safari, {way}"] = colour_share(work, picture, "200,250,900,450", "c000c0")
    pid = int((run("pgrep", "-x", "Safari", check=False).split() or ["0"])[0])
    found["Safari, processes"] = sorted(family(pid).values()) if pid else "did not start"
    run("pkill", "-9", "-x", "Safari", check=False)

    # DreaMail as released, with the HTML message of its demo mail. First as
    # it is; then, where nothing shows, in front again and on a display that
    # is kept awake: WebKit paints only for a window that macOS calls visible.
    app, remedy = App(work, "dreamail-release"), None
    app.out, app.pane = out, (680, 130, 610, 700)

    def look(name, act):
        act()
        time.sleep(5)
        best = 0
        for way, picture in both(name).items():
            seen = json.loads(app.screen("body", picture, app.area(app.pane)))["dark_pixels"]
            found[f"{name}, {way}"] = seen
            best = max(best, seen)
        found[f"{name}, state"] = ui("state", app.pid)
        return best >= 1000

    def fresh(name):
        app.launch()
        app.place()
        time.sleep(8)
        app.rows = [row for row in app.find_rows(f"{name}-list") if row["newsletter"]]
        x, y = app.center(0)
        return look(f"{name}-opened", lambda: app.ui("click", x, y)) or look(f"{name}-later", lambda: time.sleep(5))

    try:
        app.install()
        if fresh("dreamail"):
            remedy = "none"
        else:
            raised = look("dreamail-raised", lambda: ui("raise", app.pid))
            look("dreamail-behind", lambda: run("open", "-a", "Finder", check=False))
            look("dreamail-raised-again", lambda: ui("raise", app.pid))
            look("dreamail-scrolled", lambda: app.ui("scroll", 980, 500, -50))
            look("dreamail-scrolled-back", lambda: app.ui("scroll", 980, 500, 50))
            look("dreamail-resized", lambda: app.ui("frame", app.pid, 0, 40, 1400, 820))
            tree = app.ui("tree", app.pid, check=False)
            (out / "dreamail-tree.txt").write_text(tree)
            found["DreaMail, HTML text in the accessibility tree"] = "All checks have passed" in tree
            found["DreaMail, processes"] = sorted(family(app.pid).values())
            app.quit()
            subprocess.Popen(["caffeinate", "-dimsu"], start_new_session=True)
            time.sleep(5)
            remedy = "display kept awake" if fresh("dreamail-awake") else "raised" if raised else None
        found["DreaMail, processes at the end"] = sorted(family(app.pid).values())
    except Exception as error:
        found["DreaMail"] = f"failed: {error}"
    finally:
        app.clean_up()
    found["what makes the message show"] = remedy or "nothing tried here"
    (work / "remedy").write_text(remedy or "")

    log = run("log", "show", "--last", "6m", "--style", "compact", "--predicate",
              '(process CONTAINS "WebKit" OR subsystem == "com.apple.WebKit") AND (messageType == error OR messageType == fault '
              'OR eventMessage CONTAINS[c] "gpu" OR eventMessage CONTAINS[c] "crash" OR eventMessage CONTAINS[c] "terminat")', check=False, timeout=170)
    (out / "webkit.log").write_text(log)
    print("\n".join(line[:300] for line in log.splitlines()[:60]))
    for folder in (Path.home() / "Library/Logs/DiagnosticReports", Path("/Library/Logs/DiagnosticReports")):
        for report_file in sorted(folder.glob("*")) if folder.is_dir() else []:
            if re.search(r"webkit|dreamail|safari|webtest", report_file.name, re.I):
                print("crash report:", report_file)
                run("sudo", "cp", report_file, out, check=False)
    run("sudo", "chmod", "-R", "a+r", out, check=False)
    (out / "paint.json").write_text(json.dumps(found, indent=1))
    print(json.dumps(found, indent=1))
    if not remedy:
        sys.exit("::error::DreaMail shows no HTML message on this machine: nothing is measured")


def spread(values, digits=0):
    values = [value for value in values if value is not None]
    if not values:
        return "–"
    return f"{statistics.median(values):.{digits}f} ({min(values):.{digits}f} – {max(values):.{digits}f}, n={len(values)})"


def report(results):
    how = ("`footprint`" if all(m["footprint"] is not None for r in results for m in r["memory"])
           else "phys_footprint from `proc_pid_rusage`, not the `footprint` tool")
    lines = [f"### Memory, MB (a million bytes), every process of the app, {how}", "",
             "| App | Footprint | RSS, summed | Processes |", "|---|---:|---:|---:|"]
    for r in results:
        lines.append(f"| {r['app']} {r['version']} | {spread([m['footprint'] if m['footprint'] is not None else m['rusage_footprint'] for m in r['memory']], 1)} | {spread([m['rss'] for m in r['memory']], 1)} "
                     f"| {spread([m['processes'] for m in r['memory']])} |")
    lines += ["", "### Speed, ms, median (fastest – slowest, samples)", "",
              "| App | Launch to window | Launch to list | HTML: click to first change | HTML: click to whole message "
             "| Plain text: click to first change | Plain text: click to whole message |", "|---|---:|---:|---:|---:|---:|---:|"]
    for r in results:
        html = [x for x in r["clicks"] if not x["plain"]]
        plain = r.get("plain_clicks", [])
        lines.append(f"| {r['app']} | {spread([x['window_ms'] for x in r['launches']])} | {spread([x['list_ms'] for x in r['launches']])} "
                     f"| {spread([x['first_ms'] for x in html])} | {spread([x['complete_ms'] for x in html])} "
                     f"| {spread([x['first_ms'] for x in plain])} | {spread([x['complete_ms'] for x in plain])} |")
    lines += ["", "### At rest, per second over 60 s", "", "| App | CPU, ms | Wakeups | Idle wakeups |", "|---|---:|---:|---:|"]
    for r in results:
        lines.append(f"| {r['app']} | {spread([x['cpu_ms_per_s'] for x in r['rest']], 2)} | {spread([x['wakeups_per_s'] for x in r['rest']], 1)} "
                     f"| {spread([x['idle_wakeups_per_s'] for x in r['rest']], 1)} |")
    return "\n".join(lines)


def main():
    if len(sys.argv) < 3 or sys.argv[2] not in ("paint", "setup", "measure", "report") or os.environ.get("GITHUB_ACTIONS") != "true":
        sys.exit(__doc__)
    work, mode, keys = Path(sys.argv[1]).resolve(), sys.argv[2], sys.argv[3:]
    store = work / "results.json"
    results = json.loads(store.read_text()) if store.exists() else []
    if mode == "report":
        done = [r for r in results if len(r.get("rest", [])) == MEMORY_RUNS]
        print(report(done))
        if not done:
            sys.exit("::error::no app was measured")
        return
    before, spent, busy = usage(os.getpid()), time.process_time(), 0
    while time.process_time() - spent < 1:
        busy += 1
    after = usage(os.getpid())
    seen = (after.user_time + after.system_time - before.user_time - before.system_time) * tick_seconds()
    print(f"check of the CPU clock: 1 s of work reads as {seen:.3f} s")
    if mode == "paint":
        paint(work)
        return
    failed = {}
    # The job ends after 60 minutes, and a job that is cut off uploads nothing.
    started = float((work / "started").read_text()) if (work / "started").exists() else time.time()
    signal.signal(signal.SIGALRM, lambda *_: (_ for _ in ()).throw(TimeoutError("took too long, stopped")))
    finish = min(started + 57 * 60, float(os.environ.get("FINISH_BY") or "inf"))
    for key in keys:
        # One app takes about eight minutes to measure.
        if finish - time.time() < (8 if mode == "measure" else 1) * 60:
            failed[key] = "no time left in this job"
            continue
        print(f"::group::{mode} {key}", flush=True)
        app = App(work, key)
        left = finish - time.time()
        # One app that hangs may not take the time of the others.
        signal.alarm(max(1, int(min(left, (7 if mode == "setup" else 14) * 60))))
        try:
            if mode == "setup" or not (app.out / "state.json").exists():
                if mode == "measure" and (app.out / "failed-setup.png").exists():
                    raise RuntimeError("its set-up failed")
                app.setup()
            else:
                app.load()
            if mode == "measure":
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
                if not (app.out / "failed-setup.png").exists() or mode == "setup" or app.pid:
                    app.shot(f"failed-{mode}")
                if app.pid:
                    (app.out / f"failed-{mode}.txt").write_text(app.ui("tree", app.pid, check=False))
            except Exception as again:
                print("no picture of it:", again)
        finally:
            signal.alarm(90)
            try:
                app.clean_up()
            except Exception as error:
                print("clean up:", error)
            signal.alarm(0)
        print("::endgroup::", flush=True)
    for key, why in failed.items():
        print(f"::warning::{key} {'not set up' if mode == 'setup' else 'not measured'}: {why[:400]}")


if __name__ == "__main__":
    main()
