# Troubleshooting

## Client connects but takes very long / no desktop

The host may not have an available Wayland or X11 session. Check:

```bash
journalctl --user -u uuremote-native.service -n 50 --no-pager \
  | grep -iE 'x11_init|Desktop unavailable|ScreenCapture|Selected capture'
```

- `x11_init failed` / `Desktop unavailable` -> the host has no live display
  (often a stale `display.env` or a compositor that has not started). Restart
  it; `uu-host-run` waits for Wayland or X11, then selects the active backend:
  ```bash
  systemctl --user restart uuremote-native.service
  cat ~/.config/uuyc/display.env
  ```
- For Wayland, check that the service user can see its compositor socket and
  inspect the backend with `uuyc status`. Hyprland/wlroots use native capture;
  GNOME/Plasma use the desktop portal and require screen sharing permission.
- The XFCE autostart restarts the host on each login (`restart`, not
  `start`). Make sure `~/.config/autostart/uuremote-native.desktop` exists.
- *Headless mode is sticky*: the host does not retry X on its own. Restart the
  service once `:0` exists. See the section below.

## Host seems dead to `ps` / `pgrep`

The process re-execs itself; `comm` is `exe`. Use:

```bash
readlink /proc/*/exe 2>/dev/null | grep uuremote-server
systemctl --user status uuremote-native.service
```

## Installed from the .deb but the host never starts

`uuyc-linux` does not download the upstream binary. Install it once:

```bash
sudo /usr/share/uuyc/install.sh --host-only
```

Then check `systemctl --user is-active uuremote-native.service` and
`uuyc status`. If the user unit is missing, the package is not installed:
`dpkg -s uuyc-linux`.

## "codec is not supported by remote"

Force H.264 + CPU:

```bash
uuremote-server set-codec h264
uuremote-server set-encoder cpu
```

Then reconnect (takes effect on the next connection).

## Video laggy / low FPS

- `uuyc status` shows the last `fraction_lost` / RTT. High loss means the
  network path, not the VM.
- Disable xfwm4 compositing. The installer puts `uu-no-compositing.desktop`
  in autostart; apply now with `sudo /usr/local/bin/uu-no-compositing`.
- Force H.264/CPU as above; drop client quality.
- Check the encoder arguments the host really used:
  `grep video: ~/.cache/uuyc/ffmpeg.log | tail -1`. Values around
  `-b:v 600k -maxrate 800k -profile:v baseline` are the stock, soft result.
  `sudo uuyc tune on` enables a low-load profile (factor 1.5, cap 1.2 Mbps,
  `ultrafast`, baseline) for X11 and Wayland raw-video capture, then restarts
  the host. It also enables adaptive FPS for congestion. `sudo uuyc tune off`
  removes the shim and adaptive FPS setting.
  Only the shim in `/usr/local/lib/uuyc` changes; the user's own `ffmpeg`
  is untouched.
- If the shim is on and the link is slow, lower the quality in the client or
  edit `~/.config/systemd/user/uuremote-native.service.d/quality.conf`
  (`UUYC_VIDEO_FACTOR`, `UUYC_VIDEO_MAX_KBPS`, `UUYC_VIDEO_PRESET`) and restart
  the user unit.
- The packaged unit starts the host **without DISPLAY**, which can also cause
  slow/black video. Check `systemctl --user cat uuremote-native.service`
  contains `Environment=DISPLAY=:0`; re-run the installer if it does not.

### Stutter or freezes on a congested link

Check `uuyc status` for packet loss and RTT. Adaptive FPS is enabled by the
installed drop-in; the host reduces capture FPS when congestion persists.
CPU H.264 uses the encoder's 0.5 s GOP default so a lost prediction chain can
recover sooner. This may use a little more bandwidth than the previous 2 s
setting.

If RTT stays high without packet loss, the delay is likely in the network
route. Lower the selected quality in the client to reduce relay congestion.

## No system audio on the client

- Ensure `UU_AUDIO=1` in
  `~/.config/systemd/user/uuremote-native.service.d/microphone.conf`.
- Check the host logs for `Desktop audio started: opus 48k stereo`.
- Verify PipeWire default sink has audio (`pactl info`, `pactl list sinks`).

## Client microphone not reaching Linux apps

