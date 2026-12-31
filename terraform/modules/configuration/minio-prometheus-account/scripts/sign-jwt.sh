#!/usr/bin/env bash
set -euo pipefail

# Compute HS512 in-process from stdin JSON to keep the secret out of argv.
exec python3 -c '
import base64, hashlib, hmac, json, sys

payload = json.load(sys.stdin)
secret = payload["secret"].encode("utf-8")
signing_input = payload["signing_input"].encode("utf-8")
digest = hmac.new(secret, signing_input, hashlib.sha512).digest()
signature = base64.urlsafe_b64encode(digest).rstrip(b"=").decode("ascii")
json.dump({"signature": signature}, sys.stdout)
'
