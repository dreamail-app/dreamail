#!/bin/bash
# The IMAP server of the mail client comparison: GreenMail, a test server,
# filled over IMAP with the messages, flags and dates of the Maildir.
# 127.0.0.1 only, one made-up account. Not Dovecot, which Flectar used: its
# source does not link on macOS 27, and CI may not `brew install`, which
# cannot pin a version.
#   greenmail.sh MAILDIR DIR    ports $IMAP_PORT (1143) and, with TLS, $IMAPS_PORT (1993)
set -euo pipefail
maildir=$1 dir=$2
VERSION=2.1.8
SHA256=332bfed79603101308927a951c4b56e89798edf614ed354a927ac9099e8ab4e4
mkdir -p "$dir"
openssl req -x509 -newkey rsa:2048 -nodes -days 30 -subj "/CN=localhost" -addext "subjectAltName=DNS:localhost,IP:127.0.0.1" \
    -keyout "$dir/key.pem" -out "$dir/cert.pem" 2> /dev/null
[[ -f "$dir/greenmail.jar" ]] || curl --fail --silent --show-error --location --retry 5 --retry-all-errors --max-time 120 --proto '=https' --proto-redir '=https' \
    -o "$dir/greenmail.jar" "https://repo1.maven.org/maven2/com/icegreen/greenmail-standalone/$VERSION/greenmail-standalone-$VERSION.jar"
echo "$SHA256  $dir/greenmail.jar" | shasum -a 256 -c -
openssl pkcs12 -export -in "$dir/cert.pem" -inkey "$dir/key.pem" -name localhost -passout pass:changeit -out "$dir/greenmail.p12"
nohup java -Dgreenmail.imap.hostname=127.0.0.1 -Dgreenmail.imap.port="${IMAP_PORT:-1143}" \
    -Dgreenmail.imaps.hostname=127.0.0.1 -Dgreenmail.imaps.port="${IMAPS_PORT:-1993}" \
    -Dgreenmail.tls.keystore.file="$dir/greenmail.p12" -Dgreenmail.tls.keystore.password=changeit \
    -Dgreenmail.users=testuser:bench@bench.test -Dgreenmail.users.login=email \
    -jar "$dir/greenmail.jar" > "$dir/greenmail.log" 2>&1 &
sleep 5
python3 - "$maildir" "${IMAP_PORT:-1143}" <<'PY'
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
PY
