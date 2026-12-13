#!/usr/bin/env python3
"""uuyc Linux - login pakai nomor HP (kode OTP lewat SMS).

Jendela kecil GTK: isi kode negara + nomor, minta kode, masukkan kode dari SMS.
Setelah berhasil, token disimpan ke config host dan service host di-restart,
jadi device langsung online lagi.

Cara pakai:
  uuyc login-gui          (dari terminal)
  menu aplikasi "uuyc Linux - Login nomor HP"

Butuh helper uuyc-login-phone.py (dipasang install-all.sh).
"""

import os
import shutil
import subprocess
import sys
import threading

import gi

gi.require_version("Gtk", "3.0")
from gi.repository import GLib, Gtk, Pango  # noqa: E402

TITLE = "uuyc Linux - Login nomor HP"


def helper_path():
    h = os.environ.get("UU_PHONE_HELPER")
    if h:
        return h
    h = shutil.which("uuyc-login-phone")
    if h:
        return h
    here = os.path.dirname(os.path.abspath(__file__))
    return os.path.join(here, "uuyc-login-phone.py")


def uuyc_path():
    return shutil.which("uuyc") or "/usr/local/bin/uuyc"


def run(cmd):
    """Jalankan perintah, kembalikan (ok, gabungan stdout+stderr)."""
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=120)
    except Exception as exc:  # noqa: BLE001
        return False, str(exc)
    out = (p.stdout or "") + (p.stderr or "")
    return p.returncode == 0, out.strip()


