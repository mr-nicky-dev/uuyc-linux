#!/bin/bash
# Keep the LightDM greeter above other X clients on its shared Xvfb display.
# LightDM may allocate a display other than :0. Find the display by looking
# for the greeter window, since xrdp can have its own X server at the same time.
set -u

INTERVAL="${UU_GREETER_TOP_INTERVAL:-2}"

while :; do
  for s in /tmp/.X11-unix/X*; do
    [ -S "$s" ] || continue
    display=":${s##*X}"
    windows="$(DISPLAY="$display" xdotool search --class 'lightdm-gtk-greeter' 2>/dev/null || true)"
    [ -n "$windows" ] || continue
    for wid in $windows; do
      state=$(DISPLAY="$display" xwininfo -id "$wid" 2>/dev/null | awk -F': ' '/Map State/{print $2}')
      if [ "$state" = "IsViewable" ]; then
        DISPLAY="$display" xdotool windowraise "$wid" >/dev/null 2>&1
      fi
    done
  done
  sleep "$INTERVAL"
done
