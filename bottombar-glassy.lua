-- The glassy bottom bar: the bar draws itself see-through, and Hyprland blurs
-- what is behind it. Managed by the bottom bar's shell.qml (synced whenever
-- shell.json's bar.background changes), same as omarchy-bar manages
-- bar-glassy.lua for the top bar.
require("default.hypr.glass")()

hl.layer_rule({
  match = { namespace = "^bottombar$" },
  blur = true,
  ignore_alpha = 0.3,
})
