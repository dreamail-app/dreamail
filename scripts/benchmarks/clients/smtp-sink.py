#!/usr/bin/env python3
"""An SMTP server that accepts any login and drops the mail: some clients test
their outgoing server before they add an account. 127.0.0.1 only.

  smtp-sink.py CERT.pem KEY.pem PLAIN_PORT TLS_PORT
"""
import socketserver
import ssl
import sys
import threading

cert, key, plain, tls = sys.argv[1], sys.argv[2], int(sys.argv[3]), int(sys.argv[4])
context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
context.load_cert_chain(cert, key)


class Session(socketserver.StreamRequestHandler):
    def say(self, *lines):
        for line in lines:
            self.wfile.write(line.encode() + b"\r\n")
        self.wfile.flush()

    def handle(self):
        if self.server.server_address[1] == tls:
            self.wrap()
        self.say("220 localhost ESMTP")
        while line := self.rfile.readline():
            verb = line.decode("latin-1").strip().upper()
            if verb.startswith("EHLO"):
                self.say("250-localhost", *([] if isinstance(self.connection, ssl.SSLSocket) else ["250-STARTTLS"]),
                         "250-AUTH PLAIN LOGIN", "250 8BITMIME")
            elif verb == "STARTTLS":
                self.say("220 go ahead")
                self.wrap()
            elif verb.startswith("AUTH LOGIN"):
                self.say("334 VXNlcm5hbWU6")
                self.rfile.readline()
                self.say("334 UGFzc3dvcmQ6")
                self.rfile.readline()
                self.say("235 2.7.0 ok")
            elif verb.startswith("AUTH"):
                if verb == "AUTH PLAIN":
                    self.say("334 ")
                    self.rfile.readline()
                self.say("235 2.7.0 ok")
            elif verb == "DATA":
                self.say("354 go ahead")
                while self.rfile.readline() not in (b".\r\n", b""):
                    pass
                self.say("250 dropped")
            elif verb == "QUIT":
                self.say("221 bye")
                return
            else:
                self.say("250 ok")

    def wrap(self):
        self.connection = context.wrap_socket(self.connection, server_side=True)
        self.rfile, self.wfile = self.connection.makefile("rb"), self.connection.makefile("wb")


class Server(socketserver.ThreadingTCPServer):
    allow_reuse_address = daemon_threads = True

    def handle_error(self, request, client_address):
        print("dropped:", sys.exc_info()[1], file=sys.stderr)


threading.Thread(target=Server(("127.0.0.1", plain), Session).serve_forever).start()
Server(("127.0.0.1", tls), Session).serve_forever()
