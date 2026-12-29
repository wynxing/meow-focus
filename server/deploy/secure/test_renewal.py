"""Synthetic Linux certificate rotation; no system services or trust store edits."""
import http.server
import json
import os
import pathlib
import shutil
import ssl
import subprocess
import tempfile
import threading
import unittest


class RenewalFixture(unittest.TestCase):
    def test_rotation_is_targeted_and_checks_trust(self):
        with tempfile.TemporaryDirectory(prefix="meow-cert-fixture-") as directory:
            d = pathlib.Path(directory)
            ca_dir = d / "ca"
            ca_dir.mkdir()
            marker = d / "rotated"
            count = d / "restarts"
            tools = d / "bin"
            tools.mkdir()

            def openssl(*args):
                subprocess.run(["openssl", *map(str, args)], cwd=d, check=True,
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

            openssl("req", "-x509", "-newkey", "rsa:2048", "-nodes",
                    "-subj", "/CN=Meow isolated synthetic CA", "-days", "2",
                    "-keyout", "ca.key", "-out", ca_dir / "ca.crt")
            openssl("rehash", ca_dir)

            def cert(name, address, serial):
                ext = d / (name + ".ext")
                ext.write_text("subjectAltName=IP:" + address + "\nextendedKeyUsage=serverAuth\n")
                openssl("req", "-new", "-newkey", "rsa:2048", "-nodes",
                        "-subj", "/CN=Meow synthetic fixture", "-keyout", name + ".key",
                        "-out", name + ".csr")
                openssl("x509", "-req", "-in", name + ".csr", "-CA", ca_dir / "ca.crt",
                        "-CAkey", "ca.key", "-set_serial", str(serial),
                        "-days", "1", "-extfile", ext, "-out", name + ".crt")

            for name, address, serial in [("old", "127.0.0.1", 1),
                                           ("new", "127.0.0.1", 2),
                                           ("bad", "127.0.0.2", 3)]:
                cert(name, address, serial)

            class Handler(http.server.BaseHTTPRequestHandler):
                def do_GET(self):
                    body = json.dumps({"status": "ok", "auth_mode": "account",
                                       "server_id": "fixture-renewal-instance"}).encode()
                    self.send_response(200)
                    self.send_header("Content-Length", str(len(body)))
                    self.end_headers()
                    self.wfile.write(body)
                def log_message(self, *_):
                    pass

            class TLSFixture(http.server.ThreadingHTTPServer):
                def get_request(self):
                    sock, addr = super().get_request()
                    ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
                    name = "new" if marker.exists() else "old"
                    ctx.load_cert_chain(d / (name + ".crt"), d / (name + ".key"))
                    try:
                        return ctx.wrap_socket(sock, server_side=True), addr
                    except (OSError, ssl.SSLError):
                        sock.close()
                        raise OSError("synthetic TLS observation ended")

            # Only systemctl is mocked; both TLS handshakes and curl verification
            # are real against the isolated synthetic trust root.
            systemctl = tools / "systemctl"
            systemctl.write_text("""#!/bin/sh
set -eu
case "$1" in
  is-active) [ "$3" = meow-focus-secure.service ] && [ "${FIXTURE_ACTIVE:-yes}" = yes ];;
  restart) [ "$2" = meow-focus-secure.service ]; echo restart >> "$FIXTURE_RESTARTS"; touch "$FIXTURE_MARKER";;
  *) exit 99;;
esac
""")
            systemctl.chmod(0o700)

            source_cert, source_key = d / "source.crt", d / "source.key"
            script = pathlib.Path(__file__).with_name("check-renewed-cert").read_text()
            # Keep production paths constant, substitute only isolated fixture
            # paths/CA for the test process (never update /etc/ssl/certs).
            script = script.replace("/etc/meow-focus-secure/tls/fullchain.pem", str(source_cert))
            script = script.replace("/etc/meow-focus-secure/tls/privkey.pem", str(source_key))
            script = script.replace("/etc/ssl/certs", str(ca_dir))
            script = script.replace("--noproxy '*'", "--capath " + str(ca_dir) + " --noproxy '*'")
            executable = d / "check-fixture"
            executable.write_text(script)
            executable.chmod(0o700)

            with TLSFixture(("127.0.0.1", 0), Handler) as server:
                thread = threading.Thread(target=server.serve_forever, daemon=True)
                thread.start()
                try:
                    env = dict(os.environ, PATH=str(tools) + ":" + os.environ["PATH"],
                               MEOW_TLS_VERIFY_IP="127.0.0.1",
                               MEOW_TLS_CHECK_PORT=str(server.server_port),
                               MEOW_TLS_EXPECTED_SERVER_ID="fixture-renewal-instance",
                               FIXTURE_RESTARTS=str(count), FIXTURE_MARKER=str(marker))
                    def source(name, key=None):
                        shutil.copyfile(d / (name + ".crt"), source_cert)
                        shutil.copyfile(d / ((key or name) + ".key"), source_key)
                    def run(active="yes"):
                        return subprocess.run([str(executable)], env=dict(env, FIXTURE_ACTIVE=active),
                                              capture_output=True, timeout=30)
                    source("old")
                    self.assertEqual(run().returncode, 0)
                    self.assertFalse(count.exists())
                    source("bad")
                    self.assertNotEqual(run().returncode, 0)
                    self.assertFalse(count.exists())
                    source("new", "old")
                    self.assertNotEqual(run().returncode, 0)
                    self.assertFalse(count.exists())
                    source("new")
                    self.assertEqual(run("no").returncode, 0)
                    self.assertFalse(count.exists())
                    result = run()
                    self.assertEqual(result.returncode, 0, result.stderr.decode())
                    self.assertIn(b"TLS renewal verified", result.stdout)
                    self.assertEqual(count.read_text().splitlines(), ["restart"])
                    self.assertEqual(run().returncode, 0)
                    self.assertEqual(count.read_text().splitlines(), ["restart"])
                finally:
                    server.shutdown()
                    thread.join(timeout=5)


if __name__ == "__main__":
    unittest.main()
