#!/usr/bin/env bash
# Single installer for uuyc Linux.
#
# Usage (public, one-shot):
#   curl -fsSL https://raw.githubusercontent.com/mr-nicky-dev/uuyc-linux/main/install.sh | sudo bash
# Usage (private, needs token):
#   export GITHUB_TOKEN
#   curl -fsSL https://raw.githubusercontent.com/mr-nicky-dev/uuyc-linux/main/install.sh | sudo --preserve-env=GITHUB_TOKEN bash
# Usage (local clone, full install):
#   sudo ./install.sh
# Usage (install paket .deb rilis terbaru):
#   sudo ./install.sh --deb
# Usage (only the upstream uuremote-server host binary):
#   sudo ./install.sh --host-only
#   sudo /usr/share/uuyc/install.sh --host-only   (from the uuyc-linux .deb)
#
# Env: UU_REMOTE_VERSION (default 0.2.85), UU_TARGET_USER, UU_ENABLE_HYPRLAND=1, UUYC_DEB_VERSION
set -euo pipefail

REPO="${UUYC_REPO:-mr-nicky-dev/uuyc-linux}"
REF="${UUYC_REF:-main}"
VER="${UU_REMOTE_VERSION:-0.2.85}"

HOST_ONLY=0
INSTALL_DEB=0
for arg in "$@"; do
  case "$arg" in
    --host-only) HOST_ONLY=1 ;;
    --deb|--package) INSTALL_DEB=1 ;;
    -h|--help)
      sed -n '2,16p' "$0" 2>/dev/null || echo "Usage: sudo ./install.sh [--host-only|--deb]"
      exit 0
      ;;
    *)
      echo "error: unknown argument: $arg" >&2
      exit 1
      ;;
  esac
done

SELF_SRC="${BASH_SOURCE[0]:-}"
HERE="$(cd "$(dirname "${SELF_SRC:-$PWD}")" 2>/dev/null && pwd || pwd)"

need() { command -v "$1" >/dev/null 2>&1 || { echo "missing: $1" >&2; exit 1; }; }

