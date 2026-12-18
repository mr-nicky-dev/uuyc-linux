# Findings

Test environment: Kali Rolling (2026.x), x86_64 KVM guest, XFCE over
**xrdp** on `DISPLAY=:10.0`, PipeWire audio bridged from the xrdp PulseAudio
sink. No `/dev/dri/renderD128`, no `/dev/snd` hardware devices.

## Official client (abandoned)

- Package: NetEase `uuyc` 4.50.0.7156 (amd64). Depends on `libjpeg-turbo8`
  (Ubuntu name); repacking the control file to `libjpeg62-turbo` installs on
  Debian/Kali.
- Bundled Qt `qjpeg` plugin links `libjpeg.so.8`; extracted from an Ubuntu
  `libjpeg-turbo8` deb into `/opt/uuyc/lib` and loaded via `LD_LIBRARY_PATH`.
- The GUI shows its window only with software GL and compositing enabled, but
  consistently **hangs on `QSplashScreen`** and never reaches the login/main
  window on this XFCE/xrdp combo. Its service/socket start but the WebKit host
  does not become usable.
- Login endpoints were reachable from the VM (HTTP 405/422 are expected for
  wrong methods/payloads), so it was not a geo-block on the API itself.

## Native host (chosen)

- [VallierDev/uu-remote-linux](https://github.com/VallierDev/uu-remote-linux)
  v0.2.83, `.deb` sha256 verified. Binaries: `uuremote-server` (host),
  `uuremote-viewer` (experimental controller).
- Systemd **user** unit `uuremote-native.service`, `Restart=always`.
- The process re-execs `/proc/self/exe`, so its `comm` becomes `exe`.
  `ps -C uuremote-server` / `pgrep -f` do **not** match; use
  `readlink /proc/*/exe | grep uuremote-server`.
- `uuremote-server show` delegates to the running host (opens the window); it
  does not spawn a second instance.
- X11 backend is selected. Encoder defaults to CPU (no VAAPI).
- Login via QR works; the device appears in the UU account device list.

### Video

- Default/auto codec intermittently failed with
  `Video send: unable to start track, codec is not supported by remote`.
- Fix: force **H.264** and **CPU** encoder:
  ```
  uuremote-server set-codec h264
  uuremote-server set-encoder cpu
  ```
  These write host settings and notify the running host; effective on the next
  connection.

### Audio (two-way)

- Enabled with `UU_MICROPHONE=1` and `UU_AUDIO=1` via a systemd drop-in.
- Host -> client: `Desktop audio started: opus 48k stereo`.
- Client -> host: a virtual source **`UU-Remote-Microphone`** (and sink
  `uu-remote-mic-input`, monitor `uu-remote-mic-input.monitor`) is created,
  48 kHz stereo, pinned Pulse stream.
  Logs: `Remote microphone policy: value=1 supported=true error=0`,
  `Remote microphone virtual input ready`, `Remote microphone playback`.
- The client mic is intentionally **not** looped to the Linux speakers: UU
  captures the default sink monitor, so looping would echo back to the client.
  To make it audible locally, route the virtual source to a dedicated capture
  sink and loop that to speakers (see below).

### X11 lifecycle / "client takes forever to connect"

- When the Kali X session ends (logging out of the RDP desktop), the X server
  goes away, the host loses capture, and it restarts via `Restart=always`.
- If it restarts while X is still down it logs
  `x11_init failed with code -1`, `Desktop unavailable`, and keeps running in
  a terminal/file-tools-only mode — **without retrying X**. The client then
  sees the host but no desktop and appears to hang while connecting.
- Fix: restart the host once X is back. The XFCE autostart now does
  `systemctl --user restart uuremote-native.service` (not `start`) on every
  login, after `import-environment DISPLAY XAUTHORITY`.
- Logging out of the *UU client* is harmless; only losing the *desktop* X
  session removes the shareable display.

### Service startup pitfalls (found in practice)

- The `.deb` user unit has **no `Environment=DISPLAY=:0`** and
  `WantedBy=graphical-session.target`. XFCE does not always reach that target,
  and without DISPLAY the host starts headless. The repo unit
  (`/home/<user>/.config/systemd/user/uuremote-native.service`) overrides it.
- `Restart=always` plus a failing `ExecStartPre` hits systemd's start limit
  (`start-limit-hit`), after which the service never starts again. Fixed with
  `StartLimitIntervalSec=0` and a 180 s X wait.
- Headless mode is sticky: "Desktop connection ignored: headless mode". The
  host does not re-init X by itself, so the login autostart must use
  `systemctl --user restart`, not `start`.
- A `/run/user` directory owned by the wrong UID makes every user manager fail
  (`/run/user/1000/bus` missing), LightDM greeter sessions fail with
  `pam_systemd ... UnitAllocationFailed`, and the host cannot start.

### Video tuning

- The old service forced `UU_VIDEO_GOP_SECONDS=2`. CPU/FFmpeg now uses the
  upstream 0.5 s default to recover sooner after packet loss; no override is
  installed.
- `UU_VIDEO_CODEC` / `UU_VIDEO_ENCODER` are read at start, so they belong in
  the unit/drop-in as well as `host_settings.json`.
- `UU_VIDEO_FPS_ADAPT=1` enables the upstream congestion governor. When loss
  persists after bitrate has fallen to 800 kbps, it steps capture FPS down and
  raises it again after the link recovers.
- Compositing off is now installed as an XFCE autostart entry
  (`uu-no-compositing.desktop`); the old script was never wired in.

### Network

- Media relay behind double NAT (libvirt + cloud) showed high loss
  (`fraction_lost` up to ~98%, high NACK, RTT 0.5–1.8 s). This is the UU UDP
  relay, not the VM CPU. H.264/CPU + compositor off made it usable.
- A WireGuard/Tailscale overlay to the client did not produce a direct path
  (relayed via DERP), so it was not a fix here.

### Phone login (SMS OTP)

- The host binary only ships QR login (`/api/v1/login/by_qrcode`). It has no
  SMS or OTP code path, so `uuyc login 2` used to just print instructions.
- The API does accept phone login. Found by probing (all signed):
  - `POST /api/v1/security/mobile/code` `{country_code,mobile,type:"login"}`
  - `POST /api/v1/login/by_mobile` `{country_code,mobile,code}` → `token`
    (JWT with `csrf` claim) + `user_id`
- Request signing: `x-param-sign = hex(HMAC-SHA256(key, METHOD + path +
  sorted("name=value" joined with "&") over the `x-param-*` headers + raw
  JSON body))`. The key `alWiSzXZTLu3WfFnw13uBru3` is a constant inside the
  official client (same for all users). Verified against captured requests.
- `scripts/uuyc-login-phone.py` implements send + verify and writes
  `token`, `user_id`, `csrf` into `~/.config/uuremote/config.json` (0600).
  The host reads the token only at start, so `uuyc` restarts the service.
- Tested end to end against a local mock (wrong code retries, good code saves
  the token). Real SMS to a live number was not sent from here.
- The viewer app cannot take extra buttons (it is a closed vendor binary), so
  the project has its own window: `scripts/uuyc-gui.py` (GTK 3), installed as
  `uuyc-gui` and opened by the single entry **uuyc Linux** (`uuyc app`).
  It shows two login tabs - **Nomor HP** (OTP SMS, worker thread) and **QR**
  (runs `uuremote-server login`, then checks the config) - and, when a token
  exists, a **Device** page with the server list plus buttons for the viewer,
  the host window, reload, and logout. It runs `uuyc restart` after a login.
  The SMS helper is found as `uuyc-login-phone` or next to the script
  (`UU_PHONE_HELPER` wins). WM_CLASS is `uuyc-linux`, set with
  `GLib.set_prgname`, and the desktop entry matches it with `StartupWMClass`.

### Branding: "uuyc Linux"

- The project name is **uuyc Linux**. UU Remote stays as the name of the
  upstream protocol and the NetEase app.
- The host window title comes from a string inside the vendor binary
  (`UU Remote Linux host (unofficial)`). `scripts/uuyc-rename-window.py`
  replaces it with `uuyc Linux` in place (NUL padded, same file size) and
  keeps a backup at `/usr/local/share/uuyc/uuremote-server.orig`.
- The launcher `uuyc Linux` (`scripts/uuyc-linux.desktop`) runs `uuyc viewer`
  (device list). `uuyc show` opens the host panel.
- The icon `assets/uuyc-linux.png` is the blue propeller + Tux artwork from
  `~/Downloads` (1254x1254, transparent background, stored as-is). The
  installer makes 48/128/256 px copies in `hicolor` with ImageMagick.
- The titlebar and taskbar icon come from the window itself, not the desktop
  file: the viewer asks for icon name `uu-remote-linux`, which the package
  ships as `/usr/share/icons/hicolor/scalable/apps/uu-remote-linux.svg`.
  The installer overwrites that SVG with `assets/uuyc-linux.svg` (the same
  PNG embedded as base64) and keeps the vendor file at
  `/usr/local/share/uuyc/uu-remote-linux.svg.orig`. Run
  `gtk-update-icon-cache -f -t /usr/share/icons/hicolor` after the change and
  restart the viewer; the panel keeps the old icon in memory until then.

### Host display follows the session

- The host window is drawn by the host process, on the host's own `DISPLAY`.
  A second `uuremote-server show` does not open a window on another display:
  it asks the running host, so nothing appears outside the host display.
  (A second host process does run on another display, but it steals the
  signaling session and logs `another assist host uses this config`.)
- Fix: the unit loads `~/.config/uuyc/display.env` after its
  `Environment=DISPLAY=:0`, so a file value wins. `uuyc display :10` writes it
  and restarts the service; `uuyc show` does that automatically when
  `$DISPLAY` differs from the host display.
- Lifecycle: XFCE autostart runs `uu-follow-display` (host follows the login
  session), LightDM `session-cleanup-script` runs `uu-host-display-reset`
  (host goes back to `:0` for the login screen).
- Bug found: logging out of the xrdp session (`:10`) does not always reach
  LightDM, so `display.env` stayed at `:10`. The X socket was gone and every
  remote connect failed with `x11_init failed with code -1`.
- Fix 1: the unit's `ExecStart` is `uu-host-run`. It picks the first display
  that answers (`display.env`, then `:0`, then any local X socket), writes it
  back to `display.env`, and execs the host on it.
- Fix 2: `uu-display-guard.service` (root loop, 5 s) checks the socket named
  in `display.env`; if it is gone, it runs `uuyc display :0`, which restarts
  the host on the login screen.

### Phone login token rejected by the server (June 2026 issue)

- Symptom: `uuyc login-phone` printed success, but the host log said
  `login token invalid or expired` and the device never appeared in the
  client device list.
- Cause: the token returned by `POST /api/v1/login/by_mobile` was rejected by
  the authenticated endpoints (`code 1120`, `Token无效或已过期`) on this
  device, so the host could not create a room and stayed offline.
- The CLI used to save the token without checking it. It now calls
  `/api/v1/user/info` with the new token before saving, and refuses a token
  the server rejects. `uuyc check` repeats the check later.
- Request headers now match the official client: `x-param-rel`, `x-param-opr`,
  `x-param-system-id` and `x-param-user-id` are signed, the query string is
  part of the signed path, and the `nrd_access_token` cookie is sent.
- Diagnostics (status and API code only, no tokens): `~/.cache/uuyc/login.log`.
- If a fresh token is still rejected, use QR login: it issues the token in the
  same flow the host uses, so the device binds and appears right away.
- The vendor package installs two launchers (host and viewer). Both are set
  to `NoDisplay=true`; only "uuyc Linux" stays in the menu.

### Greeter vs host window (same display)

- The host process (`uuremote-server`, user service) opens its own window
  (device ID, verification code, QR) on `DISPLAY=:0`. That is the same display
  used by the LightDM greeter.
- `:0` has no window manager, so whichever window is mapped last is on top.
  After logout the host window can cover the greeter, so the user list looks
  gone (the remote client sees the host panel instead of the login box).
- Tested and rejected: `UU_SHOW_WINDOW=0` / `=false` (window still mapped),
  and `"start_hidden": true` in `~/.config/uuremote/host_settings.json`
  (no effect). The binary has no CLI flag to run the host without a window.
- Fixed with `uu-greeter-on-top.service`: a root loop that raises the
  viewable `lightdm-gtk-greeter` window every 2 s (`xdotool windowraise`).
  Capture keeps working: the greeter is simply the top window.

## Echo-free local monitoring (optional)

If you want the client mic audible on the Linux side without echoing back:

1. Point UU capture at a dedicated sink instead of the speaker monitor
   (e.g. `UU_AUDIO_SOURCE=<sink>.monitor`).
2. `pw-loopback` the `uu-remote-mic-input.monitor` (or the virtual source)
   into that sink / the speakers as needed.

Not enabled by default.

## Video quality: why the default picture is soft

- The host does not take bitrate from a config file. It reads the viewer's
  quality request and starts one ffmpeg per connection. Stock arguments on
  this machine: `-framerate 30 -c:v libx264 -preset superfast -tune
  zerolatency -profile:v baseline -threads 4 -maxrate 800k -bufsize 800k
  -b:v 600k -fps_mode vfr`.
- 600 kbps at 1364x768 leaves too few bits for text, and `baseline` turns
  off CABAC (roughly 10-15% worse compression at the same size).
- `UU_VIDEO_GOP_SECONDS`, `UU_VIDEO_CODEC`, `UU_VIDEO_ENCODER`,
  `UU_DISPLAY_FPS` and `UU_VIDEO_FPS_ADAPT` are the only video knobs the
  binary reads from the environment. There is no bitrate/preset/profile
  setting. `strings` shows the command is built from constants plus the
  viewer request.
- The initial shim only recognized `x11grab`, so it had no effect on the
  Hyprland Wayland pipeline (`-f rawvideo -i pipe:0`). The updated shim handles
  both desktop inputs, uses `ultrafast`/H.264 baseline, scales the requested
  video rate by 1.5 up to 1.2 Mbps, and leaves audio and capability probes
  unchanged. This trades some fine detail for lower CPU load and less pressure
  on a weak network.
- Verified: the shim is used by the service (`~/.cache/uuyc/ffmpeg.log`),
  and a manual run of the X11 pipeline produced a valid H.264 Main stream
  (`ffprobe`: `codec_name=h264 profile=Main 1364x768`). The updated Wayland
  matcher/profile has not been measured on the live VM yet.
- Revert at any time: `sudo uuyc tune off` (removes the drop-in, restarts
  the host).
