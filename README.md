# uuyc-linux-port

Notes, installers, and fixes for running **UU远程 (NetEase UU Remote)** as a
*host* on Linux — tested on **Kali Rolling + XFCE over xrdp (X11)**.

Not affiliated with NetEase. No proprietary binaries are included in this repo;
the installer downloads the third-party native host from its upstream release.

## What works

- Native host **`uu-remote-linux`** (Rust) from
  [VallierDev/uu-remote-linux](https://github.com/VallierDev/uu-remote-linux)
  v0.2.83.
- X11/XFCE desktop capture, client controls the Linux desktop.
- Video forced to **H.264 + CPU encoder** (no VAAPI on this VM).
- **Two-way audio**:
  - host system audio -> client (Opus 48k stereo),
  - client microphone -> Linux virtual source **`UU-Remote-Microphone`**.
- Host auto-restarts on every XFCE login (survives RDP logout/login).

The **official uuyc 4.50 client is abandoned here**: it hangs on its splash
screen under XFCE/xrdp. A repack script is kept under `legacy/` for reference.

## Quick install (one-shot)

```bash
curl -fsSL https://raw.githubusercontent.com/mr-nicky-dev/uuyc-linux/main/install.sh | sudo bash
```

Lokal (dari clone): `sudo ./install-all.sh`

Installs everything in one go: native host (`uu-remote-linux`), **LightDM + Xvfb :0**
login screen (user selection like Windows), two-way audio (mic+speaker), H.264/CPU,
and disables screensaver/idle blank so the session stays alive.

Then:

1. Open the host window: `uuremote-server show`
2. Scan the QR with the UU client (or enter the device ID).
3. In the client enable **speaker** and **microphone**.
4. On Linux, pick **`UU-Remote-Microphone`** as the microphone if an app needs it.

## Repo layout

```
install-uuremote-native.sh        # native host installer
scripts/
  uuremote-native-microphone.conf # systemd drop-in: UU_MICROPHONE=1 UU_AUDIO=1
  uuremote-native-autostart.desktop
  xfce-no-compositing.sh          # disable xfwm4 compositing (helps latency)
legacy/
  repack-uuyc-official.sh         # repack NetEase uuyc deb (libjpeg fix)
  uuyc-launch                     # launcher for the official client
docs/
  FINDINGS.md                     # what was tested and why
  TROUBLESHOOTING.md              # common failures + fixes
```

## Notes

- The host needs a **live X session**. If you log out of the Kali desktop,
  there is no screen to share. The XFCE autostart restarts the host on the next
  login, so re-login and reconnect.
- Logging out of the *UU client* is harmless; logging out of the *Kali desktop*
  removes the display.
- Audio anti-echo: the client mic is **not** looped back to the Linux speakers
  on purpose (UU captures the default sink monitor). See `docs/FINDINGS.md`
  if you want the client mic audible locally.

## License

No license chosen yet. Add one before publishing (e.g. MIT for the scripts).

## Layar pilih user / login (seperti Windows)
Agar saat logout UU tidak "bingung/no desktop" dan bisa pilih user untuk login:
```bash
sudo ./scripts/install-login-greeter.sh
```
- Menjalankan **LightDM** di **Xvfb `:0`** (greeter dengan daftar user / *Other...*).
- Host UU capture `:0` → setelah logout, client tetap melihat layar login dan bisa masuk lagi.
- **xrdp `:10`** tetap terpisah (sesi cadangan). Gunakan UU untuk desktop `:0`.
- Catatan: audio/mic/terminal milik akun yang menjalankan host (`kali`). Xvfb memakai `-ac` (akses X lokal; OK untuk VM single-tenant).