# ---------------------------------------------------------------------------
# Bootstrap: piped script (curl | bash) or a copy run outside the repo/deb.
# Download the repo archive, then run the same script from inside it.
# ---------------------------------------------------------------------------
if [[ ! -f "$HERE/scripts/uuyc" && "$HERE" != "/usr/share/uuyc" ]]; then
  if [[ "$HOST_ONLY" -eq 1 || "$INSTALL_DEB" -eq 1 ]]; then
    # --host-only/--deb do not need the repo files.
    :
  else
    need curl
    need tar
    TMP_BOOT="$(mktemp -d)"
    trap 'rm -rf "$TMP_BOOT"' EXIT

    AUTH_HEADER=()
    TOK="${GITHUB_TOKEN:-${GH_TOKEN:-}}"
    if [[ -n "$TOK" ]]; then
      printf 'header = "Authorization: token %s"\n' "$TOK" > "$TMP_BOOT/curl.conf"
      chmod 0600 "$TMP_BOOT/curl.conf"
      AUTH_HEADER=(--config "$TMP_BOOT/curl.conf")
    fi

    URL="https://github.com/${REPO}/archive/refs/heads/${REF}.tar.gz"
    echo "[uuyc-linux] download $URL"
    curl -fsSL "${AUTH_HEADER[@]}" -L "$URL" -o "$TMP_BOOT/src.tar.gz"
    tar -xzf "$TMP_BOOT/src.tar.gz" -C "$TMP_BOOT"
    unset TOK GITHUB_TOKEN GH_TOKEN
    DIR="$(find "$TMP_BOOT" -mindepth 1 -maxdepth 1 -type d | head -1)"
    if [[ -z "${DIR:-}" || ! -f "$DIR/install.sh" ]]; then
      echo "error: install.sh not found in archive" >&2
      exit 1
    fi
    chmod +x "$DIR/install.sh" "$DIR"/scripts/*.sh 2>/dev/null || true

    if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
      if command -v sudo >/dev/null 2>&1; then
        sudo env UU_REMOTE_VERSION="$VER" \
          UU_TARGET_USER="${UU_TARGET_USER:-${SUDO_USER:-}}" \
          UU_ENABLE_HYPRLAND="${UU_ENABLE_HYPRLAND:-0}" \
          UUYC_DEB_VERSION="${UUYC_DEB_VERSION:-}" \
          bash "$DIR/install.sh" "$@"
        exit $?
      fi
      echo "error: run as root (or install sudo)" >&2
      exit 1
    fi
    bash "$DIR/install.sh" "$@"
    exit $?
  fi
fi

# Need root from here on. Re-run the file itself through sudo when possible.
if [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  if [[ -n "$SELF_SRC" && -f "$SELF_SRC" ]] && command -v sudo >/dev/null 2>&1; then
    exec sudo env UU_REMOTE_VERSION="$VER" \
      UU_TARGET_USER="${UU_TARGET_USER:-${SUDO_USER:-}}" \
      UU_ENABLE_HYPRLAND="${UU_ENABLE_HYPRLAND:-0}" \
      UUYC_DEB_VERSION="${UUYC_DEB_VERSION:-}" \
      bash "$SELF_SRC" "$@"
  fi
  echo "error: run as root (sudo $0)" >&2
  exit 1
fi

if [[ "$INSTALL_DEB" -eq 1 ]]; then
  install_uuyc_deb
  exit 0
fi

if [[ -n "${UU_TARGET_USER:-}" ]]; then
  TARGET_USER="$UU_TARGET_USER"
elif [[ -n "${SUDO_USER:-}" && "$SUDO_USER" != "root" ]]; then
  TARGET_USER="$SUDO_USER"
elif [[ ${EUID:-$(id -u)} -ne 0 ]]; then
  TARGET_USER="$(id -un)"
else
  TARGET_USER="$(who 2>/dev/null | awk 'NR==1 {print $1}')"
  if [[ -z "$TARGET_USER" ]]; then
    TARGET_USER="$(getent passwd | awk -F: '$3 >= 1000 && $3 < 65534 && $6 ~ /^\/home\// {print $1; exit}')"
  fi
  [[ -n "$TARGET_USER" ]] || TARGET_USER=kali
fi
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
TARGET_UID="$(id -u "$TARGET_USER")"
if [[ -z "${TARGET_HOME:-}" ]]; then
  echo "error: user '$TARGET_USER' not found" >&2
  exit 1
fi

# GNU install -d -o user -g user only chowns the final directory; intermediate
# parents that it creates under $TARGET_HOME stay root-owned. XFCE then cannot
# write its xfconf/panel config on login: xfce4-panel and xfdesktop crash in a
# loop, so after authenticating in the LightDM user list no desktop appears.
install_user_dir() {
  local path="$1" cur="$TARGET_HOME" part rest
  local -a parts
  install -d -m 0755 "$TARGET_HOME"
  chown "$TARGET_USER:$TARGET_USER" "$TARGET_HOME"
  rest="${path#"$TARGET_HOME"/}"
  if [[ "$rest" == "$path" ]]; then
    install -d -m 0755 "$path"
    chown "$TARGET_USER:$TARGET_USER" "$path"
    return 0
  fi
  IFS=/ read -r -a parts <<< "$rest"
  for part in "${parts[@]}"; do
    [[ -n "$part" ]] || continue
    cur="$cur/$part"
    install -d -m 0755 "$cur"
    chown "$TARGET_USER:$TARGET_USER" "$cur"
  done
}

# Repair ownership for both fresh and already-installed systems.
repair_user_config_ownership() {
  local d
  for d in \
    "$TARGET_HOME/.config" \
    "$TARGET_HOME/.config/xfce4" \
    "$TARGET_HOME/.config/xfce4/xfconf" \
    "$TARGET_HOME/.config/xfce4/xfconf/xfce-perchannel-xml" \
    "$TARGET_HOME/.config/systemd" \
    "$TARGET_HOME/.config/systemd/user" \
    "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d" \
    "$TARGET_HOME/.config/autostart" \
    "$TARGET_HOME/.config/uuyc"; do
    install_user_dir "$d"
  done
  find "$TARGET_HOME/.config" -maxdepth 6 ! -user "$TARGET_USER" \
    -exec chown -h "$TARGET_USER:$TARGET_USER" {} + 2>/dev/null || true
}
repair_user_config_ownership

case "$(uname -m)" in
  x86_64) DEB_ARCH=amd64 ;;
  aarch64) DEB_ARCH=arm64 ;;
  *) echo "error: unsupported architecture $(uname -m)" >&2; exit 1 ;;
esac

REL="https://github.com/VallierDev/uu-remote-linux/releases/download/v${VER}"
DEB="uu-remote-linux_${VER}_${DEB_ARCH}.deb"

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# Copy the package payload into / without tripping over a running
# uuremote-server. Overwriting an executing binary with cp fails with
# "Text file busy". Copy each file to a temp name next to the destination,
# then rename it into place: rename swaps the directory entry and the
# running process keeps its old inode, so install can proceed without
# killing the host first.
install_payload() {
  local src="$1" dst="$2" child mode tmp
  if [[ -d "$src" && ! -L "$src" ]]; then
    if [[ -d "$dst" ]]; then
      :
    else
      mode="$(stat -c '%a' "$src")"
      install -d -m "$mode" "$dst"
    fi
    for child in "$src"/* "$src"/.[!.]* "$src"/..?*; do
      [[ -e "$child" || -L "$child" ]] || continue
      install_payload "$child" "$dst/$(basename "$child")"
    done
  elif [[ -L "$src" ]]; then
    ln -sfn "$(readlink "$src")" "$dst"
  else
    tmp="${dst}.uuyc-new.$$"
    cp -a "$src" "$tmp"
    mv -f "$tmp" "$dst"
  fi
}

copy_payload_to_root() {
  local payload="$1" item
  for item in "$payload"/* "$payload"/.[!.]* "$payload"/..?*; do
    [[ -e "$item" || -L "$item" ]] || continue
    install_payload "$item" "/$(basename "$item")"
  done
}

# Fetch the upstream .deb, verify it, and copy its payload to /.
# The package may depend on distro-specific names (e.g. libjpeg-turbo8) that
# do not exist on Debian/Kali/Arch, so unpack instead of apt-installing it.
install_host_package() {
  echo "[host] download $DEB"
  curl -fsSL -o "$TMP/$DEB" "$REL/$DEB"
  curl -fsSL -o "$TMP/$DEB.sha256" "$REL/$DEB.sha256"
  ( cd "$TMP" && sha256sum -c "$DEB.sha256" )

  echo "[host] install package"
  mkdir -p "$TMP/unpacked/payload"
  (
    cd "$TMP/unpacked"
    ar x "$TMP/$DEB"
    # Extract into staging first: the package's ./ entry has mode 0700 and
    # must not be allowed to change the host root directory permissions.
    tar --zstd --no-same-permissions -xf data.tar.zst -C payload
    copy_payload_to_root payload
  )
}

install_uuyc_deb() {
  need curl
  command -v apt-get >/dev/null 2>&1 || { echo "error: --deb butuh apt-get (Debian/Kali/Ubuntu)" >&2; exit 1; }
  local tag ver deb url tmpd
  tmpd="$(mktemp -d)"
  trap 'rm -rf "$tmpd"' RETURN
  if [[ -n "${UUYC_DEB_VERSION:-}" ]]; then
    tag="v${UUYC_DEB_VERSION#v}"
  else
    tag="$(curl -fsSL "https://api.github.com/repos/${REPO}/releases/latest" \
      | grep -oE '"tag_name"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | cut -d'"' -f4 || true)"
  fi
  [[ -n "${tag:-}" ]] || { echo "error: tidak bisa menentukan rilis uuyc-linux terbaru" >&2; exit 1; }
  ver="${tag#v}"
  deb="uuyc-linux_${ver}_all.deb"
  url="https://github.com/${REPO}/releases/download/${tag}/${deb}"
  echo "[uuyc-linux] download $url"
  curl -fsSL -L -o "$tmpd/$deb" "$url"
  if curl -fsSL -L -o "$tmpd/$deb.sha256" "$url.sha256"; then
    ( cd "$tmpd" && sha256sum -c "$deb.sha256" )
  else
    echo "[uuyc-linux] warning: checksum tidak ditemukan, lanjut tanpa verifikasi sha256" >&2
  fi
  echo "[uuyc-linux] install $deb"
  if command -v apt >/dev/null 2>&1; then
    apt install -y "$tmpd/$deb"
  else
    dpkg -i "$tmpd/$deb" || apt-get -f install -y
  fi
  echo "[uuyc-linux] paket terpasang. Bila uuremote-server belum ada: sudo /usr/share/uuyc/install.sh --host-only"
}

install_units_from_repo() {
  echo "[host] unit + drop-ins (audio, h264/cpu, adaptive FPS)"
  install_user_dir "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d"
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

  echo "[host] XFCE autostart (restart host at every login, compositing off)"
  install_user_dir "$TARGET_HOME/.config/autostart"
  install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 \
    "$HERE/scripts/uuremote-native-autostart.desktop" \
    "$TARGET_HOME/.config/autostart/uuremote-native.desktop"
  install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 \
    "$HERE/scripts/uu-no-compositing.desktop" \
    "$TARGET_HOME/.config/autostart/uu-no-compositing.desktop"
  install -o root -g root -m 0755 \
    "$HERE/scripts/xfce-no-compositing.sh" /usr/local/bin/uu-no-compositing
}

start_host_on_current_display() {
  # Start now if a DISPLAY already exists (:0 LightDM/Xvfb, else :10 xrdp).
  local DISP=""
  if [[ -S /tmp/.X11-unix/X0 ]]; then
    DISP=:0
  elif [[ -S /tmp/.X11-unix/X10 ]]; then
    DISP=:10.0
  fi
  [[ -n "$DISP" ]] || return 0
  runuser -u "$TARGET_USER" -- env \
    XDG_RUNTIME_DIR="/run/user/$TARGET_UID" \
    DISPLAY="$DISP" XAUTHORITY="$TARGET_HOME/.Xauthority" \
    sh -c 'systemctl --user import-environment DISPLAY XAUTHORITY; systemctl --user restart --no-block uuremote-native.service' || true
}

# ---------------------------------------------------------------------------
# Host-only mode: only the upstream uuremote-server binary (+ units when run
# from a repo clone). Used by /usr/share/uuyc/install.sh from the .deb.
# ---------------------------------------------------------------------------
if [[ "$HOST_ONLY" -eq 1 ]]; then
  echo "[1/4] dependencies"
  if command -v pacman >/dev/null 2>&1; then
    pacman -S --noconfirm --needed opus libpulse ca-certificates curl ffmpeg binutils zstd >/dev/null
  elif command -v apt-get >/dev/null 2>&1; then
    apt-get update -qq >/dev/null 2>&1 || true
    apt-get install -y libopus0 pulseaudio-utils ca-certificates curl ffmpeg binutils zstd >/dev/null
  else
    echo "error: package manager tidak didukung (butuh pacman atau apt-get)" >&2
    exit 1
  fi

  echo "[2/4] fetch uu-remote-linux v$VER"
  install_host_package

  if [[ -d "$HERE/scripts" ]]; then
    install_units_from_repo
  else
    echo "[3/4] unit + drop-ins sudah dipasang paket uuyc-linux (dilewati)"
  fi

  echo "[4/4] pin H.264 + CPU encoder"
  runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" \
    uuremote-server set-codec h264 >/dev/null 2>&1 || true
  runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" \
    uuremote-server set-encoder cpu >/dev/null 2>&1 || true
  start_host_on_current_display

  cat <<EOF

Done. Installed for user '$TARGET_USER'.
  - Open host window : uuremote-server show
  - Scan QR / enter device ID in the UU client
  - Enable speaker + microphone on the client side
  - Linux mic source  : uuyc Linux uses uu-remote-microphone (pactl source)
  - The host auto-restarts on every XFCE login.
EOF
  exit 0
fi

# ---------------------------------------------------------------------------
# Full install: native host + LightDM login screen (:0) + audio/mic + tuning.
# ---------------------------------------------------------------------------

# Sanity check: required source files must exist.
for req in \
  "$HERE/scripts/uuyc" \
  "$HERE/scripts/uuyc-activity" \
  "$HERE/scripts/uuyc-overlay.py" \
  "$HERE/scripts/uuyc-gui.py" \
  "$HERE/scripts/uuyc-login-phone.py" \
  "$HERE/scripts/uuremote-native.service" \
  "$HERE/scripts/uuremote-native-microphone.conf" \
  "$HERE/scripts/uuremote-native-tune.conf" \
  "$HERE/scripts/uuremote-native-quality.conf" \
  "$HERE/scripts/99-uuyc-uinput.rules" \
  "$HERE/scripts/uu-host-run" \
  "$HERE/scripts/uuyc-enable-hyprland" \
  "$HERE/scripts/uuyc-anime-power-menu" \
  "$HERE/themes/anime-sakura/wallpaper.svg" \
  "$HERE/themes/anime-sakura/hypr/hyprland.lua" \
  "$HERE/scripts/uu-display-guard" \
  "$HERE/scripts/uu-wait-x11"; do
  if [[ ! -f "$req" ]]; then
    echo "error: file sumber tidak ada: $req" >&2
    exit 1
  fi
done

echo "[1/8] dependencies"
if command -v pacman >/dev/null 2>&1; then
  pacman -Syu --noconfirm --needed opus pipewire pipewire-pulse wireplumber libpulse ca-certificates curl ffmpeg binutils zstd desktop-file-utils \
    lightdm lightdm-gtk-greeter xorg-server-xvfb xorg-xset xorg-xrandr xorg-xprop xorg-xdpyinfo \
    accountsservice xdotool imagemagick python python-gobject gtk3 xcompmgr xfce4-notifyd
elif command -v apt-get >/dev/null 2>&1; then
  apt-get update
  DEBIAN_FRONTEND=noninteractive apt-get install -y \
    libopus0 pulseaudio-utils pipewire pipewire-pulse wireplumber ca-certificates curl ffmpeg binutils zstd desktop-file-utils \
    lightdm lightdm-gtk-greeter xvfb x11-xserver-utils x11-utils \
    accountsservice xdotool imagemagick python3 python3-gi gir1.2-gtk-3.0 xcompmgr xfce4-notifyd
else
  echo "error: package manager tidak didukung (butuh pacman atau apt-get)" >&2
  exit 1
fi

echo "[2/8] download uu-remote-linux v$VER"
curl -fsSL -o "$TMP/$DEB" "$REL/$DEB"
curl -fsSL -o "$TMP/$DEB.sha256" "$REL/$DEB.sha256"
( cd "$TMP" && sha256sum -c "$DEB.sha256" )

echo "[3/8] install package"
mkdir -p "$TMP/unpacked/payload"
(
  cd "$TMP/unpacked"
  ar x "$TMP/$DEB"
  # Extract into staging first: the package's ./ entry has mode 0700 and
  # must not be allowed to change the host root directory permissions.
  tar --zstd --no-same-permissions -xf data.tar.zst -C payload
  copy_payload_to_root payload
)

echo "[3b/8] branding: uuyc Linux icon, launcher, window title"
install -d /usr/share/applications
for size in 48 128 256; do
  install -d "/usr/share/icons/hicolor/${size}x${size}/apps"
  convert "$HERE/assets/uuyc-linux.png" -resize "${size}x${size}" \
    "/usr/share/icons/hicolor/${size}x${size}/apps/uuyc-linux.png"
  chmod 0644 "/usr/share/icons/hicolor/${size}x${size}/apps/uuyc-linux.png"
  chown root:root "/usr/share/icons/hicolor/${size}x${size}/apps/uuyc-linux.png"
done
# The viewer sets its window/taskbar icon by name "uu-remote-linux", so that
# SVG from the package is replaced with our logo (backup kept once).
brand_svg=/usr/share/icons/hicolor/scalable/apps/uu-remote-linux.svg
install -d "$(dirname "$brand_svg")"
if [ -f "$brand_svg" ]; then
  install -d /usr/local/share/uuyc
  [ -f /usr/local/share/uuyc/uu-remote-linux.svg.orig ] || \
    cp "$brand_svg" /usr/local/share/uuyc/uu-remote-linux.svg.orig
fi
install -o root -g root -m 0644 "$HERE/assets/uuyc-linux.svg" "$brand_svg"
install -o root -g root -m 0644 "$HERE/scripts/uuyc-linux.desktop" /usr/share/applications/uuyc-linux.desktop
install -o root -g root -m 0755 "$HERE/scripts/uuyc-rename-window.py" /usr/local/bin/uuyc-rename-window
/usr/local/bin/uuyc-rename-window >/dev/null 2>&1 || true
# The package ships its own "UU Remote Linux Host" and "... Viewer" entries.
# Hide the host one (our "uuyc Linux" replaces it) and relabel the viewer.
host_entry=/usr/share/applications/uu-remote-linux.desktop
viewer_entry=/usr/share/applications/uu-remote-linux-viewer.desktop
if [ -f "$host_entry" ]; then
  [ -f "$host_entry.orig-vendor" ] || cp "$host_entry" "$host_entry.orig-vendor"
  if grep -q '^NoDisplay=' "$host_entry"; then
    sed -i 's/^NoDisplay=.*/NoDisplay=true/' "$host_entry"
  else
    echo 'NoDisplay=true' >> "$host_entry"
  fi
