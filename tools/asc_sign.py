#!/usr/bin/env python3
"""سطحي — توقيع مؤقت للرفع إلى TestFlight عبر App Store Connect API.
setup: ينشئ شهادة توزيع وملف تعريف مؤقتين ويثبّتهما على جهاز البناء.
cleanup: يحذفهما بعد الرفع حتى لا تتراكم الشهادات في الحساب."""
import base64, json, os, subprocess, sys, time
import jwt, requests

KEY_ID, ISSUER = os.environ["KEY_ID"], os.environ["ISSUER"]
P8 = os.path.expanduser(f"~/.appstoreconnect/private_keys/AuthKey_{KEY_ID}.p8")
BUNDLE = "com.abualathari.sathi"
TMP = os.environ.get("RUNNER_TEMP", "/tmp")
STATE = os.path.join(TMP, "asc_state.json")
API = "https://api.appstoreconnect.apple.com/v1"


def token():
    now = int(time.time())
    return jwt.encode({"iss": ISSUER, "iat": now, "exp": now + 900, "aud": "appstoreconnect-v1"},
                      open(P8).read(), algorithm="ES256", headers={"kid": KEY_ID})


def call(method, path, body=None, ok=(200, 201, 204)):
    r = requests.request(method, API + path, json=body, timeout=60,
                         headers={"Authorization": "Bearer " + token()})
    if r.status_code not in ok:
        detail = "; ".join(e.get("detail", e.get("title", "")) for e in r.json().get("errors", [])) if r.text else ""
        print(f"::error::App Store Connect {method} {path.split('?')[0]} -> {r.status_code}: {detail[:300]}")
        sys.exit(1)
    return r.json() if r.text else {}


def sh(*cmd):
    subprocess.run(cmd, check=True)


def setup():
    key, csr = os.path.join(TMP, "dist.key"), os.path.join(TMP, "dist.csr")
    sh("/usr/bin/openssl", "genrsa", "-out", key, "2048")
    sh("/usr/bin/openssl", "req", "-new", "-key", key, "-out", csr, "-subj", "/CN=Sathi CI/C=US")
    state = {}
    cert = call("POST", "/certificates", {"data": {"type": "certificates", "attributes": {
        "certificateType": "DISTRIBUTION", "csrContent": open(csr).read()}}})["data"]
    state["cert"] = cert["id"]
    json.dump(state, open(STATE, "w"))

    bundles = call("GET", f"/bundleIds?filter[identifier]={BUNDLE}&limit=50")["data"]
    bundle_id = next(b["id"] for b in bundles if b["attributes"]["identifier"] == BUNDLE)
    name = f"Sathi App Store {int(time.time())}"
    prof = call("POST", "/profiles", {"data": {"type": "profiles",
        "attributes": {"name": name, "profileType": "IOS_APP_STORE"},
        "relationships": {"bundleId": {"data": {"type": "bundleIds", "id": bundle_id}},
                          "certificates": {"data": [{"type": "certificates", "id": cert["id"]}]}}}})["data"]
    state["profile"] = prof["id"]
    json.dump(state, open(STATE, "w"))

    # الشهادة والمفتاح في سلسلة مفاتيح مؤقتة
    cer, pem, p12 = (os.path.join(TMP, n) for n in ("dist.cer", "dist.pem", "dist.p12"))
    open(cer, "wb").write(base64.b64decode(cert["attributes"]["certificateContent"]))
    sh("/usr/bin/openssl", "x509", "-inform", "der", "-in", cer, "-out", pem)
    sh("/usr/bin/openssl", "pkcs12", "-export", "-inkey", key, "-in", pem, "-out", p12, "-passout", "pass:ci")
    kc = os.path.join(TMP, "build.keychain-db")
    sh("security", "create-keychain", "-p", "ci", kc)
    sh("security", "set-keychain-settings", "-lut", "3600", kc)
    sh("security", "unlock-keychain", "-p", "ci", kc)
    sh("security", "import", p12, "-k", kc, "-P", "ci", "-T", "/usr/bin/codesign", "-T", "/usr/bin/security")
    sh("security", "set-key-partition-list", "-S", "apple-tool:,apple:", "-s", "-k", "ci", kc)
    login = os.path.expanduser("~/Library/Keychains/login.keychain-db")
    sh("security", "list-keychains", "-d", "user", "-s", kc, login)

    data = base64.b64decode(prof["attributes"]["profileContent"])
    for d in ("~/Library/MobileDevice/Provisioning Profiles", "~/Library/Developer/Xcode/UserData/Provisioning Profiles"):
        d = os.path.expanduser(d)
        os.makedirs(d, exist_ok=True)
        open(os.path.join(d, prof["attributes"]["uuid"] + ".mobileprovision"), "wb").write(data)
    with open(os.environ["GITHUB_ENV"], "a") as f:
        f.write(f"PROFILE_NAME={name}\n")
    print("signing ready:", name)


def cleanup():
    if not os.path.exists(STATE):
        return
    state = json.load(open(STATE))
    if "profile" in state:
        call("DELETE", "/profiles/" + state["profile"], ok=(200, 204, 404))
    if "cert" in state:
        call("DELETE", "/certificates/" + state["cert"], ok=(200, 204, 404))
    print("temporary signing removed")


{"setup": setup, "cleanup": cleanup}[sys.argv[1]]()