class LoginWindow(Gtk.Window):
    def __init__(self):
        super().__init__(title=TITLE)
        self.set_border_width(18)
        self.set_default_size(420, -1)
        self.set_position(Gtk.WindowPosition.CENTER)
        try:
            icon = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                                "..", "assets", "uuyc-linux.png")
            if os.path.exists(icon):
                self.set_icon_from_file(icon)
            else:
                self.set_icon_name("uuyc-linux")
        except Exception:  # noqa: BLE001
            pass

        grid = Gtk.Grid(column_spacing=10, row_spacing=10)
        self.add(grid)

        head = Gtk.Label()
        head.set_markup("<b>Masuk dengan nomor HP</b>")
        head.set_xalign(0)
        grid.attach(head, 0, 0, 4, 1)

        hint = Gtk.Label(label="Kode OTP dikirim lewat SMS ke nomor ini.")
        hint.set_xalign(0)
        hint.get_style_context().add_class("dim-label")
        grid.attach(hint, 0, 1, 4, 1)

        cc = Gtk.Label(label="Kode negara", xalign=0)
        grid.attach(cc, 0, 2, 1, 1)
        self.cc_entry = Gtk.Entry()
        self.cc_entry.set_text("62")
        self.cc_entry.set_width_chars(4)
        self.cc_entry.set_max_length(4)
        grid.attach(self.cc_entry, 1, 2, 1, 1)

        num = Gtk.Label(label="Nomor HP", xalign=0)
        grid.attach(num, 2, 2, 1, 1)
        self.num_entry = Gtk.Entry()
        self.num_entry.set_placeholder_text("81234567890")
        self.num_entry.set_width_chars(18)
        self.num_entry.connect("activate", lambda *_: self.on_send())
        grid.attach(self.num_entry, 3, 2, 1, 1)

        self.send_btn = Gtk.Button(label="Kirim kode SMS")
        self.send_btn.connect("clicked", lambda *_: self.on_send())
        grid.attach(self.send_btn, 0, 3, 4, 1)

        otp = Gtk.Label(label="Kode SMS", xalign=0)
        grid.attach(otp, 0, 4, 1, 1)
        self.code_entry = Gtk.Entry()
        self.code_entry.set_placeholder_text("6 angka")
        self.code_entry.set_width_chars(10)
        self.code_entry.set_max_length(10)
        self.code_entry.set_sensitive(False)
        self.code_entry.connect("activate", lambda *_: self.on_login())
        grid.attach(self.code_entry, 1, 4, 3, 1)

        self.login_btn = Gtk.Button(label="Masuk")
        self.login_btn.set_sensitive(False)
        self.login_btn.connect("clicked", lambda *_: self.on_login())
        grid.attach(self.login_btn, 0, 5, 2, 1)

        close_btn = Gtk.Button(label="Tutup")
        close_btn.connect("clicked", lambda *_: self.destroy())
        grid.attach(close_btn, 2, 5, 2, 1)

        self.status = Gtk.Label(label="")
        self.status.set_xalign(0)
        self.status.set_line_wrap(True)
        self.status.set_line_wrap_mode(Pango.WrapMode.WORD_CHAR)
        self.status.set_max_width_chars(60)
        grid.attach(self.status, 0, 6, 4, 1)

        self.number = None
        self.connect("destroy", Gtk.main_quit)
        self.show_all()

    # -- helpers ---------------------------------------------------------
    def set_status(self, text, error=False):
        self.status.set_markup(
            ("<span foreground='#c01c28'>%s</span>" if error else "%s") % text)

    def busy(self, on):
        for w in (self.send_btn, self.login_btn, self.cc_entry, self.num_entry):
            w.set_sensitive(not on)
        if not on:
            self.login_btn.set_sensitive(self.code_entry.get_text().strip() != "")

    def phone(self):
        cc = "".join(self.cc_entry.get_text().split()).lstrip("+") or "62"
        num = self.num_entry.get_text().replace(" ", "").replace("-", "")
        num = num[1:] if num.startswith("0") else num
        return cc, num

    # -- actions ---------------------------------------------------------
    def on_send(self):
        cc, num = self.phone()
        if not num.isdigit() or len(num) < 6:
            self.set_status("Nomor HP belum benar. Contoh: 81234567890.", True)
            return
        self.number = (cc, num)
        self.set_status("Mengirim kode ke +%s %s ..." % (cc, num))
        self.busy(True)

        def work():
            ok, out = run([helper_path(), "send",
                           "--country-code", cc, "--mobile", num])
            GLib.idle_add(self.after_send, ok, out)

        threading.Thread(target=work, daemon=True).start()

    def after_send(self, ok, out):
        self.busy(False)
        if ok:
            self.set_status("Kode terkirim. Masukkan kode dari SMS.")
            self.code_entry.set_sensitive(True)
            self.code_entry.grab_focus()
        else:
            self.set_status("Gagal minta kode. %s" % (out or ""), True)
        return False

    def on_login(self):
        code = "".join(self.code_entry.get_text().split())
        if not self.number:
            self.set_status("Kirim kode SMS dulu.", True)
            return
        if not code:
            self.set_status("Kode masih kosong.", True)
            return
        cc, num = self.number
        self.set_status("Memeriksa kode ...")
        self.busy(True)
        self.code_entry.set_sensitive(False)

        def work():
            ok, out = run([helper_path(), "login",
                           "--country-code", cc, "--mobile", num, "--code", code])
            if ok:
                ok2, out2 = run([uuyc_path(), "restart"])
                return GLib.idle_add(self.after_login, ok, out, ok2, out2)
            return GLib.idle_add(self.after_login, ok, out, False, "")

        threading.Thread(target=work, daemon=True).start()

    def after_login(self, ok, out, restarted, out_restart):
        self.busy(False)
        self.code_entry.set_sensitive(True)
        if ok:
            msg = "Login berhasil. Device siap dipakai."
            if not restarted:
                msg += " Restart host manual: uuyc restart"
            self.set_status(msg)
            self.login_btn.set_sensitive(False)
            GLib.timeout_add(1800, self.destroy)
        else:
            self.set_status("Kode salah atau kedaluwarsa. Coba lagi.", True)
            self.code_entry.grab_focus()
        return False


def main():
    win = LoginWindow()
    win.present()
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())