fi
if [ -f "$viewer_entry" ]; then
  [ -f "$viewer_entry.orig-vendor" ] || cp "$viewer_entry" "$viewer_entry.orig-vendor"
  sed -i -e 's/^NoDisplay=.*/NoDisplay=false/' \
         -e 's/^Name=.*/Name=uuyc Linux Viewer/' \
         -e 's/^Name\[en\]=.*/Name[en]=uuyc Linux Viewer/' "$viewer_entry"
  grep -q '^NoDisplay=' "$viewer_entry" || echo 'NoDisplay=false' >> "$viewer_entry"
fi
update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
command -v gtk-update-icon-cache >/dev/null 2>&1 && gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true

if [[ -d "$TARGET_HOME/Desktop" ]]; then
  install -o "$TARGET_USER" -g "$TARGET_USER" -m 0755 "$HERE/scripts/uuyc-linux.desktop" \
    "$TARGET_HOME/Desktop/uuyc-linux.desktop" || true
fi

echo "[4/8] LightDM + Xvfb :0 (login/user-select screen)"
# Kali's packaged greeter AppArmor profile blocks bwrap/glycin and xkb reads;
# the greeter then exits and lightdm fails with "failed to start a greeter".
if [[ -f /etc/apparmor.d/lightdm-gtk-greeter ]]; then
  command -v aa-complain >/dev/null 2>&1 || apt-get install -y apparmor-utils >/dev/null 2>&1 || true
  aa-complain /usr/sbin/lightdm-gtk-greeter >/dev/null 2>&1 || true
