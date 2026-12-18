#!/usr/bin/env bash
# Bootstrap installer (curl-friendly).
# Usage (public):
#   curl -fsSL https://raw.githubusercontent.com/mr-nicky-dev/uuyc-linux/main/install.sh | sudo bash
# Usage (private, needs token):
#   export GITHUB_TOKEN
#   curl -fsSL https://raw.githubusercontent.com/mr-nicky-dev/uuyc-linux/main/install.sh | sudo --preserve-env=GITHUB_TOKEN bash
set -euo pipefail

REPO="${UUYC_REPO:-mr-nicky-dev/uuyc-linux}"
REF="${UUYC_REF:-main}"
URL="https://github.com/${REPO}/archive/refs/heads/${REF}.tar.gz"

need() { command -v "$1" >/dev/null 2>&1 || { echo "missing: $1" >&2; exit 1; }; }
need curl
need tar

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

AUTH_HEADER=()
TOK="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
if [[ -n "$TOK" ]]; then
  printf 'header = "Authorization: token %s"\n' "$TOK" > "$TMP/curl.conf"
  chmod 0600 "$TMP/curl.conf"
  AUTH_HEADER=(--config "$TMP/curl.conf")
fi

echo "[uuyc-linux] download $URL"
curl -fsSL "${AUTH_HEADER[@]}" -L "$URL" -o "$TMP/src.tar.gz"
tar -xzf "$TMP/src.tar.gz" -C "$TMP"
unset TOK GITHUB_TOKEN GH_TOKEN
DIR="$(find "$TMP" -mindepth 1 -maxdepth 1 -type d | head -1)"
if [[ -z "${DIR:-}" || ! -f "$DIR/install-all.sh" ]]; then
  echo "error: install-all.sh not found in archive" >&2
  exit 1
fi

chmod +x "$DIR/install-all.sh" "$DIR"/scripts/*.sh 2>/dev/null || true
cd "$DIR"

if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1; then
    exec sudo env UU_REMOTE_VERSION="${UU_REMOTE_VERSION:-0.2.85}" UU_TARGET_USER="${UU_TARGET_USER:-${SUDO_USER:-kali}}" bash ./install-all.sh "$@"
  else
    echo "error: run as root (or install sudo)" >&2
    exit 1
  fi
fi
exec bash ./install-all.sh "$@"
