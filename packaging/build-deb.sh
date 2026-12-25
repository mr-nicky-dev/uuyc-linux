#!/usr/bin/env bash
# Build uuyc-linux_<version>_all.deb from this repository.
#
#   ./packaging/build-deb.sh            # writes dist/uuyc-linux_*.deb
#   VERSION=0.3.1 ./packaging/build-deb.sh
#
# The package is offline-safe: it installs our files and units but does NOT
# download the upstream host binary. When uuremote-server is missing the
# post-install script prints the one command that fetches it.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
VERSION="${VERSION:-${UUYC_VERSION:-0.3.2}}"
OUT="${OUT:-$ROOT/dist}"
NAME="uuyc-linux"
PKG="${NAME}_${VERSION}_all.deb"

[ -f "$ROOT/assets/uuyc-linux.png" ] || { echo "error: assets/uuyc-linux.png tidak ada" >&2; exit 1; }

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
D="$WORK/pkg"

install_file() { # mode  src  dst
  install -D -m "$1" "$2" "$D$3"
}

echo "[1/5] files"
for f in uuyc uuyc-gui.py uuyc-login-phone.py uuyc-rename-window.py \
         uu-host-run uu-display-guard uu-greeter-on-top.sh uu-wait-x11 \
         xfce-no-compositing.sh uu-follow-display uu-host-display-reset uuyc-activity uuyc-overlay.py uuyc-mousecheck \
         uu-reset-theme uu-set-theme uu-anime-panel-bg; do
  case "$f" in
    uuyc-gui.py)          target=/usr/local/bin/uuyc-gui ;;
    uuyc-login-phone.py)  target=/usr/local/bin/uuyc-login-phone ;;
    uuyc-overlay.py)      target=/usr/local/bin/uuyc-overlay ;;
    uuyc-rename-window.py) target=/usr/local/bin/uuyc-rename-window ;;
    uu-greeter-on-top.sh) target=/usr/local/bin/uu-greeter-on-top ;;
    xfce-no-compositing.sh) target=/usr/local/bin/uu-no-compositing ;;
    *)                    target="/usr/local/bin/${f}" ;;
  esac
  install_file 0755 "$ROOT/scripts/$f" "$target"
done
# Anime Sakura theme files (hypr, waybar, wofi, kitty, mako, wallpapers, xfce CSS)
install -d "$D/usr/share/uuyc/themes/anime-sakura"
cp -a "$ROOT/themes/anime-sakura/." "$D/usr/share/uuyc/themes/anime-sakura/"
install -D -m 0644 "$ROOT/themes/anime-sakura/xfce/notifyd/gtk.css" "$D/usr/share/themes/AnimeSakura/xfce-notify-4.0/gtk.css"
install_file 0755 "$ROOT/scripts/lightdm-xvfb" /usr/local/sbin/lightdm-xvfb
install_file 0755 "$ROOT/scripts/uu-session-defaults" /usr/local/bin/uu-session-defaults
install_file 0755 "$ROOT/scripts/uuyc-ffmpeg" /usr/local/lib/uuyc/ffmpeg
install_file 0644 "$ROOT/scripts/uuremote-native-quality.conf" /usr/local/lib/uuyc/uuremote-native-quality.conf

# User units live in /etc/systemd/user so every account gets them without a
# per-home install step.
install_file 0644 "$ROOT/scripts/uuremote-native.service" /etc/systemd/user/uuremote-native.service
for c in microphone tune display quality; do
  install_file 0644 "$ROOT/scripts/uuremote-native-$c.conf" \
    "/etc/systemd/user/uuremote-native.service.d/$c.conf"
done
install -d "$D/etc/systemd/user/default.target.wants"
ln -s ../uuremote-native.service "$D/etc/systemd/user/default.target.wants/uuremote-native.service"

install_file 0644 "$ROOT/scripts/uu-greeter-on-top.service" /etc/systemd/system/uu-greeter-on-top.service
install_file 0644 "$ROOT/scripts/uu-xvfb.service" /etc/systemd/system/uu-xvfb.service
# The guard needs a user name; postinst fills the template.
install_file 0644 "$ROOT/scripts/uu-display-guard.service" /usr/share/uuyc/uu-display-guard.service.tmpl
# Polkit rule template: allow target user to reboot/poweroff from UU client.
install_file 0644 "$ROOT/scripts/49-uuyc-power.rules" /usr/share/uuyc/49-uuyc-power.rules.tmpl

