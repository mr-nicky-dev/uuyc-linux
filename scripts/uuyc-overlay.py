#!/usr/bin/env python3
import ctypes
import ctypes.util
import os
import signal
import time
import gi

gi.require_version("Gtk", "3.0")
gi.require_version("Gdk", "3.0")
from gi.repository import Gtk, Gdk, GLib, Pango
import cairo

REFRESH_MS = int(os.environ.get("UU_OVERLAY_MS", "1000"))


def cpu_percent(prev):
    try:
        with open("/proc/stat", "r", encoding="utf-8") as f:
            parts = f.readline().split()
    except Exception:
        return prev, 0.0
    vals = [float(x) for x in parts[1:8]]
    idle = vals[3] + (vals[4] if len(vals) > 4 else 0.0)
    total = sum(vals)
    if prev is None:
        return (total, idle), 0.0
    pt, pi = prev
    dt = total - pt
    di = idle - pi
    if dt <= 0:
        return (total, idle), 0.0
    return (total, idle), max(0.0, min(100.0, (1.0 - di / dt) * 100.0))


def mem_percent():
    total = avail = None
    try:
        with open("/proc/meminfo", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("MemTotal:"):
                    total = float(line.split()[1])
                elif line.startswith("MemAvailable:"):
                    avail = float(line.split()[1])
                if total and avail is not None:
                    break
    except Exception:
        return 0.0, 0.0, 0.0
    if not total:
        return 0.0, 0.0, 0.0
    used = max(0.0, total - (avail or 0.0))
    return (used / total) * 100.0, used / 1048576.0, total / 1048576.0


def loadavg():
    try:
        with open("/proc/loadavg", "r", encoding="utf-8") as f:
            a, b, c = f.read().split()[:3]
            return f"{a} {b} {c}"
    except Exception:
        return "-"


def host_fps():
    # Parse last "Desktop latest-frame stats" line from user service journal if available.
    # Format includes window_s=30 window_sent=901 window_skipped=0
    try:
        import subprocess, re
        uid = os.getuid()
        r = subprocess.run(
            ["journalctl", "--user", "-u", "uuremote-native.service", "-n", "200", "--no-pager"],
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, timeout=1.5,
            env={**os.environ, "XDG_RUNTIME_DIR": f"/run/user/{uid}"},
        )
        sent = window = skipped = None
        for line in reversed(r.stdout.splitlines()):
            m = re.search(r"window_s=(\d+)\s+window_sent=(\d+)\s+window_skipped=(\d+)", line)
            if m:
                window, sent, skipped = int(m.group(1)), int(m.group(2)), int(m.group(3))
                break
        if window and window > 0 and sent is not None:
            fps = sent / window
            return f"{fps:4.1f} fps  (drop {skipped})"
    except Exception:
        pass
    return "n/a"


class Hotkey:
    """Grab Ctrl+Alt+V on the X11 root window (no extra dependency)."""

    def __init__(self, callback):
        self.cb = callback
        self.d = None
        self.kc = None
        self._err = None
        try:
            x = ctypes.CDLL(ctypes.util.find_library("X11") or "libX11.so.6")
            x.XOpenDisplay.restype = ctypes.c_void_p
            x.XOpenDisplay.argtypes = [ctypes.c_char_p]
            x.XStringToKeysym.restype = ctypes.c_ulong
            x.XStringToKeysym.argtypes = [ctypes.c_char_p]
            x.XKeysymToKeycode.restype = ctypes.c_ubyte
            x.XKeysymToKeycode.argtypes = [ctypes.c_void_p, ctypes.c_ulong]
            x.XDefaultRootWindow.restype = ctypes.c_ulong
            x.XDefaultRootWindow.argtypes = [ctypes.c_void_p]
            x.XGrabKey.argtypes = [ctypes.c_void_p, ctypes.c_int, ctypes.c_uint,
                                   ctypes.c_ulong, ctypes.c_int, ctypes.c_int, ctypes.c_int]
            x.XPending.argtypes = [ctypes.c_void_p]
            x.XPending.restype = ctypes.c_int
            x.XNextEvent.argtypes = [ctypes.c_void_p, ctypes.c_void_p]
            x.XFlush.argtypes = [ctypes.c_void_p]
            ERR = ctypes.CFUNCTYPE(ctypes.c_int, ctypes.c_void_p, ctypes.c_void_p)
            self._err = ERR(lambda *_a: 0)
            x.XSetErrorHandler.argtypes = [ERR]
            x.XSetErrorHandler(self._err)
            self.x = x
            self.d = x.XOpenDisplay(None)
            if not self.d:
                return
            ksym = x.XStringToKeysym(b"v")
            self.kc = x.XKeysymToKeycode(self.d, ksym)
            root = x.XDefaultRootWindow(self.d)
            base = 0x0004 | 0x0008  # ControlMask | Mod1Mask (Alt)
            # Grab with CapsLock/NumLock variants so it works in any lock state.
            for lock in (0x0000, 0x0002, 0x0010, 0x0012):
                x.XGrabKey(self.d, self.kc, base | lock, root, 1, 1, 1)
            x.XFlush(self.d)
            GLib.timeout_add(60, self._poll)
        except Exception:
            self.d = None

    def _poll(self):
        if not self.d:
            return False
        ev = (ctypes.c_char * 192)()
        try:
            while self.x.XPending(self.d) > 0:
                self.x.XNextEvent(self.d, ev)
                typ = int.from_bytes(bytes(ev)[0:4], "little")
                if typ == 2:  # KeyPress
                    try:
                        self.cb()
                    except Exception:
                        pass
        except Exception:
            pass
        return True


class Overlay(Gtk.Window):
    def __init__(self):
        super().__init__(type=Gtk.WindowType.TOPLEVEL)
        self._fps_cache = "n/a"
        self._fps_at = 0.0
        self.set_title("uuyc-overlay")
        self.set_decorated(False)
        self.set_keep_above(True)
        self.set_accept_focus(False)
        self.set_skip_taskbar_hint(True)
        self.set_skip_pager_hint(True)
        self.set_type_hint(Gdk.WindowTypeHint.DOCK)
        self.stick()
        self.set_resizable(False)
        self.set_border_width(8)

        screen = Gdk.Screen.get_default()
        visual = screen.get_rgba_visual()
        if visual:
            self.set_visual(visual)
        self.set_app_paintable(True)

        self.label = Gtk.Label()
        self.label.set_xalign(0.0)
        self.label.set_justify(Gtk.Justification.LEFT)
        css_font = b"label { font-family: Monocraft, Monospace; font-size: 11pt; }"
        provider2 = Gtk.CssProvider()
        provider2.load_from_data(css_font)
        self.label.get_style_context().add_provider(provider2, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION)
        self.add(self.label)

        css = b"""
        window, .overlay-bg {
            background: transparent;
            background-color: rgba(0,0,0,0);
            border: none;
            box-shadow: none;
        }
        label {
            color: #f3fff9;
            text-shadow: 0 1px 3px rgba(0,0,0,0.95), 0 0 6px rgba(0,0,0,0.75);
        }
        """
        provider = Gtk.CssProvider()
        provider.load_from_data(css)
        Gtk.StyleContext.add_provider_for_screen(
            screen, provider, Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION
        )
        self.get_style_context().add_class("overlay-bg")

        self._cpu_prev = None
        self.connect("realize", self._place)
        self.connect("draw", self._on_draw)
        self.connect("destroy", Gtk.main_quit)
        self.show_all()
        GLib.unix_signal_add(GLib.PRIORITY_DEFAULT, signal.SIGUSR1, self._toggle)
        GLib.timeout_add(REFRESH_MS, self._tick)
        self._tick()

    def _on_draw(self, _widget, cr):
        cr.set_source_rgba(0, 0, 0, 0)
        cr.set_operator(cairo.OPERATOR_SOURCE)
        cr.paint()
        cr.set_operator(cairo.OPERATOR_OVER)
        return False

    def _place(self, _w=None):
        # Enable RGBA visual for real transparency when compositor is active.
        screen = self.get_screen()
        visual = screen.get_rgba_visual()
        if visual:
            self.set_visual(visual)
        display = Gdk.Display.get_default()
        monitor = display.get_primary_monitor() or display.get_monitor(0)
        geom = monitor.get_geometry()
        # Click-through: do not steal mouse clicks from windows behind the overlay.
        try:
            win = self.get_window()
            if win is not None:
                empty = cairo.Region()
                win.input_shape_combine_region(empty, 0, 0)
        except Exception:
            pass
        # place after realization so size is known
        GLib.idle_add(self._place_now, geom)

    def _place_now(self, geom):
        # Top-left corner, just below the floating top panel.
        x = geom.x + 12
        y = geom.y + 48
        self.move(max(geom.x, x), max(geom.y, y))
        return False

    def _toggle(self):
        if self.get_visible():
            self.hide()
        else:
            self.show_all()
            self._place()
        return True

    def _tick(self):
        self._cpu_prev, cpu = cpu_percent(self._cpu_prev)
        memp, used, total = mem_percent()
        la = loadavg()
        now = time.strftime("%H:%M:%S")
        now_ts = time.time()
        if now_ts - self._fps_at >= 5.0:
            self._fps_cache = host_fps()
            self._fps_at = now_ts
        fps = self._fps_cache
        self.label.set_text(
            f"CPU  {cpu:5.1f}%\n"
            f"RAM  {memp:5.1f}%  {used:.1f}/{total:.1f}G\n"
            f"LOAD {la}\n"
            f"FPS  {fps}\n"
            f"{now}"
        )
        # keep anchored to top-right as size changes
        self._place()
        return True


def main():
    cache = os.path.join(os.path.expanduser("~"), ".cache", "uuyc")
    os.makedirs(cache, exist_ok=True)
    pidfile = os.path.join(cache, "overlay.pid")
    try:
        with open(pidfile, "w", encoding="utf-8") as f:
            f.write(str(os.getpid()))
    except Exception:
        pass
    try:
        ov = Overlay()
        hot = Hotkey(ov._toggle)  # noqa: F841 (keeps grab alive)
        Gtk.main()
    finally:
        try:
            os.unlink(pidfile)
        except Exception:
            pass


if __name__ == "__main__":
    main()
