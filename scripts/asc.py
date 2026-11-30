#!/usr/bin/env python3
"""The App Store Connect API calls this repository needs, without a dependency on anything but openssl.

`scripts/release-testflight.sh` uploads a build; this answers what happened to it afterwards, and issues the
certificate and the profile the accountless upload route signs with (docs/RELEASE.md §2).

Usage:
    python3 scripts/asc.py builds [bundle-id]           # processing state of the recent builds
    python3 scripts/asc.py certificates                 # what the team holds
    python3 scripts/asc.py certificate <out>            # issue a DISTRIBUTION certificate for a new CSR
    python3 scripts/asc.py profile <bundle-id> <name> <out>   # issue a TVOS_APP_STORE profile and install it

Environment (never in the repository):
    APPLE_API_KEY_ID   key id of the App Store Connect API key
    APPLE_API_ISSUER   issuer id of the team
    APPLE_P8_PATH      the key file; defaults to ~/private_keys/AuthKey_<key id>.p8
"""

import base64
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

API = "https://api.appstoreconnect.apple.com"


def b64url(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode()


def der_to_raw(der: bytes) -> bytes:
    """ES256 signatures leave openssl as DER SEQUENCE(r, s); a JWT wants r||s, 32 bytes each."""

    def read_tlv(buf, i):
        length = buf[i + 1]
        i += 2
        if length & 0x80:
            width = length & 0x7F
            length = int.from_bytes(buf[i : i + width], "big")
            i += width
        return buf[i : i + length], i + length

    sequence, _ = read_tlv(der, 0)
    r, i = read_tlv(sequence, 0)
    s, _ = read_tlv(sequence, i)

    def fixed(value: bytes) -> bytes:
        # DER writes a leading 0x00 when the high bit is set; the raw form is exactly 32 bytes, so the padding
        # is stripped before the value is padded back to width.
        return value.lstrip(b"\0").rjust(32, b"\0")

    return fixed(r) + fixed(s)


def key_path() -> str:
    explicit = os.environ.get("APPLE_P8_PATH")
    if explicit:
        return explicit
    key_id = os.environ["APPLE_API_KEY_ID"]
    return os.path.expanduser("~/private_keys/AuthKey_%s.p8" % key_id)


def token() -> str:
    header = {"alg": "ES256", "kid": os.environ["APPLE_API_KEY_ID"], "typ": "JWT"}
    now = int(time.time())
    claims = {
        "iss": os.environ["APPLE_API_ISSUER"],
        "iat": now,
        "exp": now + 900,
        "aud": "appstoreconnect-v1",
    }
    signing_input = b64url(json.dumps(header).encode()) + "." + b64url(json.dumps(claims).encode())
    with tempfile.TemporaryDirectory() as tmp:
        source = os.path.join(tmp, "in")
        signature = os.path.join(tmp, "sig")
        with open(source, "wb") as handle:
            handle.write(signing_input.encode())
        subprocess.run(
            ["openssl", "dgst", "-sha256", "-sign", key_path(), "-out", signature, source],
            check=True,
        )
        der = open(signature, "rb").read()
    return signing_input + "." + b64url(der_to_raw(der))


def call(method: str, path: str, body=None):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(
        API + path,
        data=data,
        method=method,
        headers={"Authorization": "Bearer " + token(), "Content-Type": "application/json"},
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return response.status, json.loads(response.read().decode())
    except urllib.error.HTTPError as error:
        return error.code, json.loads(error.read().decode())


def require_ok(status: int, payload, what: str):
    if status not in (200, 201):
        print(what, "failed:", status, json.dumps(payload)[:800], file=sys.stderr)
        sys.exit(1)


def write_secret_file(path: str, data: bytes):
    handle = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    os.write(handle, data)
    os.close(handle)


def bundle_id(bundle_identifier: str) -> str:
    status, payload = call("GET", "/v1/bundleIds?filter[identifier]=" + bundle_identifier + "&limit=5")
    require_ok(status, payload, "bundle id lookup")
    if not payload.get("data"):
        print("no bundle id resource for", bundle_identifier, file=sys.stderr)
        sys.exit(1)
    return payload["data"][0]["id"]


def distribution_certificate() -> str:
    status, payload = call("GET", "/v1/certificates?limit=50")
    require_ok(status, payload, "certificate list")
    distribution = [
        item for item in payload["data"] if item["attributes"].get("certificateType") == "DISTRIBUTION"
    ]
    if not distribution:
        print("the team holds no distribution certificate", file=sys.stderr)
        sys.exit(1)
    return distribution[0]["id"]


def show_builds(bundle_identifier: str):
    status, payload = call("GET", "/v1/apps?filter[bundleId]=" + bundle_identifier + "&limit=5")
    require_ok(status, payload, "app lookup")
    if not payload.get("data"):
        print("no app record for", bundle_identifier, file=sys.stderr)
        sys.exit(1)
    for app in payload["data"]:
        attributes = app["attributes"]
        print("app", app["id"], attributes.get("name"), attributes.get("bundleId"))
        status, builds = call("GET", "/v1/builds?filter[app]=" + app["id"] + "&limit=10&sort=-uploadedDate")
        require_ok(status, builds, "build list")
        if not builds.get("data"):
            print("  no builds yet")
        for build in builds.get("data", []):
            fields = build["attributes"]
            print(
                "  build %s | %s | expired: %s | uploaded %s"
                % (
                    fields.get("version"),
                    fields.get("processingState"),
                    fields.get("expired"),
                    fields.get("uploadedDate"),
                )
            )


def main():
    action = sys.argv[1] if len(sys.argv) > 1 else "builds"
    if action == "builds":
        show_builds(sys.argv[2] if len(sys.argv) > 2 else "tv.anitv.client")
    elif action == "certificates":
        status, payload = call("GET", "/v1/certificates?limit=50")
        require_ok(status, payload, "certificate list")
        for item in payload.get("data", []):
            fields = item["attributes"]
            print(item["id"], fields.get("certificateType"), "|", fields.get("displayName"), "|", fields.get("expirationDate"))
    elif action == "certificate":
        out = sys.argv[2]
        with tempfile.TemporaryDirectory() as tmp:
            key = os.path.join(tmp, "key.pem")
            csr = os.path.join(tmp, "csr.pem")
            subprocess.run(
                [
                    "openssl", "req", "-new", "-newkey", "rsa:2048", "-nodes",
                    "-keyout", key, "-subj", "/CN=AniTV Distribution", "-out", csr,
                ],
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            status, payload = call(
                "POST",
                "/v1/certificates",
                {
                    "data": {
                        "type": "certificates",
                        "attributes": {
                            "certificateType": "DISTRIBUTION",
                            "csrContent": open(csr).read(),
                        },
                    }
                },
            )
            require_ok(status, payload, "certificate issue")
            # The private key belongs with the certificate: the client cannot sign without it, and it exists
            # only in this temporary directory, so it is written next to the certificate under the same name.
            write_secret_file(out, base64.b64decode(payload["data"]["attributes"]["certificateContent"]))
            os.replace(key, out + ".key")
            os.chmod(out + ".key", 0o600)
            print("certificate", payload["data"]["id"], "written to", out, "(key:", out + ".key)")
    elif action == "profile":
        bundle_identifier, name, out = sys.argv[2], sys.argv[3], sys.argv[4]
        status, payload = call(
            "POST",
            "/v1/profiles",
            {
                "data": {
                    "type": "profiles",
                    "attributes": {"name": name, "profileType": "TVOS_APP_STORE"},
                    "relationships": {
                        "bundleId": {
                            "data": {"type": "bundleIds", "id": bundle_id(bundle_identifier)}
                        },
                        "certificates": {
                            "data": [
                                {"type": "certificates", "id": distribution_certificate()}
                            ]
                        },
                    },
                }
            },
        )
        if status in (400, 409):
            print(
                "Apple refused the profile (it may already exist under this name):",
                json.dumps(payload)[:600],
                file=sys.stderr,
            )
            sys.exit(1)
        require_ok(status, payload, "profile issue")
        write_secret_file(out, base64.b64decode(payload["data"]["attributes"]["profileContent"]))
        print("profile", name, "written to", out)
    else:
        print(__doc__)
        sys.exit(2)


if __name__ == "__main__":
    main()
