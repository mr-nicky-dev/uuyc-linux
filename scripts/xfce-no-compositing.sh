#!/usr/bin/env bash
# Disable xfwm4 compositing; reduces latency for software-encoded remote video.
# Works from an XFCE autostart (normal user) and from sudo (drops to $SUDO_USER).
set -euo pipefail

RUN_USER="${SUDO_USER:-${USER:-$(id -un)}}"

# If started as root by hand, re-run as the desktop user with its env.
if [[ ${EUID:-$(id -u)} -eq 0 && "$RUN_USER" != "root" && -z "${UU_NO_COMPOSITING_CHILD:-}" ]]; then
  RUN_HOME="$(getent passwd "$RUN_USER" | cut -d: -f6)"
  ARGS=(
    "HOME=$RUN_HOME"
    "UU_NO_COMPOSITING_CHILD=1"
  )
  [[ -n "${DISPLAY:-}" ]] && ARGS+=("DISPLAY=$DISPLAY")
  [[ -n "${XAUTHORITY:-}" ]] && ARGS+=("XAUTHORITY=$XAUTHORITY")
  [[ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]] && ARGS+=("DBUS_SESSION_BUS_ADDRESS=$DBUS_SESSION_BUS_ADDRESS")
  exec runuser -u "$RUN_USER" -- env "${ARGS[@]}" bash "$0" "$@"
fi

RUN_UID="$(id -u "$RUN_USER")"

# Find the session bus from a running xfce4-session if not inherited.
if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]]; then
  P="$(pgrep -u "$RUN_UID" -x xfce4-session | head -1 || true)"
  if [[ -n "$P" && -r "/proc/$P/environ" ]]; then
    DBUS_SESSION_BUS_ADDRESS="$(tr '\0' '\n' < "/proc/$P/environ" | sed -n 's/^DBUS_SESSION_BUS_ADDRESS=//p')"
    export DBUS_SESSION_BUS_ADDRESS
  fi
fi

# Use the caller's display when it is alive; otherwise prefer :0 (LightDM/Xvfb).
display_alive() {
  local n="${1#:}"
  n="${n%%.*}"
  [[ -n "$n" && -S "/tmp/.X11-unix/X$n" ]]
}
if ! display_alive "${DISPLAY:-}"; then
  for d in :0 :10 :11 :1; do
    if display_alive "$d"; then DISPLAY="$d"; break; fi
  done
  if ! display_alive "${DISPLAY:-}"; then
    first="$(ls /tmp/.X11-unix 2>/dev/null | sed -n 's/^X//p' | head -1)"
    [[ -n "$first" ]] && DISPLAY=":$first"
  fi
fi
export DISPLAY

if [[ -z "${XAUTHORITY:-}" && -f "${HOME:-/home/$RUN_USER}/.Xauthority" ]]; then
  export XAUTHORITY="${HOME:-/home/$RUN_USER}/.Xauthority"
fi

if ! command -v xfconf-query >/dev/null 2>&1; then
  echo "xfconf-query tidak ada; compositing dibiarkan." >&2
  exit 0
fi

if xfconf-query -c xfwm4 -p /general/use_compositing >/dev/null 2>&1; then
  xfconf-query -c xfwm4 -p /general/use_compositing -s false
else
  xfconf-query -c xfwm4 -p /general/use_compositing -n -t bool -s false
fi
echo "xfwm4 compositing disabled ($DISPLAY)"
