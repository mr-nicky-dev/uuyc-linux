#!/usr/bin/env bash
# Disable xfwm4 compositing; reduces latency for software-encoded remote video.
set -euo pipefail

RUN_USER="${SUDO_USER:-${USER:-kali}}"
RUN_UID="$(id -u "$RUN_USER")"
P="$(pgrep -u "$RUN_UID" -x xfce4-session | head -1 || true)"
BUS=""
if [[ -n "$P" && -r "/proc/$P/environ" ]]; then
  BUS="$(tr '\0' '\n' < "/proc/$P/environ" | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p')"
fi

export DISPLAY="${DISPLAY:-:10.0}"
export XAUTHORITY="${XAUTHORITY:-/home/$RUN_USER/.Xauthority}"
[[ -n "$BUS" ]] && export DBUS_SESSION_BUS_ADDRESS="$BUS"

xfconf-query -c xfwm4 -p /general/use_compositing -s false
echo "xfwm4 compositing disabled ($DISPLAY)"