install_file 0644 "$ROOT/scripts/50-uu-headless.conf" /etc/lightdm/lightdm.conf.d/50-uu-headless.conf
install_file 0644 "$ROOT/scripts/logind.conf.d/99-uu-no-idle.conf" /etc/systemd/logind.conf.d/99-uu-no-idle.conf
install_file 0644 "$ROOT/scripts/uu-no-screensaver.sh" /etc/profile.d/uu-no-screensaver.sh
install_file 0644 "$ROOT/scripts/uuyc-linux.desktop" /usr/share/applications/uuyc-linux.desktop

install_file 0644 "$ROOT/scripts/uuremote-native-autostart.desktop" /etc/xdg/autostart/uuremote-native.desktop
for d in uu-no-screensaver uu-no-compositing; do
  install_file 0644 "$ROOT/scripts/$d.desktop" "/etc/xdg/autostart/$d.desktop"
done
# Note: /etc/xdg/autostart/xfce4-screensaver.desktop belongs to the
# xfce4-screensaver package, so we do not ship it. uu-no-screensaver.sh
# stops the screensaver instead.
# The XFCE profile XMLs are copied per user by uu-session-defaults; the
# /etc version belongs to the xfce4-* packages.
install_file 0644 "$ROOT/scripts/xfce4-screensaver.xml" /usr/share/uuyc/xfconf/xfce4-screensaver.xml
install_file 0644 "$ROOT/scripts/xfce4-power-manager.xml" /usr/share/uuyc/xfconf/xfce4-power-manager.xml

install_file 0755 "$ROOT/install.sh" /usr/share/uuyc/install.sh

echo "[2/5] icons"
for size in 48 128 256; do
  install -d "$D/usr/share/icons/hicolor/${size}x${size}/apps"
  if command -v convert >/dev/null 2>&1; then
    convert "$ROOT/assets/uuyc-linux.png" -resize "${size}x${size}" \
      "$D/usr/share/icons/hicolor/${size}x${size}/apps/uuyc-linux.png"
  else
    cp "$ROOT/assets/uuyc-linux.png" "$D/usr/share/icons/hicolor/${size}x${size}/apps/uuyc-linux.png"
  fi
  chmod 0644 "$D/usr/share/icons/hicolor/${size}x${size}/apps/uuyc-linux.png"
done
install_file 0644 "$ROOT/assets/uuyc-linux.svg" /usr/share/icons/hicolor/scalable/apps/uuyc-linux.svg
install_file 0644 "$ROOT/assets/Monocraft.ttf" /usr/local/share/fonts/uuyc/Monocraft.ttf
install_file 0644 "$ROOT/assets/Monocraft-OFL.txt" /usr/share/doc/uuyc-linux/Monocraft-OFL.txt

echo "[3/5] copyright + control"
install_file 0644 "$ROOT/README.md" /usr/share/doc/uuyc-linux/README.md
install_file 0644 "$ROOT/docs/TROUBLESHOOTING.md" /usr/share/doc/uuyc-linux/TROUBLESHOOTING.md
if [ -f "$ROOT/LICENSE" ]; then
  install_file 0644 "$ROOT/LICENSE" /usr/share/doc/uuyc-linux/copyright
  cat >> "$D/usr/share/doc/uuyc-linux/copyright" <<'EOF'

Monocraft font (assets/Monocraft.ttf) by Idrees Hassan is licensed under
the SIL Open Font License 1.1; see Monocraft-OFL.txt in this directory.
EOF
fi