fi
install -d /etc/lightdm/lightdm.conf.d
install -o root -g root -m 0755 "$HERE/scripts/lightdm-xvfb" /usr/local/sbin/lightdm-xvfb
install -o root -g root -m 0644 "$HERE/scripts/50-uu-headless.conf" /etc/lightdm/lightdm.conf.d/50-uu-headless.conf
install -o root -g root -m 0755 "$HERE/scripts/uu-wait-x11" /usr/local/bin/uu-wait-x11
# The host window (device ID/QR) also maps on :0 and covers the login screen
# after logout (no window manager there). Keep the greeter on top.
install -o root -g root -m 0755 "$HERE/scripts/uu-greeter-on-top.sh" /usr/local/bin/uu-greeter-on-top
install -o root -g root -m 0644 "$HERE/scripts/uu-greeter-on-top.service" /etc/systemd/system/uu-greeter-on-top.service
install -o root -g root -m 0644 "$HERE/scripts/uu-xvfb.service" /etc/systemd/system/uu-xvfb.service

echo "[5/8] UU host service (user=$TARGET_USER, capture :0, mic+audio on)"
install_user_dir "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/scripts/uuremote-native.service" \
  "$TARGET_HOME/.config/systemd/user/uuremote-native.service"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/scripts/uuremote-native-microphone.conf" \
  "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d/microphone.conf"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/scripts/uuremote-native-tune.conf" \
  "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d/tune.conf"
