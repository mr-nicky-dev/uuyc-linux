#!/usr/bin/env bash
# Setup LightDM + Xvfb :0 so UU shows a Windows-like login/user-selection screen.
# After logout, the greeter stays up and UU can log you back in (no "desktop unavailable").
set -euo pipefail
if [[ $EUID -ne 0 ]]; then echo "run as root (sudo $0)" >&2; exit 1; fi
TARGET_USER="${SUDO_USER:-${UU_TARGET_USER:-kali}}"
TARGET_UID="$(id -u "$TARGET_USER")"
HERE="$(cd "$(dirname "$0")" && pwd)"

apt-get install -y lightdm lightdm-gtk-greeter xvfb x11-utils accountsservice >/dev/null

install -o root -g root -m 0755 "$HERE/lightdm-xvfb" /usr/local/sbin/lightdm-xvfb
install -o root -g root -m 0644 "$HERE/50-uu-headless.conf" /etc/lightdm/lightdm.conf.d/50-uu-headless.conf
install -o root -g root -m 0755 "$HERE/uu-wait-x11" /usr/local/bin/uu-wait-x11

install -d -o "$TARGET_USER" -g "$TARGET_USER" /home/$(getent passwd "$TARGET_USER" | cut -d: -f1)/.config/systemd/user
# (unit path) copy unit for target user
TARGET_HOME="$(getent passwd "$TARGET_USER" | cut -d: -f6)"
install -d -o "$TARGET_USER" -g "$TARGET_USER" "$TARGET_HOME/.config/systemd/user"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/uuremote-native.service" "$TARGET_HOME/.config/systemd/user/uuremote-native.service"
install -d -o "$TARGET_USER" -g "$TARGET_USER" "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/uuremote-native-microphone.conf" "$TARGET_HOME/.config/systemd/user/uuremote-native.service.d/microphone.conf"
# harmless autostart safety net
install -d -o "$TARGET_USER" -g "$TARGET_USER" "$TARGET_HOME/.config/autostart"
install -o "$TARGET_USER" -g "$TARGET_USER" -m 0644 "$HERE/uuremote-native-autostart.desktop" "$TARGET_HOME/.config/autostart/uuremote-native.desktop"

systemctl daemon-reload
systemctl enable --now lightdm
loginctl enable-linger "$TARGET_USER"
runuser -u "$TARGET_USER" -- env XDG_RUNTIME_DIR="/run/user/$TARGET_UID" \
  sh -c 'systemctl --user daemon-reload; systemctl --user enable --now uuremote-native.service; systemctl --user restart uuremote-native.service' || true

echo "Done. Connect with UU client -> LightDM login screen (select user)."
echo "xrdp (:10) is a separate session; use UU for the :0 desktop."
