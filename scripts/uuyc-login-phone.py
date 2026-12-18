#!/usr/bin/env python3
"""UU Remote login by phone number (SMS code).

The official desktop host has no phone/OTP endpoint, so this helper calls the
same REST API as the mobile app:

  POST /api/v1/security/mobile/code  {"country_code","mobile","type":"login"}
  POST /api/v1/login/by_mobile       {"country_code","mobile","code"}

Every request is signed like the official client:
  x-param-sign = hex(HMAC-SHA256(key, METHOD + path + sorted("k=v" & joined
                 x-param-* headers) + raw JSON body))

Usage:
  uuyc-login-phone send  --country-code 62 --mobile 81234567890
  printf '%s\n' 123456 | uuyc-login-phone login --country-code 62 --mobile 81234567890 --code-stdin

Exit code 0 on success. Errors go to stderr.
"""

import argparse
import base64
import hashlib
import hmac
import json
import os
import sys
import time
import urllib.error
import urllib.request

DEFAULT_BASE = "https://api.nrd.nie.163.com"
# Alternate endpoints are for local development only. Production ignores an
# inherited UU_BASE_URL unless the caller explicitly opts into test mode.
TEST_ENDPOINTS = os.environ.get("UUYC_ALLOW_TEST_ENDPOINT") == "1"
BASE = (os.environ.get("UU_BASE_URL", DEFAULT_BASE) if TEST_ENDPOINTS else DEFAULT_BASE).rstrip("/")
# Built into the official client; UU_SIGN_KEY overrides it if NetEase rotates it.
SIGN_KEY = os.environ.get("UU_SIGN_KEY", "alWiSzXZTLu3WfFnw13uBru3").encode()
CLIENT_VERSION_NAME = "4.50.0.6652"
CLIENT_VERSION_CODE = "6652"
USER_AGENT = "UURemote/4.50.0 (Windows NT 10.0; Win64; x64)"
MAX_RESPONSE_BYTES = 2 * 1024 * 1024


