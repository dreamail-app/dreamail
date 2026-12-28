#!/usr/bin/env python3
"""A Thunderbird or Betterbird profile with one IMAP account on localhost
(docs/performance.md, "Other mail clients").

  gecko.py PROFILE NSS_LIBRARY PORT USER PASSWORD

Everything but the account and the first-run pages keeps its default. The
password goes in the profile the way the app itself stores it, encrypted by
the app's own NSS library; it opens a server that listens on localhost only.
The account is written first: without the password the app asks for it.
"""
import base64
import ctypes
import json
import sys
import time
import uuid
from pathlib import Path

profile, library, port, user, password = Path(sys.argv[1]), sys.argv[2], int(sys.argv[3]), sys.argv[4], sys.argv[5]


class Item(ctypes.Structure):
    _fields_ = [("type", ctypes.c_uint), ("data", ctypes.c_char_p), ("len", ctypes.c_uint)]


class Out(ctypes.Structure):
    _fields_ = [("type", ctypes.c_uint), ("data", ctypes.c_void_p), ("len", ctypes.c_uint)]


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
(profile / "user.js").write_text("".join(f"user_pref({json.dumps(k)}, {json.dumps(v)});\n" for k, v in prefs.items()))

nss = ctypes.CDLL(library)
nss.PK11_GetInternalKeySlot.restype = ctypes.c_void_p
nss.PK11_InitPin.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
nss.PK11_NeedUserInit.argtypes = [ctypes.c_void_p]
nss.PK11SDR_Encrypt.argtypes = [ctypes.POINTER(Item), ctypes.POINTER(Item), ctypes.POINTER(Out), ctypes.c_void_p]
if nss.NSS_InitReadWrite(b"sql:" + str(profile).encode()):
    sys.exit("NSS did not open the profile")
slot = nss.PK11_GetInternalKeySlot()
if nss.PK11_NeedUserInit(slot) and nss.PK11_InitPin(slot, None, b""):
    sys.exit("NSS did not start the key store")


def encrypted(value):
    data, out = value.encode(), Out()
    if nss.PK11SDR_Encrypt(Item(0, b"", 0), Item(0, data, len(data)), out, None):
        sys.exit("NSS did not encrypt")
    return base64.b64encode(ctypes.string_at(out.data, out.len)).decode()


now = int(time.time() * 1000)
(profile / "logins.json").write_text(json.dumps({"nextId": 2, "version": 3, "potentiallyVulnerablePasswords": [], "dismissedBreachAlertsByLoginGUID": {}, "logins": [{
    "id": 1, "hostname": "imap://localhost", "httpRealm": "imap://localhost", "formSubmitURL": None,
    "usernameField": "", "passwordField": "", "encryptedUsername": encrypted(user), "encryptedPassword": encrypted(password),
    "guid": "{%s}" % uuid.uuid4(), "encType": 1, "timeCreated": now, "timeLastUsed": now, "timePasswordChanged": now, "timesUsed": 1}]}))
nss.NSS_Shutdown()
