#!/usr/bin/env python3
"""Sends a signed macOS app (as a .zip) or disk image (.dmg) to Apple's notary service and waits
for the verdict.

  scripts/mac-notarize.py dist/Wolkenfunk-X.Y.Z-universal.dmg

Runs on the release machine (Linux), so the App Store Connect API key never has to be on the
Mac build host. Afterwards the ticket is attached on the Mac, which needs no login:
`xcrun stapler staple` on the .app or the .dmg (scripts/release-mac.sh does both).

The API key comes from the environment, or from the file named in WOLKENFUNK_ASC_ENV
(KEY=value lines), never from the repository:

  ASC_KEY_ID       key id of an App Store Connect API team key
  ASC_ISSUER_ID    issuer id of the team
  ASC_KEY_FILE     path of the .p8 file (relative paths count from the env file's folder)

Needs Python with PyJWT and cryptography. Exit code 0 only when Apple accepted the file. On a
refusal Apple's log (the list of issues) is printed.
"""
import hashlib
import hmac
import http.client
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

import jwt  # PyJWT, with cryptography for ES256

API = "https://appstoreconnect.apple.com/notary/v2/submissions"
REGION = "us-west-2"  # where the notary service keeps its upload bucket
WAIT_SECONDS = 45 * 60
POLL_SECONDS = 20


def config():
    values = {}
    env_file = os.environ.get("WOLKENFUNK_ASC_ENV")
    if env_file:
        with open(env_file, encoding="utf-8") as f:
            for line in f:
                line = line.strip()
                if line and not line.startswith("#") and "=" in line:
                    key, value = line.split("=", 1)
                    values[key.strip()] = value.strip().strip("'\"")
    for key in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_KEY_FILE"):
        if os.environ.get(key):
            values[key] = os.environ[key]
        if not values.get(key):
            sys.exit(f"{key} is not set (environment or WOLKENFUNK_ASC_ENV)")
    if env_file and not os.path.isabs(values["ASC_KEY_FILE"]):
        values["ASC_KEY_FILE"] = os.path.join(os.path.dirname(os.path.abspath(env_file)), values["ASC_KEY_FILE"])
    return values


def token(conf):
    now = int(time.time())
    with open(conf["ASC_KEY_FILE"], encoding="utf-8") as f:
        key = f.read()
    claims = {"iss": conf["ASC_ISSUER_ID"], "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"}
    return jwt.encode(claims, key, algorithm="ES256", headers={"kid": conf["ASC_KEY_ID"]})


def call(conf, method, url, body=None):
    data = json.dumps(body).encode() if body is not None else None
    request = urllib.request.Request(url, data=data, method=method)
    request.add_header("Authorization", "Bearer " + token(conf))
    if data is not None:
        request.add_header("Content-Type", "application/json")
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        sys.exit(f"notary service: HTTP {error.code} on {method} {url.rsplit('/', 1)[-1]}: {error.read()[:400]!r}")


def sha256(path):
    digest = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def upload(path, digest, ticket):
    """One PUT into the bucket Apple named, signed with the temporary keys of the submission
    (AWS Signature Version 4). The file is streamed, not read into memory."""
    host = f"{ticket['bucket']}.s3.{REGION}.amazonaws.com"
    uri = "/" + urllib.parse.quote(ticket["object"], safe="/-_.~")
    now = time.gmtime()
    stamp, day = time.strftime("%Y%m%dT%H%M%SZ", now), time.strftime("%Y%m%d", now)
    headers = {
        "host": host,
        "x-amz-content-sha256": digest,
        "x-amz-date": stamp,
        "x-amz-security-token": ticket["awsSessionToken"],
    }
    names = ";".join(sorted(headers))
    request = "\n".join(["PUT", uri, "", "".join(f"{k}:{headers[k]}\n" for k in sorted(headers)), names, digest])
    scope = f"{day}/{REGION}/s3/aws4_request"
    to_sign = "\n".join(["AWS4-HMAC-SHA256", stamp, scope, hashlib.sha256(request.encode()).hexdigest()])
    key = ("AWS4" + ticket["awsSecretAccessKey"]).encode()
    for part in (day, REGION, "s3", "aws4_request"):
        key = hmac.new(key, part.encode(), hashlib.sha256).digest()
    signature = hmac.new(key, to_sign.encode(), hashlib.sha256).hexdigest()
    del headers["host"]  # http.client sends it itself
    headers["Authorization"] = (
        f"AWS4-HMAC-SHA256 Credential={ticket['awsAccessKeyId']}/{scope}, SignedHeaders={names}, Signature={signature}"
    )
    headers["Content-Length"] = str(os.path.getsize(path))
    connection = http.client.HTTPSConnection(host, timeout=300)
    try:
        with open(path, "rb") as f:
            connection.request("PUT", uri, body=f, headers=headers)
            response = connection.getresponse()
            body = response.read()
    finally:
        connection.close()
    if response.status != 200:
        # S3 answers with its view of the request. The access key in it is temporary, but no log needs it.
        text = re.sub(r"<AWSAccessKeyId>.*?</AWSAccessKeyId>", "", body.decode(errors="replace"))
        sys.exit(f"upload failed (HTTP {response.status}): {text[:600]}")


def print_log(conf, submission):
    log = call(conf, "GET", f"{API}/{submission}/logs")
    url = log.get("data", {}).get("attributes", {}).get("developerLogUrl")
    if not url:
        return
    with urllib.request.urlopen(url, timeout=60) as response:
        report = json.load(response)
    print(f"Apple's log: status {report.get('status')}, {report.get('statusSummary')}")
    for issue in report.get("issues") or []:
        print(f"  {issue.get('severity')}: {issue.get('path')}: {issue.get('message')}")


def main():
    if len(sys.argv) != 2:
        sys.exit("usage: mac-notarize.py FILE.dmg|FILE.zip")
    path = sys.argv[1]
    name = os.path.basename(path)
    conf = config()

    digest = sha256(path)
    created = call(conf, "POST", API, {"submissionName": name, "sha256": digest, "notifications": []})
    submission = created["data"]["id"]
    print(f"{name}: submission {submission}, uploading {os.path.getsize(path) // (1 << 20)} MB")
    upload(path, digest, created["data"]["attributes"])

    deadline = time.time() + WAIT_SECONDS
    status = "In Progress"
    while time.time() < deadline:
        time.sleep(POLL_SECONDS)
        status = call(conf, "GET", f"{API}/{submission}")["data"]["attributes"]["status"]
        if status != "In Progress":
            break
    print(f"{name}: {status}")
    if status == "In Progress":
        sys.exit(f"no verdict after {WAIT_SECONDS // 60} minutes; ask again later for submission {submission}")
    if status != "Accepted":
        print_log(conf, submission)
        sys.exit(1)
    print_log(conf, submission)


if __name__ == "__main__":
    main()