# Video quality: ffmpeg shim (bitrate cap up, CABAC/main profile).
install -d -o root -g root /usr/local/lib/uuyc
install -o root -g root -m 0755 "$HERE/scripts/uuyc-ffmpeg" /usr/local/lib/uuyc/ffmpeg
install -o root -g root -m 0644 "$HERE/scripts/uuremote-native-quality.conf" \
  /usr/local/lib/uuyc/uuremote-native-quality.conf
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/scripts/uuremote-native-quality.conf" \
  "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d/quality.conf"

echo "[5b/8] allow the host user to create virtual input devices"
install -d /etc/udev/rules.d
sed "s/__TARGET_USER__/$TARGET_USER/g" "$HERE/scripts/99-uuyc-uinput.rules" \
  > /etc/udev/rules.d/99-uuyc-uinput.rules
chmod 0644 /etc/udev/rules.d/99-uuyc-uinput.rules
udevadm control --reload-rules >/dev/null 2>&1 || true
udevadm trigger --action=change --subsystem-match=misc --sysname-match=uinput \
  >/dev/null 2>&1 || true
if [[ -c /dev/uinput ]]; then
  chown "$TARGET_USER" /dev/uinput
  chmod 0600 /dev/uinput
fi

echo "[6/8] disable screensaver/idle blanking + keep sessions alive"
install_user_dir "$TARGET_HOME/.config/autostart"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/scripts/uuremote-native-autostart.desktop" \
  "$TARGET_HOME/.config/autostart/uuremote-native.desktop"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/scripts/xfce4-screensaver.desktop.disabled" \
  "$TARGET_HOME/.config/autostart/xfce4-screensaver.desktop"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/scripts/uu-no-screensaver.desktop" \
  "$TARGET_HOME/.config/autostart/uu-no-screensaver.desktop"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/scripts/uu-no-compositing.desktop" \
  "$TARGET_HOME/.config/autostart/uu-no-compositing.desktop"
