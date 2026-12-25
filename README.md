<p align="center"><img src="assets/uuyc-linux.png" width="96" alt="uuyc Linux logo"></p>

# uuyc Linux

Notes, installers, and fixes for running **UU远程 (NetEase UU Remote)** as a
*host* on Linux — tested on **Kali Rolling + XFCE (X11)** and **Arch Linux +
Hyprland (Wayland)**.
The project name is **uuyc Linux**; the upstream protocol is UU Remote.

Not affiliated with NetEase. No proprietary binaries are included in this repo;
the installer downloads the third-party native host from its upstream release.

## What works

- Native host **`uu-remote-linux`** (Rust) from
  [VallierDev/uu-remote-linux](https://github.com/VallierDev/uu-remote-linux)
  v0.2.85 (installer default; use `UU_REMOTE_VERSION` to override).
- X11/XFCE desktop capture and experimental Wayland capture (native wlroots or desktop portal, depending on compositor/plugin).
- Video forced to **H.264 + CPU encoder** (no VAAPI on this VM).
- **Two-way audio**:
  - host system audio -> client (Opus 48k stereo),
  - client microphone -> Linux virtual source **`uu-remote-microphone`**.
- Host auto-restarts on every XFCE login (survives RDP logout/login).

The **official uuyc 4.50 client is abandoned here**: it hangs on its splash
screen under XFCE/xrdp. A repack script is kept under `legacy/` for reference.

The menu entry and desktop icon **uuyc Linux** open one app (`uuyc app`):
- Not signed in: two tabs, **Nomor HP** (country code, number, SMS code) and
  **QR** (opens the QR window from the host).
- Signed in: the device list from the server, plus buttons for the vendor
  viewer, the host window, reload, and logout.

`uuyc show` opens the host panel (device ID / verification code).

Commands: `uuyc app` (the app window), `uuyc login` (QR/phone from the
terminal, then starts the host), `uuyc status` (service, display, account,
packet loss), `uuyc show`, `uuyc restart`, `uuyc logout`, `uuyc devices`,
`uuyc check` (apakah server menerima token login), `uuyc tune on|off|status`
(bitrate + profil video), `uuyc viewer` (open the viewer app).

## Quick install (one-shot)

```bash
curl -fsSL https://raw.githubusercontent.com/mr-nicky-dev/uuyc-linux/main/install.sh | sudo bash
```

Lokal (dari clone): `sudo ./install.sh`

### Paket .deb

Unduh dari [Releases](https://github.com/mr-nicky-dev/uuyc-linux/releases/latest), atau bangun sendiri:

```bash
./packaging/build-deb.sh                 # hasil: dist/uuyc-linux_<versi>_all.deb
sudo apt install ./dist/uuyc-linux_0.3.2_all.deb
```

Paket berisi semua file, unit systemd, ikon, dan aplikasi `uuyc Linux`.
Unit user dipasang ke `/etc/systemd/user`, jadi berlaku untuk semua akun.
Paket tidak mengunduh apa pun saat dipasang. Bila `uuremote-server` belum
ada, pesan setelah pemasangan menyuruh jalankan sekali:

```bash
sudo /usr/share/uuyc/install.sh --host-only
```

Cabut paket: `sudo apt remove uuyc-linux`. Berkas di `/etc` dan data akun
(`~/.config/uuremote`) tidak dihapus.

Installs everything in one go: native host (`uu-remote-linux`), **LightDM + Xvfb :0**
login screen (user selection like Windows), two-way audio (mic+speaker), H.264/CPU,
and disables screensaver/idle blank so the session stays alive.

Then:

1. Login: open **uuyc Linux** (desktop icon or menu) and pick **Nomor HP**
   (SMS code) or **QR**. From the terminal: `uuyc login` or `uuyc login 2`.
2. Or open the host window: `uuremote-server show`.
3. In the client enable **speaker** and **microphone**.
4. On Linux, pick **`uu-remote-microphone`** as the microphone if an app needs it.
5. To share local music (e.g. YouTube) into Discord, select
   **`UU-Music-ke-Discord`** in the taskbar volume menu; switch back to
   **`UU-Desktop-Output`** afterwards. See `docs/TROUBLESHOOTING.md`.
6. Check health and lag: `uuyc status`.

## Video quality and smooth playback

The host builds a fixed ffmpeg command from the client's quality request.
With no tuning that is about `-b:v 600k -maxrate 800k -preset superfast
-profile:v baseline`: soft text and blocky motion on a 1364x768 screen.

`uuyc tune on` installs a small `ffmpeg` shim for the host service only. It
handles both X11 `x11grab` and Wayland raw-video capture, keeps audio and
encoder probes unchanged, uses the CPU-light `ultrafast` preset, and caps the
video rate at 1.2 Mbps. The host also enables adaptive FPS on congested links.

```bash
sudo uuyc tune on       # apply and restart the host
sudo uuyc tune status   # show state + last video command
sudo uuyc tune off      # remove the FFmpeg shim
```

If the link is slow, the client still controls the target bitrate: pick a
lower quality there, or run `uuyc tune off`.

## Repo layout

```
install.sh                        # satu-satunya installer (lengkap / --host-only)
scripts/
  uuremote-native.service         # waits for X11/Wayland, never gives up
  uuremote-native-microphone.conf # systemd drop-in: UU_MICROPHONE=1 UU_AUDIO=1
  uuremote-native-tune.conf       # systemd drop-in: h264/cpu, adaptive FPS
  uuremote-native-quality.conf    # drop-in: ffmpeg shim di PATH (video quality)
  uu-session-defaults             # autostart: lock/blank off + audio routing (UU-Music-ke-Discord)
  uuyc-ffmpeg                     # shim: X11/Wayland, ultrafast, capped bitrate
  uuremote-native-autostart.desktop # restart host at every login
  uu-no-compositing.desktop       # autostart: compositing off at login
  xfce-no-compositing.sh          # disable xfwm4 compositing (helps latency)
  uuyc-linux.desktop              # launcher "uuyc Linux" (device list = viewer)
  uu-follow-display               # autostart: host ikut display sesi login
  uu-host-display-reset           # LightDM: host balik ke :0 setelah logout
  uu-host-run                     # start host di layar yang benar-benar hidup
  uu-display-guard                # root: pindah ke :0 bila layar sesi hilang
  uu-display-guard.service        # systemd unit untuk penjaga layar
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
packaging/
  build-deb.sh                    # bangun paket .deb (tanpa internet)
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
- Login ada di satu aplikasi GTK (`uuyc app`, ikon "uuyc Linux"): tab
  **Nomor HP** (OTP SMS) atau tab **QR**. Setelah masuk, halaman yang sama
  menampilkan daftar device dari server. Butuh `python3` dengan
  `python3-gi`/GTK 3 (sudah ada di Kali XFCE).
- Jendela host UU (ID perangkat / QR) ikut tampil di `:0`. Tanpa window
  manager, jendela itu bisa menutupi layar login. Service `uu-greeter-on-top`
  menaikkan greeter kembali tiap 2 detik. Cek: `systemctl status uu-greeter-on-top`.
- Catatan: audio/mic/terminal milik akun yang menjalankan host (`kali`). Xvfb memakai `-ac` (akses X lokal; OK untuk VM single-tenant).

### Hyprland di Arch Linux

Setelah memasang project, aktifkan sesi Hyprland anime di tty2 untuk pengguna desktop:

```sh
sudo uuyc-enable-hyprland NAMA_USER
```

Installer utama juga bisa mengaktifkannya sekaligus. Tentukan pengguna Arch karena nama default installer adalah `kali`:

```sh
sudo UU_TARGET_USER=NAMA_USER UU_ENABLE_HYPRLAND=1 ./install.sh
```

`uu-host-run` sekarang menunggu sesi grafis, lalu memilih Wayland bila tersedia dan X11 sebagai fallback. Hyprland memakai capture native; GNOME/Plasma memakai desktop portal; compositor lain mencoba backend Wayland native. Dukungan portal bergantung pada plugin portal dalam paket host dan persetujuan screen sharing desktop. `uuyc status` menampilkan backend aktif. Tema Sakura mencakup wallpaper yang berganti otomatis, notifikasi, Waybar, Wofi, Kitty, menu daya, dan Hyprlock. Konfigurasi memakai `hyprland.lua`. Pintasan: `Super+Enter` terminal, `Super+D` launcher, `Super+Q` tutup jendela, `Super+E` Thunar, `Super+B` Chromium, `Super+Shift+Q` menu daya, `Super+L` kunci layar.
