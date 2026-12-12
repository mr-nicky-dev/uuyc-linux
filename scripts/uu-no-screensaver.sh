# disable X screen blanking in UU remote sessions
[ -n "${DISPLAY:-}" ] && command -v xset >/dev/null 2>&1 && xset s off s noblank 2>/dev/null || true
