"""Sign the FogHub linux-x64 feed with OpenSSL 3 and the release environment key."""
import base64
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile


def sign(version, image, public_key):
    channel = "linux-x64"
    package = "FoghubCloudPlay"
    if not re.fullmatch(r"(0|[1-9][0-9]*)(\.(0|[1-9][0-9]*)){2}", version):
        raise ValueError("Expected a stable version X.Y.Z")
    if image.name != f"{package}-{version}-{channel}.AppImage":
        raise ValueError("AppImage filename does not match release version")
    digest = hashlib.sha256()
    with image.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    asset = dict(PackageId=package, Version=version, FileName=image.name, Type="Full",
                 SHA256=digest.hexdigest(), Size=image.stat().st_size)
    feed = json.dumps({"Assets": [asset]}, separators=(",", ":")).encode()
    with tempfile.TemporaryDirectory() as work:
        message = Path(work, "message")
        message.write_bytes(channel.encode() + b"\n" + feed)
        key = Path(work, "private.pem")
        key.write_text(os.environ.pop("PRIVATE_KEY"), encoding="ascii")
        command = ["openssl", "pkeyutl", "-rawin", "-in", str(message)]
        signature = subprocess.check_output(command + ["-sign", "-inkey", str(key)])
        sigfile = Path(work, "signature")
        sigfile.write_bytes(signature)
        subprocess.run(command + ["-verify", "-pubin", "-inkey", str(public_key),
                                  "-sigfile", str(sigfile)], check=True)
        if len(signature) != 64:
            raise ValueError("Expected an Ed25519 signature")
    envelope = {k: base64.b64encode(v).decode("ascii") for k, v in
                (("feed", feed), ("signature", signature))}
    image.with_name(f"signed-{channel}.json").write_text(json.dumps(envelope), encoding="ascii")


if __name__ == "__main__":
    sign(sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3]))
