--!nonstrict
-- Icon of the tiled layout of the active hyprland workspace, like the
-- custom/layout module of the waybar setup. A click toggles between master and
-- monocle with toggle-layout.sh, which also pings this widget over ipc when
-- the toggle comes from the SUPER+Z keybind.

local TOGGLE = "~/.config/hypr/scripts/toggle-layout.sh"
-- same nerd font icons as layout-status.sh
local ICONS = {
  master = "\u{f009}",
  monocle = "\u{f2d0}",
  dwindle = "\u{f00a}",
}

-- socket2 events after which the active workspace or its layout may differ
local EVENTS = {
  workspace = true,
  workspacev2 = true,
  focusedmon = true,
  focusedmonv2 = true,
  layoutmsg = true,
  configreloaded = true,
  reset = true,
}

barWidget.setFont("JetBrainsMono Nerd Font")

local function refresh()
  noctalia.runAsync({ "hyprctl", "-j", "activeworkspace" }, function(result)
    if result.exitCode ~= 0 then
      return
    end
    local ws = noctalia.json.decode(result.stdout)
    local layout = ws and ws.tiledLayout
    if type(layout) ~= "string" then
      return
    end
    barWidget.setText(ICONS[layout] or layout)
    barWidget.setTooltip(layout)
  end)
end

noctalia.compositor.subscribe({}, function(event, _data)
  if EVENTS[event] then
    refresh()
  end
end)

refresh()

function onClick()
  noctalia.runAsync({ "sh", "-c", TOGGLE }, function(_result)
    refresh()
  end)
end

-- `noctalia msg plugin noah/hypr-workspaces:layout all refresh`
function onIpc(_event, _payload)
  refresh()
end

function update()
  noctalia.setUpdateInterval(5000)
  refresh()
end
