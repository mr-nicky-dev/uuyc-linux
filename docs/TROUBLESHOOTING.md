# Troubleshooting

## Client connects but takes very long / no desktop

The host has no X display to capture. Check:

```bash
journalctl --user -u uuremote-native.service -n 50 --no-pager \
  | grep -iE 'x11_init|Desktop unavailable|ScreenCapture|Selected capture'
```

- `x11_init failed` / `Desktop unavailable` -> log into the Kali desktop
  (XFCE) so `:10` exists, then:
  ```bash
  systemctl --user restart uuremote-native.service
  ```
- The XFCE autostart already restarts the host on each login. Make sure
  `~/.config/autostart/uuremote-native.desktop` exists.

## Host seems dead to `ps` / `pgrep`

The process re-execs itself; `comm` is `exe`. Use:

```bash
readlink /proc/*/exe 2>/dev/null | grep uuremote-server
systemctl --user status uuremote-native.service
```

## "codec is not supported by remote"

Force H.264 + CPU:

```bash
uuremote-server set-codec h264
uuremote-server set-encoder cpu
```

Then reconnect (takes effect on the next connection).

## Video laggy / low FPS

- Disable xfwm4 compositing: `scripts/xfce-no-compositing.sh`.
- Force H.264/CPU as above; drop client quality.
- Expect high loss on double-NAT UDP relay; check host logs for
  `fraction_lost` / RTT.

## No system audio on the client

- Ensure `UU_AUDIO=1` in
  `~/.config/systemd/user/uuremote-native.service.d/microphone.conf`.
- Check the host logs for `Desktop audio started: opus 48k stereo`.
- Verify PipeWire default sink has audio (`pactl info`, `pactl list sinks`).

## Client microphone not reaching Linux apps

- Ensure `UU_MICROPHONE=1` and the service was restarted.
- In the app choose source **`UU-Remote-Microphone`**
  (`pactl list short sources` should list it).
- Enable the microphone toggle on the client side.

## Service fails to start at boot

The host needs the graphical session environment. Autostart (per login) is the
supported path; a system-level/early start has no DISPLAY. If using the user
unit manually, import the env first:

```bash
systemctl --user import-environment DISPLAY XAUTHORITY
systemctl --user restart uuremote-native.service
```

## Official uuyc hangs on splash

Known. Use the native host. The repack script exists only for reference.

## "Pilih user" / login screen (seperti Windows)

Setup (sekali):
```bash
sudo ./scripts/install-login-greeter.sh
```
- Menjalankan LightDM + Xvfb `:0` dengan greeter (daftar user / Other).
- UU host capture `:0`, jadi saat logout desktop, client tetap lihat layar login dan bisa masuk lagi.
- `xrdp` (:10) adalah sesi terpisah; gunakan UU untuk login ke `:0`.
