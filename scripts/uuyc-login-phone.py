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
  uuyc-login-phone login --country-code 62 --mobile 81234567890 --code 123456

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

BASE = os.environ.get("UU_BASE_URL", "https://api.nrd.nie.163.com").rstrip("/")
# Built into the official client; UU_SIGN_KEY overrides it if NetEase rotates it.
SIGN_KEY = os.environ.get("UU_SIGN_KEY", "alWiSzXZTLu3WfFnw13uBru3").encode()
CLIENT_VERSION_NAME = "4.50.0.6652"
CLIENT_VERSION_CODE = "6652"
USER_AGENT = "UURemote/4.50.0 (Windows NT 10.0; Win64; x64)"


def config_path() -> str:
    root = os.environ.get("XDG_CONFIG_HOME") or os.path.expanduser("~/.config")
    return os.path.join(root, "uuremote", "config.json")


def load_config() -> dict:
    path = config_path()
    if not os.path.exists(path):
        die(f"config tidak ada: {path}\nJalankan dulu host sekali: uuyc start")
    with open(path, "r", encoding="utf-8") as fh:
        return json.load(fh)


def die(msg: str, code: int = 1):
    print(msg, file=sys.stderr)
    raise SystemExit(code)


def sign(method: str, path: str, headers: dict, body: bytes) -> str:
    canon = "&".join(f"{k}={v}" for k, v in sorted(headers.items()))
    msg = method.encode() + path.encode() + canon.encode() + body
    return hmac.new(SIGN_KEY, msg, hashlib.sha256).hexdigest()


def api(path: str, payload: dict, method: str = "POST", signed_headers_extra: dict = None) -> dict:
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
        "x-param-lang": "zh-CN",
        "x-param-pkgn": "com.netease.gameviewer",
        "x-param-plat": "1",
        "x-param-system-id": cfg["system_id"],
        "x-param-vc": CLIENT_VERSION_CODE,
        "x-param-vn": CLIENT_VERSION_NAME,
        "x-param-ts": str(int(time.time())),
    }
    if signed_headers_extra:
        headers.update({k: str(v) for k, v in signed_headers_extra.items() if v})
    headers["x-param-sign"] = sign(method, path, headers, body)
    headers.update({
        "Content-Type": "application/json",
        "Accept": "application/json",
        "User-Agent": USER_AGENT,
    })
    cfg_token = load_config()
    if cfg_token.get("token"):
        headers["Authorization"] = "Bearer " + str(cfg_token["token"])
    if cfg_token.get("csrf"):
        headers["X-CSRF-TOKEN"] = str(cfg_token["csrf"])
    req = urllib.request.Request(BASE + path, data=body if method != "GET" else None,
                                 headers=headers, method=method)
    try:
        with urllib.request.urlopen(req, timeout=20) as resp:
            data = resp.read()
    except urllib.error.HTTPError as exc:
        data = exc.read()
        try:
            parsed = json.loads(data)
        except ValueError:
            parsed = {}
        die(f"ditolak server (HTTP {exc.code}): {parsed.get('msg') or data[:200]!r}")
    except Exception as exc:  # network, TLS, DNS
        die(f"tidak bisa menghubungi {BASE}: {exc}")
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


def cmd_send(args):
    api("/api/v1/security/mobile/code", {
        "country_code": args.country_code,
        "mobile": args.mobile,
        "type": "login",
    })
    print(f"Kode OTP dikirim ke +{args.country_code} {args.mobile}.")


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
    save_login(str(token), str(user_id))
    print("Login berhasil (akun tertaut ke device ini).")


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

    p_login = sub.add_parser("login", help="tukar kode OTP jadi token login")
    add_common(p_login)
    p_login.add_argument("--code", required=True)
    p_login.set_defaults(func=cmd_login)

    args = parser.parse_args()
    if args.cmd == "devices":
        args.func(args)
        return
    args.country_code = args.country_code.lstrip("+")
    args.mobile = args.mobile.replace(" ", "").replace("-", "").lstrip("0")
    if not args.mobile.isdigit() or not args.country_code.isdigit():
        die("nomor atau kode negara tidak valid")
    args.func(args)


if __name__ == "__main__":
    main()