SIZE="$(du -sk "$D" | cut -f1)"
mkdir -p "$D/DEBIAN"
cat > "$D/DEBIAN/control" <<EOF
Package: $NAME
Version: $VERSION
Section: net
Priority: optional
Architecture: all
Installed-Size: $SIZE
Depends: bash, python3, python3-gi, gir1.2-gtk-3.0, ffmpeg, libopus0, pulseaudio-utils, x11-utils, xdotool, curl, ca-certificates, lightdm, lightdm-gtk-greeter, xvfb, accountsservice
Recommends: imagemagick, apparmor-utils, xfce4-session, xfce4-power-manager
Suggests: xrdp
Maintainer: mr-nicky-dev <210649914+mr-nicky-dev@users.noreply.github.com>
Homepage: https://github.com/mr-nicky-dev/uuyc-linux
Description: uuyc Linux - UU Remote host with phone/QR login
 Turns a Kali/Debian desktop into a UU Remote host. Ships the host units,
 the uuyc Linux app (phone number or QR login), the login screen on :0,
 display guards, the audio/mic setup and the video quality tuning.
 .
 The upstream uuremote-server binary comes from its own release package;
 run /usr/share/uuyc/install.sh --host-only once to fetch it.
EOF

echo "[4/5] maintainer scripts"
cat > "$D/DEBIAN/postinst" <<'POSTINST'
#!/bin/sh
set -u

# Register the bundled Minecraft-style pixel font for the FPS overlay.
if command -v fc-cache >/dev/null 2>&1; then
  fc-cache -f /usr/local/share/fonts/uuyc >/dev/null 2>&1 || true
fi

find_user() {
  if [ -n "${UUYC_TARGET_USER:-}" ]; then echo "$UUYC_TARGET_USER"; return 0; fi
  getent passwd | awk -F: '$3 >= 1000 && $3 < 65534 && $6 ~ /^\/home\// {print $1; exit}'
}

USER_NAME="$(find_user || true)"

systemctl daemon-reload >/dev/null 2>&1 || true

# Kali ships an AppArmor profile that stops the greeter before it starts.
if [ -f /etc/apparmor.d/lightdm-gtk-greeter ] && command -v aa-complain >/dev/null 2>&1; then
  aa-complain /usr/sbin/lightdm-gtk-greeter >/dev/null 2>&1 || true
fi

if [ -n "$USER_NAME" ]; then
  sed "s/__TARGET_USER__/$USER_NAME/g" /usr/share/uuyc/uu-display-guard.service.tmpl \
    > /etc/systemd/system/uu-display-guard.service 2>/dev/null || true
  chmod 0644 /etc/systemd/system/uu-display-guard.service 2>/dev/null || true
  if [ -f /usr/share/uuyc/49-uuyc-power.rules.tmpl ]; then
    sed "s/__TARGET_USER__/$USER_NAME/g" /usr/share/uuyc/49-uuyc-power.rules.tmpl \
      > /etc/polkit-1/rules.d/49-uuyc-power.rules 2>/dev/null || true
    chmod 0644 /etc/polkit-1/rules.d/49-uuyc-power.rules 2>/dev/null || true
  fi
  systemctl daemon-reload >/dev/null 2>&1 || true
  # /run/user must be root:root 0755; otherwise systemd cannot create
  # /run/user/<uid> and the user-unit host never starts.
  if [ -d /run/user ]; then
    if [ "$(stat -c '%u:%g' /run/user 2>/dev/null)" != "0:0" ] || \
       [ "$(stat -c '%a' /run/user 2>/dev/null)" != "755" ]; then
      chown root:root /run/user 2>/dev/null || true
      chmod 0755 /run/user 2>/dev/null || true
    fi
  else
    install -d -o root -g root -m 0755 /run/user 2>/dev/null || true
  fi
  USER_UID="$(id -u "$USER_NAME" 2>/dev/null || true)"
  loginctl enable-linger "$USER_NAME" >/dev/null 2>&1 || true
  if [ -n "$USER_UID" ]; then
    systemctl start "user-runtime-dir@${USER_UID}.service" >/dev/null 2>&1 || true
    systemctl start "user@${USER_UID}.service" >/dev/null 2>&1 || true
  fi
fi