class RejectRedirects(urllib.request.HTTPRedirectHandler):
    """API requests carry OTPs or account tokens; never forward them on redirects."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        return None


def config_path() -> str:
    root = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return os.path.join(root, "uuremote", "config.json")


def load_config() -> dict:
    path = config_path()
    if not os.path.exists(path):
        die(f"config tidak ada: {path}\nJalankan dulu host sekali: uuyc start")
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


class ApiError(Exception):
    def __init__(self, status: int, code, msg: str):
        super().__init__(msg)
        self.status = status
        self.code = code
        self.msg = msg

    def __str__(self) -> str:
        if self.status:
            return f"ditolak server (HTTP {self.status}): {self.msg}"
        return self.msg


def die(msg: str, code: int = 1):
    print(msg, file=sys.stderr)
    raise SystemExit(code)


def sign(method: str, path: str, headers: dict, body: bytes) -> str:
    # The path is signed with its query string, as the official client does.
    canon = "&".join(f"{k}={v}" for k, v in sorted(headers.items()))
    msg = method.encode() + path.encode() + canon.encode() + body
    return hmac.new(SIGN_KEY, msg, hashlib.sha256).hexdigest()


def debug_log(text: str) -> None:
    """Record result codes only, never tokens or account data."""
    root = os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache")
    path = os.path.join(root, "uuyc", "login.log")
    try:
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "a", encoding="utf-8") as fh:
            fh.write(f"{time.strftime('%Y-%m-%d %H:%M:%S')} {text}\n")
    except OSError:
        pass


def api(path: str, payload: dict, method: str = "POST", signed_headers_extra: dict = None,
        token: str = None, user_id: str = None) -> dict:
    cfg = load_config()
    for key in ("client_id", "device_id", "system_id"):
        if not cfg.get(key):
            die(f"config tidak punya {key}. Jalankan: uuyc start (host mendaftarkan device)")
    body = json.dumps(payload, separators=(",", ":")).encode() if payload is not None else b""
    if method == "GET":
        body = b""
    headers = {
        "x-param-chn": "gwqd",
        "x-param-client-id": cfg["client_id"],
        "x-param-cnt": "CN",
        "x-param-device-id": cfg["device_id"],
        "x-param-system-id": cfg["system_id"],
        "x-param-lang": "zh-CN",
        "x-param-opr": "None",
        "x-param-pkgn": "com.netease.gameviewer",
        "x-param-plat": "1",
        "x-param-rel": "prod",
        "x-param-vc": CLIENT_VERSION_CODE,
        "x-param-vn": CLIENT_VERSION_NAME,
        "x-param-ts": str(int(time.time())),
    }
    cfg_token = load_config()
    if user_id is not None:
        headers["x-param-user-id"] = str(user_id)
    elif cfg_token.get("user_id"):
        headers["x-param-user-id"] = str(cfg_token["user_id"])
    if signed_headers_extra:
        headers.update({k: str(v) for k, v in signed_headers_extra.items() if v})
    headers["x-param-sign"] = sign(method, path, headers, body)
    headers.update({
        "Content-Type": "application/json",
        "Accept": "application/json",
        "User-Agent": USER_AGENT,
    })
    tok = token if token is not None else cfg_token.get("token")
    if tok:
        headers["Authorization"] = "Bearer " + str(tok)
        csrf = jwt_claim(str(tok), "csrf") or cfg_token.get("csrf")
        if csrf:
            headers["X-CSRF-TOKEN"] = str(csrf)
            headers["Cookie"] = f"nrd_access_token={tok}; nrd_csrf_access_token={csrf}"
    req = urllib.request.Request(BASE + path, data=body if method != "GET" else None,
                                 headers=headers, method=method)
    try:
        opener = urllib.request.build_opener(RejectRedirects())
        with opener.open(req, timeout=20) as resp:
            data = resp.read(MAX_RESPONSE_BYTES + 1)
        if len(data) > MAX_RESPONSE_BYTES:
            raise ApiError(0, None, "balasan API terlalu besar")
    except urllib.error.HTTPError as exc:
        data = exc.read(8192)
        try:
            parsed = json.loads(data)
        except ValueError:
            parsed = {}
        msg = parsed.get("msg") or repr(data[:200])
        # Server error text can echo submitted account data; keep persistent
        # diagnostics limited to the endpoint and response codes.
        debug_log(f"{method} {path.split('?')[0]} http={exc.code} code={parsed.get('code')}")
        raise ApiError(exc.code, parsed.get("code"), msg)
    except ApiError:
        raise
    except Exception as exc:  # network, TLS, DNS
        raise ApiError(0, None, f"tidak bisa menghubungi {BASE}: {exc}")
    try:
        return json.loads(data)
    except ValueError:
        die(f"balasan bukan JSON: {data[:200]!r}")


def jwt_claim(token: str, name: str):
    try:
        payload = token.split(".")[1]
        payload += "=" * (-len(payload) % 4)
        claims = json.loads(base64.urlsafe_b64decode(payload))
    except Exception:
        return None
    return claims.get(name)


def save_login(token: str, user_id: str):
    cfg = load_config()
    csrf = jwt_claim(token, "csrf")
    cfg["token"] = token
    cfg["user_id"] = user_id
    if csrf:
        cfg["csrf"] = csrf
    path = config_path()
    tmp = path + ".tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        json.dump(cfg, fh, ensure_ascii=False, indent=2)
        fh.write("\n")
    os.chmod(tmp, 0o600)
    os.replace(tmp, path)


def cmd_devices(args):
    res = api("/api/v1/device/list", {}, method="GET", signed_headers_extra={"x-param-user-id": load_config().get("user_id", "")})
    data = res.get("data") or {}
    cur = data.get("current_device") or {}
    rows = []
    if cur:
        rows.append((cur.get("alias") or "(tanpa nama)", str(cur.get("device_id", "")),
                     str(cur.get("status", "")), "device ini"))
    for d in data.get("my_binded_devices") or []:
        rows.append((d.get("alias") or "(tanpa nama)", str(d.get("device_id", "")),
                     str(d.get("status", "")), "akun"))
    if not rows:
        print("Tidak ada device di akun ini.")
        return
    width = max(len(r[0]) for r in rows)
    print(f"{'nama'.ljust(width)}  {'status':<12}  {'sumber':<10}  id")
    for name, dev, status, src in rows:
        print(f"{name.ljust(width)}  {status:<12}  {src:<10}  {dev}")


def verify_login(token: str, user_id: str) -> dict:
    """Use the new token right away: the server must accept it."""
    res = api("/api/v1/user/info", {}, method="GET", token=token, user_id=user_id)
    data = res.get("data") or {}
    if not data.get("user_id"):
        raise ApiError(0, res.get("code"), f"token ditolak: {res.get('msg') or res}")
    return data


def cmd_check(args):
    cfg = load_config()
    if not cfg.get("token"):
        die("belum login. Jalankan: uuyc login")
    data = verify_login(str(cfg["token"]), str(cfg.get("user_id", "")))
    name = data.get("nickname") or data.get("user_id")
    print(f"Login ok: {name}")


def cmd_send(args):
    api("/api/v1/security/mobile/code", {
        "country_code": args.country_code,
        "mobile": args.mobile,
        "type": "login",
    })
    print(f"Kode OTP dikirim ke +{args.country_code} {args.mobile}.")


def device_listed(device_id: str) -> list:
    """Return the list groups that contain this device id."""
    res = api("/api/v1/device/list", {}, method="GET")
    data = res.get("data") or {}
    found = []
    groups = [("current_device", data.get("current_device")),
              ("my_binded_devices", data.get("my_binded_devices") or []),
              ("others_shared_devices", data.get("others_shared_devices") or [])]
    for name, value in groups:
        rows = value if isinstance(value, list) else [value]
        for row in rows:
            if isinstance(row, dict) and str(row.get("device_id", "")) == device_id:
                found.append((name, str(row.get("alias") or "(tanpa nama)"),
                              str(row.get("status") or "")))
    return found


def cmd_login(args):
    res = api("/api/v1/login/by_mobile", {
        "country_code": args.country_code,
        "mobile": args.mobile,
        "code": args.code,
    })
    data = res.get("data") or {}
    token = data.get("token")
    user_id = data.get("user_id")
    if not token or not user_id:
        die(f"login gagal: {res.get('msg') or res}")
    debug_log("by_mobile http=200 code=0 token=yes")
    # Do not save a token the server will reject: the host would stay offline
    # and the device would never show in the UU client device list.
    try:
        verify_login(str(token), str(user_id))
    except ApiError as exc:
        die("login diterima, tetapi server menolak token untuk device ini: "
            f"{exc}\nDevice tidak akan muncul di daftar klien. Coba login QR: uuyc login 1")
    save_login(str(token), str(user_id))
    print("Login berhasil dan token diterima server.")
    device_id = str(load_config().get("device_id", ""))
    try:
        listed = device_listed(device_id)
    except ApiError as exc:
        print(f"Daftar device belum bisa dibaca: {exc}", file=sys.stderr)
        return
    if not listed:
        print(f"Catatan: device {device_id} belum ada di daftar akun. "
              "Jalankan host (uuyc restart), lalu cek lagi: uuyc devices", file=sys.stderr)
        return
    for group, name, status in listed:
        print(f"Device ini terdaftar: {name} ({group}, status {status or '-'}).")


def main():
    parser = argparse.ArgumentParser(description="UU Remote login lewat nomor HP")
    sub = parser.add_subparsers(dest="cmd", required=True)

    def add_common(p):
        p.add_argument("--country-code", default="62")
        p.add_argument("--mobile", required=True)

    p_send = sub.add_parser("send", help="minta kode OTP lewat SMS")
    add_common(p_send)
    p_send.set_defaults(func=cmd_send)

    p_devices = sub.add_parser("devices", help="tampilkan daftar device akun ini")
    p_devices.set_defaults(func=cmd_devices)

    p_check = sub.add_parser("check", help="periksa token login yang tersimpan")
    p_check.set_defaults(func=cmd_check)

    p_login = sub.add_parser("login", help="tukar kode OTP jadi token login")
    add_common(p_login)
    p_login.add_argument("--code-stdin", action="store_true", required=True,
                         help="read the OTP from stdin to keep it out of process arguments")
    p_login.set_defaults(func=cmd_login)

    args = parser.parse_args()
    if args.cmd == "login":
        args.code = sys.stdin.readline().strip()
        if not args.code:
            die("kode OTP kosong; kirim kode lewat stdin")
    if args.cmd in ("devices", "check"):
        try:
            args.func(args)
        except ApiError as exc:
            die(str(exc), 2)
        return
    args.country_code = args.country_code.lstrip("+")
    args.mobile = args.mobile.replace(" ", "").replace("-", "").lstrip("0")
    if not args.mobile.isdigit() or not args.country_code.isdigit():
        die("nomor atau kode negara tidak valid")
    try:
        args.func(args)
    except ApiError as exc:
        die(str(exc), 2)


if __name__ == "__main__":
    main()
