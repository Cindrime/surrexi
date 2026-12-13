"""Installare nel template privato. La chiave pubblica SSH arriva da Thunder alla creazione."""
import base64
import glob
import json
import os
import subprocess
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from cryptography.hazmat.primitives.serialization import load_ssh_public_key
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey
from cryptography.exceptions import InvalidSignature

STATE = Path("/var/lib/surrexi/runtime.json")


def autorizzata(payload, signature):
    for path in glob.glob("/home/*/.ssh/authorized_keys") + glob.glob("/root/.ssh/authorized_keys"):
        for line in Path(path).read_bytes().splitlines():
            if not line.startswith(b"ssh-ed25519 "):
                continue
            try:
                key = load_ssh_public_key(line)
                if isinstance(key, Ed25519PublicKey):
                    key.verify(signature, payload)
                    return True
            except (ValueError, InvalidSignature):
                continue
    return False


class Init(BaseHTTPRequestHandler):
    def do_POST(self):
        try:
            size = int(self.headers.get("Content-Length", "0"))
            if self.path != "/configura" or not 1 <= size <= 8192:
                return self.send_error(400)
            raw = self.rfile.read(size)
            signature = base64.b64decode(self.headers.get("X-Firma", ""), validate=True)
            if not autorizzata(raw, signature):
                return self.send_error(403)
            config = json.loads(raw)
            keys = {"AFFINITY_TOKEN", "SURREXI2_TOKEN", "SURREXI_THUNDER_PATH"}
            if set(config) != keys or not all(isinstance(v, str) and v for v in config.values()):
                return self.send_error(400)
            temp = STATE.with_suffix(".tmp")
            temp.write_bytes(raw)
            temp.replace(STATE)
            self.send_response(204)
            self.end_headers()
        except (ValueError, OSError):
            self.send_error(400)


if __name__ == "__main__":
    os.umask(0o077)
    STATE.parent.mkdir(parents=True, exist_ok=True)
    if not STATE.exists():
        with HTTPServer(("0.0.0.0", 8111), Init) as server:
            while not STATE.exists():
                server.handle_request()
    env = {**os.environ, **json.loads(STATE.read_text())}
    path = "/var/lib/surrexi/avvio.sh"
    subprocess.run(["curl", "-fsSL", "--retry", "5", "https://aehtra.cindrime.eu/bootstrap-duale/v1/avvio.sh", "-o", path], check=True)
    os.execvpe("bash", ["bash", path], env)