if [ -n "$USER_NAME" ]; then
  USER_HOME="$(getent passwd "$USER_NAME" 2>/dev/null | cut -d: -f6)"
  # install -d -o user leaves intermediate parents root-owned; XFCE then cannot
  # write its config and panel/xfdesktop crash after LightDM login.
  if [ -n "$USER_HOME" ]; then
    for dir in .config/xfce4/xfconf/xfce-perchannel-xml \
               .config/systemd/user/uuremote-native.service.d \
               .config/autostart .config/uuyc; do
      cur="$USER_HOME"
      oldIFS="$IFS"; IFS=/
      for part in $dir; do
        cur="$cur/$part"
        install -d -o "$USER_NAME" -g "$USER_NAME" -m 0755 "$cur" 2>/dev/null || true
      done
      IFS="$oldIFS"
    done
    find "$USER_HOME/.config" -maxdepth 6 ! -user "$USER_NAME" \
      -exec chown -h "$USER_NAME:$USER_NAME" {} + 2>/dev/null || true
  fi
  if [ -n "$USER_HOME" ] && grep -qiE 'Win11|windows11|win11-' "$USER_HOME/.config/xfce4/xfconf/xfce-perchannel-xml/"*.xml 2>/dev/null; then
    /usr/local/bin/uu-reset-theme "$USER_NAME" >/dev/null 2>&1 || true
  fi
fi
# Old Win11-style autostarts re-apply their look on every login.
rm -f /etc/xdg/autostart/winlike-desktop.desktop /etc/xdg/autostart/xcompmgr.desktop
systemctl enable uu-xvfb.service >/dev/null 2>&1 || true
systemctl enable --now uu-greeter-on-top.service >/dev/null 2>&1 || true
if [ -n "$USER_NAME" ]; then
  systemctl enable --now uu-display-guard.service >/dev/null 2>&1 || true
fi

# Branding: our icon replaces the viewer's "uu-remote-linux" SVG, the vendor
# host entry is hidden and its viewer is relabelled.
brand_svg=/usr/share/icons/hicolor/scalable/apps/uu-remote-linux.svg
if [ -f "$brand_svg" ]; then
  install -d /usr/local/share/uuyc
  [ -f /usr/local/share/uuyc/uu-remote-linux.svg.orig ] || \
    cp "$brand_svg" /usr/local/share/uuyc/uu-remote-linux.svg.orig
  cp /usr/share/icons/hicolor/scalable/apps/uuyc-linux.svg "$brand_svg" 2>/dev/null || true
fi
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
gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
systemctl try-restart systemd-logind >/dev/null 2>&1 || true

if ! command -v uuremote-server >/dev/null 2>&1; then
  cat <<EOF

uuyc Linux terpasang, tetapi binary host uuremote-server belum ada.
Jalankan sekali (butuh internet):

  sudo /usr/share/uuyc/install.sh --host-only

Lalu login akun:

  uuyc login        (atau: buka aplikasi "uuyc Linux")

EOF
else
  cat <<EOF

uuyc Linux terpasang.
  - Aplikasi : menu "uuyc Linux" atau perintah: uuyc app
  - Status   : uuyc status
  - Login    : uuyc login

EOF
fi
POSTINST

cat > "$D/DEBIAN/prerm" <<'PRERM'
#!/bin/sh
set -u
if [ "$1" = remove ] || [ "$1" = purge ]; then
  systemctl disable --now uu-xvfb.service >/dev/null 2>&1 || true
  systemctl disable --now uu-greeter-on-top.service >/dev/null 2>&1 || true
  systemctl disable --now uu-display-guard.service >/dev/null 2>&1 || true
fi
exit 0
PRERM

cat > "$D/DEBIAN/postrm" <<'POSTRM'
#!/bin/sh
set -u
if [ "$1" = remove ] || [ "$1" = purge ]; then
  rm -f /etc/systemd/system/uu-display-guard.service
  systemctl daemon-reload >/dev/null 2>&1 || true
  update-desktop-database /usr/share/applications >/dev/null 2>&1 || true
  gtk-update-icon-cache -f -t /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi
exit 0
POSTRM

chmod 0755 "$D/DEBIAN/postinst" "$D/DEBIAN/prerm" "$D/DEBIAN/postrm"

echo "[5/5] build"
mkdir -p "$OUT"
dpkg-deb --build --root-owner-group "$D" "$OUT/$PKG" >/dev/null
echo "ok: $OUT/$PKG"
echo "pasang: sudo apt install $OUT/$PKG"
