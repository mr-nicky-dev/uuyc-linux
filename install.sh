#!/usr/bin/env bash
# Bootstrap installer (curl-friendly).
# Usage (public):
#   curl -fsSL https://raw.githubusercontent.com/mr-nicky-dev/uuyc-linux/main/install.sh | sudo bash
# Usage (private, needs token):
#   curl -fsSL -H "Authorization: token $GITHUB_TOKEN" https://raw.githubusercontent.com/mr-nicky-dev/uuyc-linux/main/install.sh | sudo GITHUB_TOKEN="$GITHUB_TOKEN" bash
set -euo pipefail

REPO="${UUYC_REPO:-mr-nicky-dev/uuyc-linux}"
REF="${UUYC_REF:-main}"
URL="https://github.com/${REPO}/archive/refs/heads/${REF}.tar.gz"

need() { command -v "$1" >/dev/null 2>&1 || { echo "missing: $1" >&2; exit 1; }; }
need curl
need tar

AUTH_HEADER=()
TOK="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
if [[ -n "$TOK" ]]; then
  AUTH_HEADER=(-H "Authorization: token ${TOK}")
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "[uuyc-linux] download $URL"
curl -fsSL "${AUTH_HEADER[@]}" -L "$URL" -o "$TMP/src.tar.gz"
tar -xzf "$TMP/src.tar.gz" -C "$TMP"
DIR="$(find "$TMP" -mindepth 1 -maxdepth 1 -type d | head -1)"
if [[ -z "${DIR:-}" || ! -f "$DIR/install-all.sh" ]]; then
  echo "error: install-all.sh not found in archive" >&2
  exit 1
fi

chmod +x "$DIR/install-all.sh" "$DIR"/scripts/*.sh 2>/dev/null || true
cd "$DIR"

if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  if command -v sudo >/dev/null 2>&1; then
    exec sudo env UU_REMOTE_VERSION="${UU_REMOTE_VERSION:-0.2.83}" UU_TARGET_USER="${UU_TARGET_USER:-${SUDO_USER:-kali}}" GITHUB_TOKEN="$TOK" GH_TOKEN="$TOK" bash ./install-all.sh "$@"
  else
    echo "error: run as root (or install sudo)" >&2
    exit 1
  fi
fi
exec bash ./install-all.sh "$@"
