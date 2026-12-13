<p align="center"><img src="assets/uuyc-linux.png" width="96" alt="uuyc Linux logo"></p>

# uuyc Linux

Notes, installers, and fixes for running **UU远程 (NetEase UU Remote)** as a
*host* on Linux — tested on **Kali Rolling + XFCE over xrdp (X11)**.
The project name is **uuyc Linux**; the upstream protocol is UU Remote.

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

The menu entry **uuyc Linux** opens the *viewer* (device list, "This device"
card, remote assistance). `uuyc show` opens the host panel
(device ID / verification code) instead.

The desktop icon **uuyc Linux - Login nomor HP** (also `uuyc login-gui`)
opens a small window: country code, phone number, "Kirim kode SMS", then the
SMS code and "Masuk". It saves the token and restarts the host for you.

Commands: `uuyc login` (QR/phone, then starts the host), `uuyc login-gui`
(phone login window), `uuyc status` (service, display, account, packet loss),
`uuyc show`, `uuyc restart`, `uuyc logout`, `uuyc devices` (device list from
the server), `uuyc viewer` (open the viewer app).

## Quick install (one-shot)

```bash
curl -fsSL https://raw.githubusercontent.com/mr-nicky-dev/uuyc-linux/main/install.sh | sudo bash
```

Lokal (dari clone): `sudo ./install-all.sh`

Installs everything in one go: native host (`uu-remote-linux`), **LightDM + Xvfb :0**
login screen (user selection like Windows), two-way audio (mic+speaker), H.264/CPU,
and disables screensaver/idle blank so the session stays alive.

Then:

1. Login: `uuyc login` (scan the QR; the host starts after login).
   Or login with a phone number and SMS code: click the desktop icon
   **uuyc Linux - Login nomor HP**, or run `uuyc login-gui`, or use the
   terminal: `uuyc login 2`.
2. Or open the host window: `uuremote-server show`.
3. In the client enable **speaker** and **microphone**.
4. On Linux, pick **`UU-Remote-Microphone`** as the microphone if an app needs it.
5. Check health and lag: `uuyc status`.

## Repo layout

```
install-uuremote-native.sh        # native host installer
scripts/
  uuremote-native.service         # waits for :0, never gives up, h264/cpu
  uuremote-native-microphone.conf # systemd drop-in: UU_MICROPHONE=1 UU_AUDIO=1
  uuremote-native-tune.conf       # systemd drop-in: h264/cpu, 2 s GOP
  uuremote-native-autostart.desktop # restart host at every login
  uu-no-compositing.desktop       # autostart: compositing off at login
  xfce-no-compositing.sh          # disable xfwm4 compositing (helps latency)
  uuyc-linux.desktop              # launcher "uuyc Linux" (device list = viewer)
  uu-follow-display               # autostart: host ikut display sesi login
  uu-host-display-reset           # LightDM: host balik ke :0 setelah logout
  uuremote-native-display.conf    # drop-in: display host dari display.env
  uuyc-rename-window.py           # rename the host window title to "uuyc Linux"
  uu-greeter-on-top.sh            # keep the login screen above the host window
  uu-greeter-on-top.service       # systemd unit for the script above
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
- Host mengikuti layar yang dipakai: `uuyc show` pindah ke `$DISPLAY`
  (mis. sesi xrdp `:10`) dan `uuyc display :0` mengembalikannya ke layar login.
  Aturan ini juga dipasang di autostart login dan hook logout LightDM.
- Login nomor HP jalan dari terminal (`uuyc login 2`) dan dari jendela GTK
  (`uuyc login-gui`, ikon desktop "uuyc Linux - Login nomor HP"): minta OTP
  lewat SMS, tukar kode jadi token, lalu host di-restart. Butuh `python3`
  dengan `python3-gi`/GTK 3 (sudah ada di Kali XFCE).
- Jendela host UU (ID perangkat / QR) ikut tampil di `:0`. Tanpa window
  manager, jendela itu bisa menutupi layar login. Service `uu-greeter-on-top`
  menaikkan greeter kembali tiap 2 detik. Cek: `systemctl status uu-greeter-on-top`.
- Catatan: audio/mic/terminal milik akun yang menjalankan host (`kali`). Xvfb memakai `-ac` (akses X lokal; OK untuk VM single-tenant).