- `pactl` (PulseAudio client tool) must be installed. The host needs it to
  create the virtual microphone. Without it the log says
  `Remote microphone unavailable: pactl unavailable` and the client cannot
  enable the mic (`Remote microphone policy: value=0 supported=false`).
  Debian/Ubuntu/Kali: `sudo apt install pulseaudio-utils`.
  Arch: `sudo pacman -S libpulse`.
- Ensure `UU_MICROPHONE=1` and the service was restarted.
- In the app choose source **`uu-remote-microphone`**
  (`pactl list short sources` should list it).
- Enable the microphone toggle on the client side.

## Putar musik (YouTube) ke Discord / mic

`uu-session-defaults` menyiapkan output tambahan **`UU-Music-ke-Discord`**
(`uu-music-to-discord`), yaitu combine sink `uu-desktop-output` +
`uu-music-tap`, dengan `uu-music-tap.monitor` di-loopback ke
`uu-remote-mic-input` (sumber `uu-remote-microphone` yang dipakai Discord).

Cara pakai:

1. Di menu volume taskbar (tab **Output**), pilih **`UU-Music-ke-Discord`**.
   Pilihan ini tidak lagi ditimpa balik ke `UU-Desktop-Output`.
2. Putar lagu di browser (pastikan stream browser masuk ke output tersebut;
   kalau stream lama masih di sink sebelumnya, pindahkan lewat `pavucontrol`
   tab **Playback**).
3. Musik terdengar di Discord **dan** tetap ikut ke audio desktop client UU.
4. Pilih **`UU-Desktop-Output`** lagi di menu volume untuk berhenti berbagi
   musik ke Discord.

Selama `UU-Music-ke-Discord` aktif, playback Discord sendiri dipaksa tetap di
`uu-desktop-output` agar suara orang lain tidak balik lagi ke mic (echo).
`UU-Remote-Microphone-Input` tetap hanya untuk injeksi mic client, bukan output
yang disarankan.

Catatan: `UU-Music-ke-Discord` mengirim **semua** stream baru yang masuk ke
default sink. Untuk berbagi hanya satu aplikasi, pilih stream-nya di
`pavucontrol` → **Playback** dan arahkan ke `UU-Music-ke-Discord` sambil default
sink tetap `UU-Desktop-Output`.

## Service fails to start at boot / "host device tidak mau start"

The host needs a live X display. Common causes:

1. **`start-limit-hit`** — X was late, the unit failed 5 times and systemd
   stopped trying. The repo unit now sets `StartLimitIntervalSec=0` and waits
   for `:0`. Re-install the unit, then:
   ```bash
   systemctl --user daemon-reload
   systemctl --user reset-failed uuremote-native.service
   systemctl --user restart uuremote-native.service
   ```
2. **Packaged unit without `DISPLAY`** — `/home/<user>/.config/systemd/user/`
   must contain the repo unit (`Environment=DISPLAY=:0`), not the .deb one.
   Check: `systemctl --user cat uuremote-native.service`.
3. **Broken `/run/user`** — all `systemctl --user` calls fail, so the host
   cannot start and LightDM fails with `UnitAllocationFailed`:
   ```bash
   ls -ld /run/user            # must be root:root, mode 0755
   sudo chown root:root /run/user && sudo chmod 0755 /run/user
   sudo systemctl start user-runtime-dir@$(id -u).service
   sudo systemctl start user@$(id -u).service
   ```
   Then `systemctl --user status uuremote-native.service`.
4. **Headless mode is sticky** — if the host started with no X display, it
   stays terminal-only. Restart it after X exists:
   ```bash
   systemctl --user restart uuremote-native.service
   ```
   The autostart entry now uses `restart` (not `start`) so a new login replaces
   the old process.

If using the unit manually, import the env first:

```bash
systemctl --user import-environment DISPLAY XAUTHORITY
systemctl --user restart uuremote-native.service
```

## Daftar device kosong di viewer

Cek dulu dari terminal, tanpa GUI:

```bash
uuyc devices
```

Harus tampil nama, status, dan id device. Kalau daftar ini ada tetapi viewer
kosong, buka viewer lewat perintah (log ikut ditulis):

```bash
uuyc viewer
cat ~/.cache/uuyc/viewer.log
```