install -o root -g root -m 0755 "$HERE/scripts/xfce-no-compositing.sh" /usr/local/bin/uu-no-compositing
install -o root -g root -m 0755 "$HERE/scripts/uu-session-defaults" /usr/local/bin/uu-session-defaults
for x in xfce4-screensaver.xml xfce4-power-manager.xml; do
  install -D -o root -g root -m 0644 "$HERE/scripts/$x" "/usr/share/uuyc/xfconf/$x"
done
install -o root -g root -m 0755 "$HERE/scripts/uu-follow-display" /usr/local/bin/uu-follow-display
install -o root -g root -m 0755 "$HERE/scripts/uu-host-display-reset" /usr/local/bin/uu-host-display-reset
install -o root -g root -m 0755 "$HERE/scripts/uu-host-run" /usr/local/bin/uu-host-run
install -o root -g root -m 0755 "$HERE/scripts/uuyc-enable-hyprland" /usr/local/bin/uuyc-enable-hyprland
install -d -o root -g root /usr/share/uuyc/scripts
install -o root -g root -m 0755 "$HERE/scripts/uuyc-anime-power-menu" /usr/share/uuyc/scripts/uuyc-anime-power-menu
install -d -o root -g root /usr/share/uuyc/themes/anime-sakura
cp -a "$HERE/themes/anime-sakura/." /usr/share/uuyc/themes/anime-sakura/
install -d -o root -g root /usr/share/themes/AnimeSakura/xfce-notify-4.0
install -o root -g root -m 0644 "$HERE/themes/anime-sakura/xfce/notifyd/gtk.css" \
  /usr/share/themes/AnimeSakura/xfce-notify-4.0/gtk.css
install -o root -g root -m 0755 "$HERE/scripts/uu-display-guard" /usr/local/bin/uu-display-guard
sed "s/__TARGET_USER__/$TARGET_USER/g" "$HERE/scripts/uu-display-guard.service" \
  > /etc/systemd/system/uu-display-guard.service
chmod 0644 /etc/systemd/system/uu-display-guard.service
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/scripts/uuremote-native-display.conf" \
  "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d/display.conf"
install -o root -g root -m 0644 "$HERE/scripts/uu-no-screensaver.sh" /etc/profile.d/uu-no-screensaver.sh

install_user_dir "$TARGET_HOME/.config/xfce4/xfconf/xfce-perchannel-xml"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/scripts/xfce4-screensaver.xml" \
  "$TARGET_HOME/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-screensaver.xml"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/scripts/xfce4-power-manager.xml" \
  "$TARGET_HOME/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-power-manager.xml"

# Theme: keep the Kali Linux default look. If a Windows 11 theme override is
# present, reset xsettings/xfwm4, wallpaper, and panel start icon to Kali.
install -o root -g root -m 0755 "$HERE/scripts/uu-reset-theme" /usr/local/bin/uu-reset-theme
install -o root -g root -m 0755 "$HERE/scripts/uu-set-theme" /usr/local/bin/uu-set-theme
install -o root -g root -m 0755 "$HERE/scripts/uu-anime-panel-bg" /usr/local/bin/uu-anime-panel-bg
# Old Win11-style autostarts (from earlier manual setups) re-apply their look
# on every login and can conflict with the Kali default theme / compositing off.
rm -f /etc/xdg/autostart/winlike-desktop.desktop /etc/xdg/autostart/xcompmgr.desktop
if grep -qiE 'Win11|windows11|win11-' \
    "$TARGET_HOME/.config/xfce4/xfconf/xfce-perchannel-xml/"*.xml 2>/dev/null; then
  /usr/local/bin/uu-reset-theme "$TARGET_USER" >/dev/null 2>&1 || true
fi

