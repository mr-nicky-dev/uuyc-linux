#!/usr/bin/env bash
# LEGACY: repack the official NetEase UU远程 (uuyc) .deb so it installs on
# Debian/Kali (libjpeg-turbo8 -> libjpeg62-turbo).
#
# WARNING: the official GUI is known to hang on its QSplashScreen under
# XFCE/xrdp. Kept for reference; the native host is recommended instead.
#
# Usage: sudo ./repack-uuyc-official.sh /path/to/uuyc_4.50.0.7156_amd64.deb
set -euo pipefail

DEB="${1:?usage: $0 /path/to/uuyc_*.deb}"
[[ $EUID -eq 0 ]] || { echo "run as root" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

dpkg-deb -R "$DEB" "$WORK/pkg"

# Replace the Ubuntu-only dependency with the Debian/Kali equivalent.
sed -i 's/libjpeg-turbo8/libjpeg62-turbo/g' "$WORK/pkg/DEBIAN/control"

OUT="${DEB%.deb}-fixed.deb"
dpkg-deb --root-owner-group -b "$WORK/pkg" "$OUT"
echo "built: $OUT"

apt-get install -y "$OUT"

cat <<'EOF'

NOTE: some bundled Qt plugins (qjpeg) link against libjpeg.so.8 from Ubuntu's
libjpeg-turbo8. If they fail to load, extract it from an Ubuntu package:

  apt-get download libjpeg-turbo8        # from an Ubuntu mirror, not Kali
  dpkg-deb -x libjpeg-turbo8_*.deb /tmp/lj
  mkdir -p /opt/uuyc/lib
  cp -a /tmp/lj/usr/lib/x86_64-linux-gnu/libjpeg.so.8* /opt/uuyc/lib/

Then start it with a wrapper that sets LD_LIBRARY_PATH=/opt/uuyc/lib
(see legacy/uuyc-launch).
EOF
