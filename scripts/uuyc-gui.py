#!/usr/bin/env python3
"""uuyc Linux - satu jendela: login (nomor HP / QR) + daftar device.

Halaman "Masuk" punya dua tab:
  - Nomor HP: kode OTP lewat SMS (helper uuyc-login-phone, REST bersign).
  - QR: membuka jendela QR dari host (uuremote-server login), lalu di cek.

Setelah masuk, jendela pindah ke halaman "Device": daftar device dari server,
tombol buka viewer, tombol jendela host, dan tombol keluar akun.

Dipakai dari ikon "uuyc Linux" (Exec: uuyc app) atau `uuyc app` di terminal.
"""

import json
import os
import shutil
import subprocess
import sys
import threading

import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gdk, GLib, Gtk, Pango  # noqa: E402

TITLE = "uuyc Linux"
CONFIG = os.path.expanduser("~/.config/uuremote/config.json")


# ---------------------------------------------------------------- utilities
def helper_path():
    h = os.environ.get("UU_PHONE_HELPER")
    if h:
        return h
    h = shutil.which("uuyc-login-phone")
    if h:
        return h
    here = os.path.dirname(os.path.abspath(__file__))
    return os.path.join(here, "uuyc-login-phone.py")


def uuyc_cmd():
    return shutil.which("uuyc") or "/usr/local/bin/uuyc"


def run(cmd, timeout=120, input_text=None):
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout,
                           input=input_text)
    except Exception as exc:  # noqa: BLE001
        return False, str(exc)
    return p.returncode == 0, ((p.stdout or "") + (p.stderr or "")).strip()


def load_config():
    try:
        with open(CONFIG) as f:
            return json.load(f)
    except Exception:  # noqa: BLE001
        return {}


def signed_in():
    d = load_config()
    return bool(d.get("token")) and bool(d.get("user_id"))


def account_label():
    d = load_config()
    for key in ("account_name", "mobile", "account"):
        if d.get(key):
            return str(d[key])
    uid = d.get("user_id")
    return ("akun %s" % uid) if uid else ""


