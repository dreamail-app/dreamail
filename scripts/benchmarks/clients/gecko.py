#!/usr/bin/env python3
"""A Thunderbird or Betterbird profile with one IMAP account on localhost
(docs/performance.md, "Other mail clients").

  gecko.py PROFILE PORT USER [PREF=JSON ...]

Everything but the account and the first-run pages keeps its default. The
password comes from gecko-login.json, in the form the app itself stores it.
"""
import base64
import gzip
import json
import sys
import time
from pathlib import Path

profile, port, user = Path(sys.argv[1]), int(sys.argv[2]), sys.argv[3]
profile.mkdir(parents=True, exist_ok=True)

prefs = {
    # The account.
    "mail.accountmanager.accounts": "account1,account2", "mail.accountmanager.defaultaccount": "account1",
    "mail.accountmanager.localfoldersserver": "server2",
    "mail.account.account1.identities": "id1", "mail.account.account1.server": "server1", "mail.account.account2.server": "server2",
    "mail.account.lastKey": 2,
    "mail.identity.id1.fullName": "Test User", "mail.identity.id1.useremail": user, "mail.identity.id1.valid": True,
    "mail.server.server1.type": "imap", "mail.server.server1.hostname": "localhost", "mail.server.server1.port": port,
    "mail.server.server1.userName": user, "mail.server.server1.name": user, "mail.server.server1.socketType": 0,
    "mail.server.server1.authMethod": 3, "mail.server.server1.login_at_startup": True, "mail.server.server1.check_new_mail": True,
    "mail.server.server2.type": "none", "mail.server.server2.hostname": "Local Folders", "mail.server.server2.userName": "nobody",
    "mail.server.server2.name": "Local Folders",
    # No first-run pages, questions or self-updates in the middle of a run.
    "mail.provider.suppress_dialog_on_startup": True, "mail.spotlight.firstRunDone": True, "mail.rights.version": 1,
    "mailnews.start_page_override.mstone": "ignore", "mail.shell.checkDefaultClient": False, "app.donation.eoy.version.viewed": 999,
    "datareporting.policy.dataSubmissionPolicyBypassNotification": True, "app.update.auto": False,
    "mail.inappnotifications.enabled": False,
    # Every message on a row of its own, newest first: Thunderbird opens a
    # conversation as a summary, not as a message.
    "mailnews.default_view_flags": 0, "mailnews.default_sort_type": 18, "mailnews.default_sort_order": 2,
}
prefs.update((name, json.loads(value)) for name, value in (extra.split("=", 1) for extra in sys.argv[4:]))
(profile / "user.js").write_text("".join(f"user_pref({json.dumps(k)}, {json.dumps(v)});\n" for k, v in prefs.items()))

stored = json.loads((Path(__file__).resolve().parent / "gecko-login.json").read_text())
(profile / "key4.db").write_bytes(gzip.decompress(base64.b64decode(stored["key4"])))
now = int(time.time() * 1000)
(profile / "logins.json").write_text(json.dumps({"nextId": 2, "version": 3, "potentiallyVulnerablePasswords": [], "dismissedBreachAlertsByLoginGUID": {}, "logins": [{
    "id": 1, "hostname": "imap://localhost", "httpRealm": "imap://localhost", "formSubmitURL": None,
    "usernameField": "", "passwordField": "", "encryptedUsername": stored["user"], "encryptedPassword": stored["password"],
    "guid": "{6f1c2a9e-0b7d-4c3e-9a51-2d8f7e4b1c00}", "encType": 1, "timeCreated": now, "timeLastUsed": now, "timePasswordChanged": now,
    "timesUsed": 1}]}))
