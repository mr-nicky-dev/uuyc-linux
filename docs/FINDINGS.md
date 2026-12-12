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

### Network

- Media relay behind double NAT (libvirt + cloud) showed high loss
  (`fraction_lost` up to ~98%, high NACK, RTT 0.5–1.8 s). This is the UU UDP
  relay, not the VM CPU. H.264/CPU + compositor off made it usable.
- A WireGuard/Tailscale overlay to the client did not produce a direct path
  (relayed via DERP), so it was not a fix here.

## Echo-free local monitoring (optional)

If you want the client mic audible on the Linux side without echoing back:

1. Point UU capture at a dedicated sink instead of the speaker monitor
   (e.g. `UU_AUDIO_SOURCE=<sink>.monitor`).
2. `pw-loopback` the `uu-remote-mic-input.monitor` (or the virtual source)
   into that sink / the speakers as needed.

Not enabled by default.
