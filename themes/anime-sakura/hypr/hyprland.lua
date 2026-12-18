-- Anime Sakura / neon Kyoto desktop for Hyprland 0.57+
local mainMod = "SUPER"

hl.monitor({
  output = "Virtual-1",
  mode = "preferred",
  position = "auto",
  scale = 1,
})

hl.env("XCURSOR_SIZE", "24")
hl.env("HYPRCURSOR_SIZE", "24")
hl.env("GTK_THEME", "Adwaita:dark")
hl.env("QT_QPA_PLATFORM", "wayland;xcb")

hl.config({
  general = {
    gaps_in = 5,
    gaps_out = 12,
    border_size = 2,
    col = {
      active_border = { colors = { "rgba(ff7eb6ee)", "rgba(85e6ecee)" }, angle = 45 },
      inactive_border = "rgba(584c6daa)",
    },
    resize_on_border = true,
    allow_tearing = false,
    layout = "dwindle",
  },
  input = {
    kb_layout = "us",
    follow_mouse = 1,
    sensitivity = 0,
  },
  decoration = {
    rounding = 12,
    rounding_power = 2,
    active_opacity = 0.96,
    inactive_opacity = 0.92,
    shadow = {
      enabled = true,
      range = 14,
      render_power = 3,
      color = 0xcc090d1d,
    },
    blur = {
      enabled = true,
      size = 7,
      passes = 3,
      vibrancy = 0.18,
    },
  },
  misc = {
    disable_hyprland_logo = true,
    disable_splash_rendering = true,
    background_color = 0xff11152a,
  },
})

hl.curve("sakura", { type = "bezier", points = { { 0.2, 0.8 }, { 0.2, 1.0 } } })
hl.animation({ leaf = "global", enabled = true, speed = 8, bezier = "sakura" })
hl.animation({ leaf = "border", enabled = true, speed = 5, bezier = "sakura" })
hl.animation({ leaf = "windows", enabled = true, speed = 5, bezier = "sakura" })
hl.animation({ leaf = "windowsIn", enabled = true, speed = 4, bezier = "sakura", style = "popin 85%" })
hl.animation({ leaf = "windowsOut", enabled = true, speed = 4, bezier = "sakura", style = "popin 85%" })
hl.animation({ leaf = "fade", enabled = true, speed = 5, bezier = "sakura" })
hl.animation({ leaf = "workspaces", enabled = true, speed = 5, bezier = "sakura", style = "slide" })

hl.on("hyprland.start", function()
  hl.exec_cmd("hyprpaper")
  hl.exec_cmd("waybar")
  hl.exec_cmd("hypridle")
  hl.exec_cmd("mako")
end)

hl.bind(mainMod .. " + RETURN", hl.dsp.exec_cmd("kitty"))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd("thunar"))
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd("chromium"))
hl.bind(mainMod .. " + SHIFT + Q", hl.dsp.exec_cmd("uuyc-anime-power-menu"))
hl.bind(mainMod .. " + N", hl.dsp.exec_cmd("makoctl dismiss --all"))
hl.bind(mainMod .. " + D", hl.dsp.exec_cmd([[wofi --show drun --prompt "🌸 Find an app"]]))
hl.bind(mainMod .. " + Q", hl.dsp.window.close())
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("hyprlock"))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ action = "toggle" }))
hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + H", hl.dsp.focus({ direction = "l" }))
hl.bind(mainMod .. " + J", hl.dsp.focus({ direction = "d" }))
hl.bind(mainMod .. " + K", hl.dsp.focus({ direction = "u" }))
hl.bind(mainMod .. " + SEMICOLON", hl.dsp.focus({ direction = "r" }))
hl.bind(mainMod .. " + ALT + Q", hl.dsp.exit())
hl.bind("Print", hl.dsp.exec_cmd([[sh -c 'grim -g "$(slurp)" - | wl-copy']]))
hl.bind(mainMod .. " + PRINT", hl.dsp.exec_cmd([[sh -c 'mkdir -p ~/Pictures/Screenshots; grim ~/Pictures/Screenshots/$(date +%Y%m%d-%H%M%S).png']]))

for i = 1, 5 do
  local workspace = tostring(i)
  hl.bind(mainMod .. " + " .. workspace, hl.dsp.focus({ workspace = workspace }))
  hl.bind(mainMod .. " + SHIFT + " .. workspace,
    hl.dsp.window.move({ workspace = workspace, follow = true }))
end