Penyebab umum: token akun kedaluwarsa (`uuyc login` ulang) atau viewer dibuka
sebelum login selesai (tutup lalu buka lagi).

## Klik "uuyc Linux" tidak membuka apa-apa

Jendela host dibuka di layar yang di-capture host. Bila Anda login di sesi
lain (mis. xrdp `:10`) sementara host ada di `:0`, jendelanya tidak terlihat.

```bash
uuyc status          # lihat "display host"
uuyc show            # pindah host ke $DISPLAY lalu buka jendela
uuyc display :0      # balik ke layar login
```

`uuyc show` menulis `~/.config/uuyc/display.env`. Drop-in
`uuremote-native-display.conf` memakai file itu, jadi capture dan jendela
ikut pindah. Autostart login memanggil `uu-follow-display`, dan LightDM
memanggil `uu-host-display-reset` setelah sesi berakhir.

## Dua entri "UU Remote Linux" di menu aplikasi

Paket vendor memasang dua launcher: *host* (`uuremote-server show`) dan
*viewer* (`uuremote-viewer ui`). Installer menandai keduanya
`NoDisplay=true` supaya yang tampil hanya **uuyc Linux**. Salinan asli
disimpan sebagai `*.orig-vendor` di `/usr/share/applications`.

## Login nomor HP: OTP tidak terkirim / kode ditolak

Versi lama hanya memberi panduan. Sekarang terminal benar-benar meminta OTP:

```bash
uuyc login 2
# atau
uuyc login-phone 62 8123456789
```

Alur: `POST /api/v1/security/mobile/code` (kirim SMS) → masukkan kode →
`POST /api/v1/login/by_mobile` → token + `csrf` disimpan ke
`~/.config/uuremote/config.json` → host di-restart.

Bila gagal:
- `nomor atau kode negara tidak valid`: nomor hanya angka, tanpa `0` depan,
  kode negara tanpa `+` (contoh `62`).
- `ditolak server ... 验证码错误`: kode salah/kedaluwarsa. Ulangi `uuyc login 2`.
- Tidak ada SMS masuk: pastikan nomor aktif dan bisa terima SMS luar negeri.
- `config tidak punya client_id/device_id`: jalankan `uuyc start` sekali dulu
  supaya host mendaftarkan device.

Cek hasil: `uuyc status` → `signed in true`.

## `uuyc login` selesai tetapi host tidak jalan

The token is only read when the host starts. `uuyc login` now restarts the
service after a successful QR scan. If it still fails, run `uuyc status`; a
`user systemd: OFFLINE` line points to the `/run/user` problem above.

`read` prompts used to abort the script on EOF (piped/non-interactive shell).
Prompts are now safe, and `uuyc login 1` skips the menu.

## Official uuyc hangs on splash

Known. Use the native host. The repack script exists only for reference.

## LightDM fails: "Seat seat0: Stopping; failed to start a greeter"

On Kali the packaged AppArmor profile for `/usr/sbin/lightdm-gtk-greeter` is
stricter than the greeter needs: it blocks `bwrap` (`profile transition not
found`, target `:glycin:bwrap`), GTK settings and xkb files, so the greeter
exits and LightDM gives `start-limit-hit`.

```bash
sudo apt-get install -y apparmor-utils
sudo aa-complain /usr/sbin/lightdm-gtk-greeter
sudo systemctl reset-failed lightdm
sudo systemctl start lightdm
```

Both installers do this automatically. Check: `systemctl is-active lightdm`
and `ls /tmp/.X11-unix/X0`.

## Login berhasil (pilih user `kali`) tapi tidak masuk desktop

Gejala: di layar pilih user LightDM, setelah autentikasi `kali` berhasil,
session terbuka (`loginctl`), tetapi yang tampil bukan desktop Kali (tanpa
panel / ikon / wallpaper). Di `~/.xsession-errors` ada
`Unable to create config dir /home/kali/.config/xfce4/xfwm4: Permission denied`
dan `xfce4-panel` / `xfdesktop` crash berulang.

