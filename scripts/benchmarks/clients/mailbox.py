#!/usr/bin/env python3
"""The mail client comparison's mailbox for DreaMail (docs/performance.md).

  mailbox.py json MAILDIR OUT.json   the Maildir as rows of DreaMail's database
  mailbox.py patch TREE OUT.json     makes a throwaway source tree start on it

DreaMail has no IMAP, so the messages the IMAP clients download are put in its
fictional database. `patch` changes only the tree it is given, never this one.
"""
import email
import email.policy
import email.utils
import json
import re
import shutil
import sys
from pathlib import Path

ACCOUNT = "you@example.com"  # DemoSeed.account
APPLE_EPOCH = 978307200      # Foundation's default for a Date in JSON
FOLDERS = {"": "INBOX", ".Archive": "", ".Sent": "SENT"}
HERE = Path(__file__).resolve().parent


def read_maildir(maildir):
    """(path, message, gmail labels), newest first."""
    found = []
    for folder, label in FOLDERS.items():
        for path in (Path(maildir) / folder / "cur").iterdir():
            message = email.message_from_bytes(path.read_bytes(), policy=email.policy.default)
            flags = path.name.rsplit(",", 1)[-1]
            labels = [label] if label else []
            labels += ["UNREAD"] if "S" not in flags else []
            labels += ["STARRED"] if "F" in flags else []
            found.append((path, message, labels))
    return sorted(found, key=lambda item: email.utils.parsedate_to_datetime(item[1]["Date"]), reverse=True)


def rows(maildir):
    messages, attachments = [], []
    for number, (_, message, labels) in enumerate(read_maildir(maildir)):
        key = f"bench{number}"
        plain = message.get_body(("plain",)).get_content()
        html = message.get_body(("html",))
        files = list(message.iter_attachments())
        address = email.utils.parseaddr(message["From"])[1]
        messages.append({
            # Every subject is different, so Gmail would make each message a
            # conversation of its own.
            "id": f"{ACCOUNT}:{key}", "accountId": ACCOUNT, "gmailId": key, "threadId": f"{ACCOUNT}:t{key}",
            "fromHeader": message["From"], "toHeader": f"Test User <{ACCOUNT}>", "ccHeader": "", "bccHeader": "",
            "subject": message["Subject"],
            "date": email.utils.parsedate_to_datetime(message["Date"]).timestamp() - APPLE_EPOCH,
            "snippet": " ".join(plain.split())[:200], "bodyText": plain,
            "bodyHTML": html.get_content() if html else None,
            "messageIdHeader": message["Message-ID"], "referencesHeader": message["References"] or "",
            "labelIds": " ".join(labels), "isUnread": "UNREAD" in labels, "hasAttachment": bool(files),
            "senderAuth": True, "senderAuthDomain": address.split("@")[1], "senderBimiDomain": "",
            "listUnsubscribe": message["List-Unsubscribe"] or "", "listUnsubscribePost": "",
            "replyToHeader": "", "deliveredTo": "", "precedence": "", "isEncrypted": False, "isPGPMIME": False,
        })
        for index, part in enumerate(files):
            attachments.append({"messageId": f"{ACCOUNT}:{key}", "gmailAttachmentId": f"bench-file-{number}-{index}",
                                "filename": part.get_filename(), "mimeType": part.get_content_type(),
                                "size": len(part.get_content())})
    return {"messages": messages, "attachments": attachments}


def replace_once(path, old, new):
    text = path.read_text()
    if text.count(old) != 1:
        sys.exit(f"{path}: expected one {old!r}, found {text.count(old)}")
    path.write_text(text.replace(old, new))


def patch(tree, mail):
    tree = Path(tree)
    support = tree / "Sources/DreaMail/Support"
    shutil.copy(HERE / "BenchMailbox.swift", support)
    shutil.copy(mail, support / "bench-mailbox.json")
    seed = support / "DemoSeed.swift"
    replace_once(seed, "        guard isActive else { return false }\n",
                 "        guard isActive else { return false }\n        if BenchMailbox.isSeeded(db) { return true }\n")
    replace_once(seed, "var seedMessages = messages()", "var seedMessages = BenchMailbox.messages()")
    replace_once(seed, "attachments: attachments(for: msg)", "attachments: BenchMailbox.attachments(for: msg)")
    # Only what the mailbox has: no demo labels, no demo AI categories.
    replace_once(seed, "for label in labels(environment: ProcessInfo.processInfo.environment) {", "for label in [DemoLabel]() {")
    replace_once(seed, "for (threadId, category) in aiCategories {", "for (threadId, category) in [String: String]() {")
    # An identity of its own: the released app runs on the same machine, and
    # its container belongs to its signature.
    project = tree / "project.yml"
    text = project.read_text()
    text, count = re.subn(r"(PRODUCT_BUNDLE_IDENTIFIER: io\.github\.bateman\.DreaMail)$", r"\1.bench", text, flags=re.M)
    if count != 1:
        sys.exit(f"project.yml: {count} release bundle identifiers, expected 1")
    project.write_text(text)


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[1] not in ("json", "patch"):
        sys.exit(__doc__)
    if sys.argv[1] == "json":
        Path(sys.argv[3]).write_text(json.dumps(rows(sys.argv[2])))
    else:
        patch(sys.argv[2], sys.argv[3])
