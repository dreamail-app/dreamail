#!/usr/bin/env python3
"""Puts the Maildir on the local test server, with its flags and dates.

  fill_imap.py MAILDIR PORT
"""
import imaplib
import sys
from pathlib import Path

box = imaplib.IMAP4("127.0.0.1", int(sys.argv[2]))
box.login("testuser@bench.test", "bench")
for folder, name in (("", "INBOX"), (".Archive", "Archive"), (".Sent", "Sent"), (".Drafts", "Drafts"), (".Trash", "Trash"), (".Junk", "Junk")):
    if folder:
        box.create(name)
        box.subscribe(name)
    for path in sorted((Path(sys.argv[1]) / folder / "cur").glob("*")):
        letters = path.name.rsplit(",", 1)[-1]
        flags = " ".join(flag for letter, flag in (("S", "\\Seen"), ("F", "\\Flagged")) if letter in letters)
        status, answer = box.append(name, f"({flags})" if flags else None, imaplib.Time2Internaldate(path.stat().st_mtime),
                                    path.read_bytes().replace(b"\r\n", b"\n").replace(b"\n", b"\r\n"))
        if status != "OK":
            sys.exit(f"{path}: {answer}")
box.logout()
