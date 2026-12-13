#!/bin/bash
# Keep the LightDM greeter above other X clients on the shared Xvfb (:0).
# The UU Remote host window (device ID / QR) maps on :0 and can cover the
# login screen after logout, so the user list is hidden. There is no window
# manager on :0, so new windows stack above the greeter. We raise it back.
set -u

DISPLAY="${DISPLAY:-:0}"
INTERVAL="${UU_GREETER_TOP_INTERVAL:-2}"
XNUM="${DISPLAY#:}"
XNUM="${XNUM%%.*}"

while :; do
  if [ -S "/tmp/.X11-unix/X${XNUM}" ]; then
    for wid in $(DISPLAY="$DISPLAY" xdotool search --class 'lightdm-gtk-greeter' 2>/dev/null); do
      state=$(DISPLAY="$DISPLAY" xwininfo -id "$wid" 2>/dev/null | awk -F': ' '/Map State/{print $2}')
      if [ "$state" = "IsViewable" ]; then
        DISPLAY="$DISPLAY" xdotool windowraise "$wid" >/dev/null 2>&1
      fi
    done
  fi
  sleep "$INTERVAL"
done