# ------------------------------------------------------------------- window
class App(Gtk.Window):
    def __init__(self):
        super().__init__(title=TITLE)
        self.set_border_width(18)
        self.set_default_size(560, -1)
        self.set_position(Gtk.WindowPosition.CENTER)
        self._icon()
        self._apply_css()

        self.number = None          # (kode negara, nomor) setelah kirim OTP
        self._qr_proc = None

        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        self.add(box)

        self.stack = Gtk.Stack()
        self.stack.set_transition_type(Gtk.StackTransitionType.SLIDE_LEFT_RIGHT)
        box.pack_start(self.stack, True, True, 0)

        self.stack.add_named(self._build_login(), "login")
        self.stack.add_named(self._build_devices(), "devices")

        self.show_all()
        self.refresh()
        self.connect("destroy", self._on_destroy)

    def _apply_css(self):
        css = b"""
        window { background: #f6f8fb; color: #1f2d3d; }
        label { color: #1f2d3d; }
        .title { font-size: 20px; font-weight: 700; color: #1f2d3d; }
        .subtitle { color: #5f6b7a; }
        .card { background: #ffffff; border: 1px solid #d9e1ea; border-radius: 10px; padding: 12px; }
        .status { padding: 4px 2px; color: #1f2d3d; }
        button { color: #1f2d3d; }
        button.suggested { background: #2d7ff9; color: #ffffff; border-radius: 8px; padding: 6px 10px; }
        button.suggested label { color: #ffffff; }
        button.suggested:hover { background: #1f6fe0; }
        button.danger { color: #b42318; }
        notebook header tabs tab { padding: 4px 10px; }
        """
        provider = Gtk.CssProvider()
        provider.load_from_data(css)
        screen = Gdk.Screen.get_default()
        Gtk.StyleContext.add_provider_for_screen(
            screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )

    def _icon(self):
        try:
            here = os.path.dirname(os.path.abspath(__file__))
            p = os.path.normpath(os.path.join(here, "..", "assets", "uuyc-linux.png"))
            if os.path.exists(p):
                self.set_icon_from_file(p)
            else:
                self.set_icon_name("uuyc-linux")
        except Exception:  # noqa: BLE001
            pass

    def _on_destroy(self, *_):
        if self._qr_proc and self._qr_proc.poll() is None:
            self._qr_proc.terminate()
        Gtk.main_quit()

    # -------------------------------------------------------- login page
    def _build_login(self):
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)

        head = Gtk.Label(label="Masuk ke uuyc Linux")
        head.set_xalign(0)
        head.get_style_context().add_class("title")
        page.pack_start(head, False, False, 0)

        hint = Gtk.Label(label="Pilih cara masuk: nomor HP, atau scan QR.")
        hint.set_xalign(0)
        hint.get_style_context().add_class("subtitle")
        page.pack_start(hint, False, False, 0)

        nb = Gtk.Notebook()
        nb.set_margin_top(6)
        nb.append_page(self._page_phone(), Gtk.Label(label="Nomor HP"))
        nb.append_page(self._page_qr(), Gtk.Label(label="QR"))
        page.pack_start(nb, True, True, 0)

        self.login_status = Gtk.Label(label="")
        self.login_status.set_xalign(0)
        self.login_status.set_line_wrap(True)
        self.login_status.set_line_wrap_mode(Pango.WrapMode.WORD_CHAR)
        self.login_status.set_max_width_chars(64)
        self.login_status.get_style_context().add_class("status")
        page.pack_start(self.login_status, False, False, 0)
        return page

    def _page_phone(self):
        g = Gtk.Grid(column_spacing=8, row_spacing=8, border_width=10)

        g.attach(Gtk.Label(label="Kode negara", xalign=0), 0, 0, 1, 1)
        self.cc_entry = Gtk.Entry()
        self.cc_entry.set_text("62")
        self.cc_entry.set_width_chars(4)
        self.cc_entry.set_max_length(4)
        g.attach(self.cc_entry, 1, 0, 1, 1)

        g.attach(Gtk.Label(label="Nomor HP", xalign=0), 2, 0, 1, 1)
        self.num_entry = Gtk.Entry()
        self.num_entry.set_placeholder_text("81234567890")
        self.num_entry.set_width_chars(16)
        self.num_entry.connect("activate", lambda *_: self.on_send())
        g.attach(self.num_entry, 3, 0, 1, 1)

        self.send_btn = Gtk.Button(label="Kirim kode SMS")
        self.send_btn.connect("clicked", lambda *_: self.on_send())
        g.attach(self.send_btn, 0, 1, 4, 1)

        g.attach(Gtk.Label(label="Kode SMS", xalign=0), 0, 2, 1, 1)
        self.code_entry = Gtk.Entry()
        self.code_entry.set_placeholder_text("6 angka")
        self.code_entry.set_width_chars(10)
        self.code_entry.set_max_length(10)
        self.code_entry.set_sensitive(False)
        self.code_entry.connect("activate", lambda *_: self.on_login())
        g.attach(self.code_entry, 1, 2, 3, 1)

        self.login_btn = Gtk.Button(label="Masuk dengan nomor")
        self.login_btn.set_sensitive(False)
        self.login_btn.get_style_context().add_class("suggested")
        self.login_btn.connect("clicked", lambda *_: self.on_login())
        g.attach(self.login_btn, 0, 3, 4, 1)

        return g

    def _page_qr(self):
        b = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8, border_width=10)

        txt = Gtk.Label()
        txt.set_markup(
            "1. Klik <b>Tampilkan QR</b>.\n"
            "2. Buka app UU Remote di HP, lalu scan QR itu.\n"
            "3. Jendela ini pindah sendiri ke daftar device.")
        txt.set_xalign(0)
        txt.set_line_wrap(True)
        b.pack_start(txt, False, False, 0)

        row = Gtk.Box(spacing=8)
        self.qr_btn = Gtk.Button(label="Tampilkan QR")
        self.qr_btn.get_style_context().add_class("suggested")
        self.qr_btn.connect("clicked", lambda *_: self.on_qr())
        row.pack_start(self.qr_btn, False, False, 0)
        self.qr_check = Gtk.Button(label="Sudah scan, cek")
        self.qr_check.set_sensitive(False)
        self.qr_check.connect("clicked", lambda *_: self.check_qr())
        row.pack_start(self.qr_check, False, False, 0)
        b.pack_start(row, False, False, 0)

        self.qr_info = Gtk.Label(label="")
        self.qr_info.set_xalign(0)
        self.qr_info.set_line_wrap(True)
        self.qr_info.set_max_width_chars(60)
        b.pack_start(self.qr_info, False, False, 0)
        return b

    # ------------------------------------------------------ devices page
    def _build_devices(self):
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)

        self.acc_label = Gtk.Label(label="uuyc Linux")
        self.acc_label.set_xalign(0)
        self.acc_label.get_style_context().add_class("title")
        page.pack_start(self.acc_label, False, False, 0)

        self.acc_sub = Gtk.Label(label="")
        self.acc_sub.set_xalign(0)
        self.acc_sub.get_style_context().add_class("subtitle")
        page.pack_start(self.acc_sub, False, False, 0)

        frame = Gtk.Frame(label=" Device di akun ini ")
        frame.get_style_context().add_class("card")
        self.dev_label = Gtk.Label()
        self.dev_label.set_xalign(0)
        self.dev_label.set_yalign(0)
        self.dev_label.set_margin_top(6)
        self.dev_label.set_margin_bottom(6)
        self.dev_label.set_margin_start(8)
        self.dev_label.set_margin_end(8)
        self.dev_label.set_line_wrap(False)
        attrs = Pango.AttrList()
        attrs.insert(Pango.attr_family_new("monospace"))
        self.dev_label.set_attributes(attrs)
        sw = Gtk.ScrolledWindow()
        sw.set_min_content_height(140)
        sw.set_policy(Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.AUTOMATIC)
        sw.add(self.dev_label)
        frame.add(sw)
        page.pack_start(frame, True, True, 0)

        row = Gtk.Box(spacing=8)
        for label, cb, style in (
            ("Buka daftar device", self.on_viewer, "suggested"),
            ("Jendela host", self.on_host, ""),
            ("Muat ulang", self.on_reload, ""),
            ("Keluar akun", self.on_logout, "danger"),
        ):
            btn = Gtk.Button(label=label)
            if style:
                btn.get_style_context().add_class(style)
            btn.connect("clicked", lambda _b, f=cb: f())
            row.pack_start(btn, True, True, 0)
        page.pack_start(row, False, False, 0)
        return page

    # ------------------------------------------------------------ actions
    def set_status(self, text, error=False):
        safe_text = GLib.markup_escape_text(str(text))
        markup = ("<span foreground='#c01c28'>%s</span>" % safe_text
                  if error else safe_text)
        self.login_status.set_markup(markup)

    def busy(self, on):
        for w in (self.send_btn, self.cc_entry, self.num_entry, self.qr_btn):
            w.set_sensitive(not on)
        if not on:
            self.login_btn.set_sensitive(self.code_entry.get_text().strip() != "")

    def phone(self):
        cc = "".join(self.cc_entry.get_text().split()).lstrip("+") or "62"
        num = self.num_entry.get_text().replace(" ", "").replace("-", "")
        num = num[1:] if num.startswith("0") else num
        return cc, num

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
            ok, out = run([helper_path(), "login", "--country-code", cc,
                           "--mobile", num, "--code-stdin"], input_text=code + "\n")
            if ok:
                ok2, out2 = run([uuyc_cmd(), "restart"], timeout=300)
                return GLib.idle_add(self.after_login, ok, out, ok2)
            return GLib.idle_add(self.after_login, ok, out, False)

        threading.Thread(target=work, daemon=True).start()

    def after_login(self, ok, out, restarted):
        self.busy(False)
        self.code_entry.set_sensitive(True)
        if ok:
            if not restarted:
                self.set_status("Masuk, tetapi restart host gagal: uuyc restart")
            self.refresh()
        else:
            self.set_status("Kode salah atau kedaluwarsa. Coba lagi.", True)
            self.code_entry.grab_focus()
        return False

    def on_qr(self):
        self.qr_info.set_text("Membuka jendela QR. Scan dengan app UU Remote.")
        self.qr_btn.set_sensitive(False)
        self.qr_check.set_sensitive(True)

        def work():
            try:
                self._qr_proc = subprocess.Popen(
                    ["uuremote-server", "login"],
                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
                self._qr_proc.communicate()
            except Exception as exc:  # noqa: BLE001
                return GLib.idle_add(self.after_qr, False, str(exc))
            return GLib.idle_add(self.after_qr, True, "")

        threading.Thread(target=work, daemon=True).start()

    def after_qr(self, started, err):
        self.qr_btn.set_sensitive(True)
        if not started:
            self.qr_info.set_text("Gagal membuka QR: %s" % err)
            return False
        if signed_in():
            self.qr_info.set_text("Login QR berhasil. Merestart host ...")
            self._restart_host_then_refresh()
        else:
            self.qr_info.set_text("QR ditutup. Belum masuk. Klik Tampilkan QR lagi "
                                  "atau cek ulang.")
        return False

    def _restart_host_then_refresh(self):
        def work():
            ok, _ = run([uuyc_cmd(), "restart"], timeout=300)
            GLib.idle_add(self._after_restart, ok)

        threading.Thread(target=work, daemon=True).start()

    def _after_restart(self, ok):
        if not ok:
            self.set_status("Masuk, tetapi restart host gagal: uuyc restart")
        self.refresh()
        return False

    def check_qr(self):
        if signed_in():
            self.qr_info.set_text("Login QR berhasil. Merestart host ...")
            self._restart_host_then_refresh()
        else:
            self.qr_info.set_text("Belum masuk. Scan QR dulu.")

    def on_viewer(self):
        threading.Thread(target=lambda: run([uuyc_cmd(), "viewer"], timeout=15),
                         daemon=True).start()

    def on_host(self):
        threading.Thread(target=lambda: run([uuyc_cmd(), "show"], timeout=15),
                         daemon=True).start()

    def on_reload(self):
        self.load_devices()

    def on_logout(self):
        d = Gtk.MessageDialog(transient_for=self, modal=True,
                              message_type=Gtk.MessageType.QUESTION,
                              buttons=Gtk.ButtonsType.YES_NO,
                              text="Keluar dari akun UU di device ini?")
        d.format_secondary_text("Token lokal dihapus. Masuk lagi dengan nomor HP atau QR.")
        answer = d.run()
        d.destroy()
        if answer == Gtk.ResponseType.YES:
            self.set_status("Keluar akun ...")
            def work():
                run([uuyc_cmd(), "logout", "-y"], timeout=60)
                GLib.idle_add(self.refresh)
            threading.Thread(target=work, daemon=True).start()
        else:
            self.refresh()

    # -------------------------------------------------------------- state
    def refresh(self):
        if signed_in():
            who = account_label()
            self.acc_sub.set_text("Masuk sebagai %s" % who if who else "Sudah masuk")
            self.stack.set_visible_child_name("devices")
            self.load_devices()
        else:
            self.stack.set_visible_child_name("login")
            self.acc_sub.set_text("Belum masuk")

    def load_devices(self):
        self.dev_label.set_text("Memuat daftar device ...")

        def work():
            ok, out = run([helper_path(), "devices"], timeout=40)
            GLib.idle_add(self.show_devices, ok, out)

        threading.Thread(target=work, daemon=True).start()

    def show_devices(self, ok, out):
        if ok:
            self.dev_label.set_text(out or "Tidak ada device di akun ini.")
        else:
            self.dev_label.set_text("Gagal memuat daftar device.\n%s" % (out or ""))
        return False


def main():
    # WM_CLASS follows the program name; the desktop entry uses the same value.
    GLib.set_prgname("uuyc-linux")
    GLib.set_application_name(TITLE)
    w = App()
    w.present()
    Gtk.main()
    return 0


if __name__ == "__main__":
    sys.exit(main())
