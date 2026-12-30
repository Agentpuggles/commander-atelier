"""Sign a compact update record. Private key material stays outside the worktree."""
import base64
import hashlib
import json
from pathlib import Path
import subprocess
import sys

key, image, version, notes, output = sys.argv[1:]
image = Path(image)
digest = hashlib.sha256()
with image.open("rb") as stream:
    for block in iter(lambda: stream.read(1024 * 1024), b""):
        digest.update(block)
payload = json.dumps(dict(version=version, size=image.stat().st_size,
                          notes=Path(notes).read_text().strip()[:680],
                          sha256=digest.hexdigest()), separators=(",", ":"))
sig = subprocess.run(["openssl", "dgst", "-sha256", "-sign", key],
                     input=payload.encode(), capture_output=True, check=True).stdout
Path(output).write_text(json.dumps(dict(payload=payload, signature=base64.b64encode(sig).decode())))