# logind: never idle-kill sessions
install -d /etc/systemd/logind.conf.d
install -o root -g root -m 0644 "$HERE/scripts/logind.conf.d/99-uu-no-idle.conf" /etc/systemd/logind.conf.d/99-uu-no-idle.conf
systemctl restart systemd-logind >/dev/null 2>&1 || true
# xrdp-sesman: keep disconnected/idle sessions
set_ini_key() { # file section key value
  local f="$1" section="$2" k="$3" v="$4"
  [ -f "$f" ] || return 0
  if grep -qE "^${k}=" "$f"; then
    sed -i "s|^${k}=.*|${k}=${v}|" "$f"
    return 0
  fi
  if grep -qE "^\[${section}\]" "$f"; then
    awk -v section="[$section]" -v kv="$k=$v" '
      !done && $0 == section { print; print kv; done=1; next }
      { print }
      END { if (!done) print kv }
    ' "$f" > "${f}.tmp" && mv "${f}.tmp" "$f"
  else
    printf '\n[%s]\n%s=%s\n' "$section" "$k" "$v" >> "$f"
  fi
}
if [ -f /etc/xrdp/sesman.ini ]; then
  set_ini_key /etc/xrdp/sesman.ini Sessions KillDisconnected false
  set_ini_key /etc/xrdp/sesman.ini Sessions DisconnectedTimeLimit 0
  set_ini_key /etc/xrdp/sesman.ini Sessions IdleTimeLimit 0
  systemctl restart xrdp-sesman >/dev/null 2>&1 || true
fi

echo "[7/8] enable services"
# Allow the target user to reboot/poweroff from UU Remote client actions.
install -d /etc/polkit-1/rules.d
sed "s/__TARGET_USER__/$TARGET_USER/g" "$HERE/scripts/49-uuyc-power.rules" \
  > /etc/polkit-1/rules.d/49-uuyc-power.rules
chmod 0644 /etc/polkit-1/rules.d/49-uuyc-power.rules
systemctl daemon-reload
# Hostname: JN-SLJ-xxx (random) if still default.
# LightDM can only share the greeter display with the user session when the
# hostname is the same as when the X server started. Set it before LightDM
# starts, then restart LightDM if it changed.
CUR_HOST=$(hostnamectl --static 2>/dev/null || hostname)
HOSTNAME_CHANGED=0
if [[ "$CUR_HOST" == "kali" || "$CUR_HOST" == "localhost" || -z "$CUR_HOST" ]]; then
  NEW_HOST="JN-SLJ-$((RANDOM%900+100))"
  hostnamectl set-hostname "$NEW_HOST" 2>/dev/null || true
  echo "$NEW_HOST" > /etc/hostname
  if grep -qE '^127\.0\.1\.1\b' /etc/hosts; then
    sed -i "s/^127\.0\.1\.1\b.*/127.0.1.1\t$NEW_HOST/" /etc/hosts
  else
    echo -e "127.0.1.1\t$NEW_HOST" >> /etc/hosts
  fi
  echo "hostname set: $NEW_HOST"
  HOSTNAME_CHANGED=1
fi
systemctl reset-failed lightdm >/dev/null 2>&1 || true
# Persistent Xvfb :0 (uu-xvfb.service) survives logout/login, so LightDM's
# greeter/session switches do not kill the display the UU host captures.
systemctl enable uu-xvfb.service >/dev/null 2>&1 || true
systemctl stop lightdm >/dev/null 2>&1 || true
systemctl reset-failed uu-xvfb.service >/dev/null 2>&1 || true
systemctl restart uu-xvfb.service >/dev/null 2>&1 || systemctl start uu-xvfb.service || true
for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
  [[ -S /tmp/.X11-unix/X0 ]] && break
  sleep 0.25
done
systemctl enable --now lightdm >/dev/null 2>&1 || systemctl restart lightdm
if [[ "${HOSTNAME_CHANGED:-0}" == 1 ]]; then
  systemctl restart lightdm >/dev/null 2>&1 || true
fi
systemctl enable --now uu-greeter-on-top.service >/dev/null 2>&1 || systemctl restart uu-greeter-on-top.service
systemctl enable --now uu-display-guard.service >/dev/null 2>&1 || systemctl restart uu-display-guard.service
loginctl enable-linger "$TARGET_USER" >/dev/null 2>&1 || true
# /run/user must be root:root 0755; otherwise systemd cannot create
# /run/user/<uid>, the user manager never starts, and the user-unit host
# can never run. Repair a stray ownership/mode before starting it.
if [[ -d /run/user ]]; then
  if [[ "$(stat -c '%u:%g' /run/user 2>/dev/null)" != "0:0" ||
        "$(stat -c '%a' /run/user 2>/dev/null)" != "755" ]]; then
    chown root:root /run/user 2>/dev/null || true
    chmod 0755 /run/user 2>/dev/null || true
  fi
else
  install -d -o root -g root -m 0755 /run/user 2>/dev/null || true
fi
systemctl start "user-runtime-dir@${TARGET_UID}.service" >/dev/null 2>&1 || true
systemctl start "user@${TARGET_UID}.service" >/dev/null 2>&1 || true
for _ in 1 2 3 4 5 6 7 8 9 10; do
  [[ -S "/run/user/$TARGET_UID/bus" ]] && break
  sleep 0.5
done
if [[ ! -S "/run/user/$TARGET_UID/bus" ]]; then
  echo "warning: user systemd untuk '$TARGET_USER' tidak aktif." >&2
  echo "         Perbaiki: chown root:root /run/user && chmod 0755 /run/user" >&2
  echo "         lalu: systemctl start user-runtime-dir@$TARGET_UID.service" >&2