Sebab: `~/.config/xfce4` (atau `~/.config/xfce4/xfconf`) dimiliki `root:root`.
Perintah `install -d -o user -g user path/ke/dir/terdalam` hanya mengubah
pemilik direktori terakhir; direktori induk yang ikut dibuat tetap milik root.
XFCE tidak bisa menulis konfigurasi panel/desktop saat login, jadi keduanya
keluar.

Cek:
```bash
ls -ld ~/.config/xfce4 ~/.config/xfce4/xfconf ~/.config/systemd
```

Perbaikan (juga otomatis saat menjalankan ulang installer):
```bash
sudo chown -R kali:kali /home/kali/.config/xfce4 /home/kali/.config/systemd
sudo ./install.sh          # atau: sudo /usr/share/uuyc/install.sh --host-only
```
Lalu logout dan login lagi (atau restart `xfce4-panel` dan `xfdesktop`).

## "Pilih user" / login screen (seperti Windows)

Setup (sekali):
```bash
sudo ./scripts/install-login-greeter.sh
```
- Menjalankan LightDM + Xvfb `:0` dengan greeter (daftar user / Other).
- UU host capture `:0`, jadi saat logout desktop, client tetap lihat layar login dan bisa masuk lagi.
- `xrdp` (:10) adalah sesi terpisah; gunakan UU untuk login ke `:0`.

## Device tidak muncul di daftar klien setelah login via CLI

Gejala: login nomor HP di terminal selesai, tetapi device Linux tidak ada di
daftar device klien UU (atau host log berisi `login token invalid or expired`).

Penyebab: token dari `POST /api/v1/login/by_mobile` ditolak server untuk device
ini (`code 1120`). Host tidak pernah online, jadi device tidak terdaftar.

Versi sekarang tidak lagi menyimpan token yang ditolak:

```bash
uuyc login-phone        # login SMS + langsung diperiksa server
uuyc check              # periksa token yang tersimpan
uuyc devices            # daftar device dari server
```

Bila `uuyc check` menjawab `Token无效或已过期`, login ulang. Bila token terus
ditolak, pakai login QR (`uuyc login 1`) — jalur QR memakai token yang sama
dengan host, jadi device langsung muncul.

Catatan diagnosa (kode/status saja, tanpa token): `~/.cache/uuyc/login.log`.

## Tidak bisa connect setelah logout sesi Kali

Gejala: sesi Kali (xrdp `:10`) ditutup, lalu klien UU gagal menyambung;
log host berisi `x11_init failed with code -1`.

Sebab: `~/.config/uuyc/display.env` masih menunjuk layar sesi yang sudah
hilang (`:10`). Logout xrdp tidak selalu memicu hook LightDM, jadi file itu
tidak kembali ke `:0`.

Perbaikan (sudah terpasang):
- `uu-host-run` (dipakai unit sebagai `ExecStart`) memilih sesi Wayland aktif
  terlebih dahulu, kemudian memilih layar X11 yang menjawab: nilai
  `display.env`, `:0`, lalu socket X lain. Hasil X11 ditulis ulang ke
  `display.env`.
- `uu-display-guard.service` (root, cek tiap 5 detik) memindahkan host ke
  `:0` bila socket layar di `display.env` hilang, mis. saat sesi berakhir.

Cek:
```bash
cat ~/.config/uuyc/display.env        # harus :0 saat di layar login
systemctl is-active uu-display-guard
systemctl --user status uuremote-native
```

## Setelah logout, jendela UU menutupi layar pilih user

Jendela host (`UU Remote Linux host (unofficial)` / tombol **Hide**) ada di
`:0`, sama dengan display greeter. `:0` tidak punya window manager, jadi
jendela yang di-map belakangan tampil di atas greeter. Env `UU_SHOW_WINDOW`
dan kunci `start_hidden` di `host_settings.json` tidak mematikan jendela itu.

Perbaikannya: service yang menaikkan greeter kembali tiap 2 detik.

```bash
sudo install -m 0755 scripts/uu-greeter-on-top.sh /usr/local/bin/uu-greeter-on-top
sudo install -m 0644 scripts/uu-greeter-on-top.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now uu-greeter-on-top
```

Cek: `systemctl is-active uu-greeter-on-top`, lalu screenshot `:0`.
Logika: `xdotool search --class lightdm-gtk-greeter` → `windowraise`.
Remote tetap melihat greeter karena greeter ada di tumpukan paling atas.
