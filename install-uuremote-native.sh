#!/usr/bin/env bash
# Install the native uu-remote-linux host for the current XFCE user.
# Tested on Kali Rolling (X11/XFCE over xrdp). Run with sudo.
set -euo pipefail

VER="${UU_REMOTE_VERSION:-0.2.85}"
TARGET_USER="${SUDO_USER:-${UU_TARGET_USER:-kali}}"
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
TARGET_UID="$(id -u "$TARGET_USER")"
HERE="$(cd "$(dirname "$0")" && pwd)"

if [[ $EUID -ne 0 ]]; then
  echo "error: run as root (sudo $0)" >&2
  exit 1
fi
if [[ -z "${TARGET_HOME:-}" ]]; then
  echo "error: user '$TARGET_USER' not found" >&2
  exit 1
fi

case "$(dpkg --print-architecture)" in
  amd64) DEB_ARCH=amd64 ;;
  arm64) DEB_ARCH=arm64 ;;
  *) echo "error: unsupported architecture $(dpkg --print-architecture)" >&2; exit 1 ;;
esac

REL="https://github.com/VallierDev/uu-remote-linux/releases/download/v${VER}"
DEB="uu-remote-linux_${VER}_${DEB_ARCH}.deb"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

echo "[1/6] dependencies"
apt-get install -y libopus0 pulseaudio-utils ca-certificates curl >/dev/null

echo "[2/6] download $DEB"
curl -fsSL -o "$TMP/$DEB" "$REL/$DEB"
curl -fsSL -o "$TMP/$DEB.sha256" "$REL/$DEB.sha256"
( cd "$TMP" && sha256sum -c "$DEB.sha256" )

echo "[3/6] install package"
apt-get install -y "$TMP/$DEB"

if [[ ! -d "$HERE/scripts" ]]; then
  # Installed from the uuyc-linux .deb: units and drop-ins are already in
  # /etc/systemd/user, so only the host binary is left to fetch.
  echo "[4/6] unit + drop-ins sudah dipasang paket uuyc-linux (dilewati)"
  SKIP_UNITS=1
else
echo "[4/6] unit + drop-ins (audio, h264/cpu, adaptive FPS)"
install -d -o "$TARGET_USER" -g "$TARGET_USER" \
  "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 \
  "$HERE/scripts/uuremote-native.service" \
  "$TARGET_HOME/.config/systemd/user/uuremote-native.service"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 \
  "$HERE/scripts/uuremote-native-microphone.conf" \
  "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d/microphone.conf"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 \
  "$HERE/scripts/uuremote-native-tune.conf" \
  "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d/tune.conf"
# Low-load video: ffmpeg shim (X11 + Wayland, adaptive rate cap).
install -d -o root -g root /usr/local/lib/uuyc
install -o root -g root -m 0755 "$HERE/scripts/uuyc-ffmpeg" /usr/local/lib/uuyc/ffmpeg
install -o root -g root -m 0644 "$HERE/scripts/uuremote-native-quality.conf" \
  /usr/local/lib/uuyc/uuremote-native-quality.conf
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 \
  "$HERE/scripts/uuremote-native-quality.conf" \
  "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d/quality.conf"

echo "[5/6] XFCE autostart (restart host at every login, compositing off)"
install -d -o "$TARGET_USER" -g "$TARGET_USER" "$TARGET_HOME/.config/autostart"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 \
  "$HERE/scripts/uuremote-native-autostart.desktop" \
  "$TARGET_HOME/.config/autostart/uuremote-native.desktop"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 \
  "$HERE/scripts/uu-no-compositing.desktop" \
  "$TARGET_HOME/.config/autostart/uu-no-compositing.desktop"
install -o root -g root -m 0755 \
  "$HERE/scripts/xfce-no-compositing.sh" /usr/local/bin/uu-no-compositing
fi

echo "[6/6] pin H.264 + CPU encoder"
runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" \
  uuremote-server set-codec h264 >/dev/null 2>&1 || true
runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" \
  uuremote-server set-encoder cpu >/dev/null 2>&1 || true

# Start now if a DISPLAY already exists (:0 LightDM/Xvfb, else :10 xrdp).
if [[ -S /tmp/.X11-unix/X0 ]]; then
  DISP=:0
elif [[ -S /tmp/.X11-unix/X10 ]]; then
  DISP=:10.0
fi
if [[ -n "${DISP:-}" ]]; then
  runuser -u "$TARGET_USER" -- env \
    XDG_RUNTIME_DIR="/run/user/$TARGET_UID" \
    DISPLAY="$DISP" XAUTHORITY="$TARGET_HOME/.Xauthority" \
    sh -c 'systemctl --user import-environment DISPLAY XAUTHORITY; systemctl --user restart --no-block uuremote-native.service' || true
fi

cat <<EOF

Done. Installed for user '$TARGET_USER'.
  - Open host window : uuremote-server show
  - Scan QR / enter device ID in the UU client
  - Enable speaker + microphone on the client side
  - Linux mic source  : UU-Remote-Microphone
  - The host auto-restarts on every XFCE login.
EOF