fi
if systemctl --user -M "${TARGET_USER}@" status >/dev/null 2>&1; then
  systemctl --user -M "${TARGET_USER}@" daemon-reload >/dev/null 2>&1 || \
    echo "warning: gagal reload systemd user untuk '$TARGET_USER'." >&2
  if ! systemctl --user -M "${TARGET_USER}@" enable uuremote-native.service >/dev/null 2>&1; then
    echo "warning: gagal enable uuremote-native.service untuk '$TARGET_USER'." >&2
  elif ! systemctl --user -M "${TARGET_USER}@" restart --no-block uuremote-native.service >/dev/null 2>&1; then
    echo "warning: gagal restart uuremote-native.service untuk '$TARGET_USER'." >&2
  fi
else
  if ! runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" \
      sh -c 'systemctl --user daemon-reload && systemctl --user enable uuremote-native.service && systemctl --user restart --no-block uuremote-native.service'; then
    echo "warning: gagal mengaktifkan uuremote-native.service untuk '$TARGET_USER'." >&2
  fi
fi

echo "[8/8] tune host (h264/cpu, no-blank now) + command"
# Minecraft-style pixel font for the FPS overlay (OFL-1.1, bundled offline).
install -d -o root -g root -m 0755 /usr/local/share/fonts/uuyc
install -o root -g root -m 0644 "$HERE/assets/Monocraft.ttf" /usr/local/share/fonts/uuyc/Monocraft.ttf
install -d -o root -g root -m 0755 /usr/share/doc/uuyc-linux
install -o root -g root -m 0644 "$HERE/assets/Monocraft-OFL.txt" /usr/share/doc/uuyc-linux/Monocraft-OFL.txt
command -v fc-cache >/dev/null 2>&1 && fc-cache -f /usr/local/share/fonts/uuyc >/dev/null 2>&1 || true
install -o root -g root -m 0755 "$HERE/scripts/uuyc" /usr/local/bin/uuyc
install -o root -g root -m 0755 "$HERE/scripts/uuyc-activity" /usr/local/bin/uuyc-activity
install -o root -g root -m 0755 "$HERE/scripts/uuyc-overlay.py" /usr/local/bin/uuyc-overlay
install -o root -g root -m 0755 "$HERE/scripts/uuyc-mousecheck" /usr/local/bin/uuyc-mousecheck
# uuyc Linux app (login nomor HP / QR + device list) needs the signed helper.
install -o root -g root -m 0755 "$HERE/scripts/uuyc-login-phone.py" /usr/local/bin/uuyc-login-phone
install -o root -g root -m 0755 "$HERE/scripts/uuyc-gui.py" /usr/local/bin/uuyc-gui
# Old separate login entry is gone; one app does both logins.
rm -f /usr/share/applications/uuyc-login.desktop "$TARGET_HOME/Desktop/uuyc-login.desktop"
update-desktop-database /usr/share/applications >/dev/null 2>&1 || true

runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" uuremote-server set-codec h264 >/dev/null 2>&1 || true
runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" uuremote-server set-encoder cpu >/dev/null 2>&1 || true
if [[ "${UU_ENABLE_HYPRLAND:-0}" == 1 ]]; then
  /usr/local/bin/uuyc-enable-hyprland "$TARGET_USER"
fi
# apply no-blank to current display if present
if [ -S /tmp/.X11-unix/X0 ]; then
  runuser -u "$TARGET_USER" -- env DISPLAY=:0 xset s off s noblank -dpms >/dev/null 2>&1 || true
fi
pkill -9 -u "$TARGET_USER" -f xfce4-screensaver >/dev/null 2>&1 || true
pkill -9 -u "$TARGET_USER" -f light-locker >/dev/null 2>&1 || true

cat <<EOF

Done (user: $TARGET_USER).
- Buka client UU -> tampil layar login LightDM (pilih user / Other...), seperti Windows.
- Setelah logout, greeter tetap tampil (bisa login lagi via UU).
- Mic: aktifkan mic di client; pilih input "uu-remote-microphone" di Linux.
- Audio host->client: otomatis (Opus).
- Cek: systemctl is-active lightdm; systemctl --user -M ${TARGET_USER}@ is-active uuremote-native.service
- Window host (QR/ID): uuremote-server show
EOF

# Interactive login (QR / nomor HP guided) when running in a terminal.
DOCTOR_OUT=$(runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" uuremote-server doctor 2>&1 || true)
SIGNED_IN=$(printf '%s\n' "$DOCTOR_OUT" | awk '/signed in/{print $3; exit}')
if [ "$SIGNED_IN" = "true" ]; then
  :
elif [ "$SIGNED_IN" = "false" ]; then
  if [ -t 0 ] || [ -t 1 ]; then
    echo ""
    echo "=== Login UU ==="
    /usr/local/bin/uuyc login || true
  else
    echo ""
    echo "Belum login UU. Jalankan: uuyc login"
  fi
else
  echo ""
  echo "Status login UU belum bisa dipastikan (doctor gagal). Cek: uuyc status"
  printf '%s\n' "$DOCTOR_OUT" | tail -n 5
fi
