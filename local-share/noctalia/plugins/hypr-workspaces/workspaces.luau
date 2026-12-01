--!nonstrict
-- Hyprland workspace switcher like the hyprland/workspaces module of the waybar
-- setup: workspaces 1 to 10 are always shown, higher ones while they exist, on
-- every monitor. Each label is the workspace id followed by one dot per window.
-- A click focuses that workspace, the mouse wheel steps through the open ones.
--
-- State comes from `hyprctl -j workspaces` / `hyprctl -j monitors`, refreshed
-- on hyprland socket2 events and, as a fallback, every few seconds.

local ALWAYS_SHOWN = 10
local DOT = "·"
local POLL_MS = 5000
-- same font and padding as the waybar module: in a monospace font every dot
-- gets a full cell, in the proportional bar font they are squeezed together
local FONT = "JetBrainsMono Nerd Font"
local PADDING_H = 10

-- socket2 events that cannot change workspaces, window counts or focus
local IGNORED_EVENTS = {
  activewindow = true,
  activewindowv2 = true,
  windowtitle = true,
  windowtitlev2 = true,
  activelayout = true,
  submap = true,
  screencast = true,
  bell = true,
}

local workspaces = {} -- id -> { windows = n }
local activeByMonitor = {} -- monitor name -> active workspace id
local focusedMonitor = nil
local refreshing = false
local refreshAgain = false

-- target is a hyprland workspace selector such as "3" or "e+1"
local function focusWorkspace(target)
  -- hyprland with a lua config only accepts lua dispatchers, fall back to the
  -- classic syntax for a hyprland.conf setup
  local luaDispatch = 'hl.dsp.focus({ workspace = "' .. target .. '" })'
  noctalia.runAsync({ "hyprctl", "dispatch", luaDispatch }, function(result)
    if result.exitCode ~= 0 or not string.find(result.stdout, "^ok") then
      noctalia.runAsync({ "hyprctl", "dispatch", "workspace", target })
    end
  end)
end

-- a color at 20% alpha, for hex values as well as palette roles
local function faint(color)
  -- settings read nil while noctalia has reloaded the script but not yet the
  -- manifest declaring them
  if type(color) ~= "string" then
    return nil
  end
  if string.match(color, "^#%x%x%x%x%x%x$") then
    return color .. "33"
  end
  return color .. "/0.2"
end

local function render()
  local output = barWidget.outputName()
  local active = (output and activeByMonitor[output]) or activeByMonitor[focusedMonitor]

  local ids = {}
  for id = 1, ALWAYS_SHOWN do
    table.insert(ids, id)
  end
  for id in workspaces do
    if id > ALWAYS_SHOWN then
      table.insert(ids, id)
    end
  end
  table.sort(ids)

  local activeColor = noctalia.getConfig("active_color")
  local occupiedColor = noctalia.getConfig("occupied_color")
  local emptyColor = noctalia.getConfig("empty_color")

  -- styled like the waybar module: colored label, the active workspace with a
  -- faint background in its color and an underline
  local items = {}
  for _, id in ids do
    local ws = workspaces[id]
    local count = if ws then ws.windows else 0
    local isActive = id == active
    local color = if isActive then activeColor elseif count > 0 then occupiedColor else emptyColor
    table.insert(
      items,
      ui.column({
        key = `ws-{id}`,
        fill = if isActive then faint(activeColor) else nil,
        radius = 6,
        paddingH = PADDING_H,
        justify = "center",
        onClick = function()
          focusWorkspace(tostring(id))
        end,
      }, {
        ui.label({
          text = tostring(id) .. string.rep(DOT, count),
          color = color,
          fontFamily = FONT,
          textAlign = "center",
        }),
        -- the column stretches the underline to its width anyway. without an
        -- explicit width noctalia keeps the box at its last stretched width and
        -- measures it at that, so a workspace never shrinks after its windows
        -- close
        ui.box({ width = 0, height = 2, radius = 1, fill = if isActive then activeColor else nil }),
      })
    )
  end

  local container = if barWidget.isVertical() then ui.column else ui.row
  barWidget.render(container({ gap = 2, align = "center" }, items))
end

local function apply(workspacesJson, monitorsJson)
  local wsList, wsErr = noctalia.json.decode(workspacesJson)
  local monList, monErr = noctalia.json.decode(monitorsJson)
  if wsList == nil or monList == nil then
    noctalia.log(`hyprctl output not parsable: {wsErr or monErr}`)
    return
  end

  workspaces = {}
  for _, ws in wsList do
    -- special workspaces (scratchpads) have negative ids
    if ws.id > 0 then
      workspaces[ws.id] = { windows = ws.windows }
    end
  end

  activeByMonitor = {}
  for _, mon in monList do
    activeByMonitor[mon.name] = mon.activeWorkspace.id
    if mon.focused then
      focusedMonitor = mon.name
    end
  end
end

local function refresh()
  -- coalesce bursts of events into at most one extra query round
  if refreshing then
    refreshAgain = true
    return
  end
  refreshing = true
  noctalia.runAsync({ "hyprctl", "-j", "workspaces" }, function(wsResult)
    noctalia.runAsync({ "hyprctl", "-j", "monitors" }, function(monResult)
      refreshing = false
      if wsResult.exitCode == 0 and monResult.exitCode == 0 then
        apply(wsResult.stdout, monResult.stdout)
        render()
      else
        noctalia.log(`hyprctl failed: {wsResult.stderr}{monResult.stderr}`)
      end
      if refreshAgain then
        refreshAgain = false
        refresh()
      end
    end)
  end)
end

-- hyprland sends no initial snapshot and nothing after a reset, so every
-- relevant event (and the reset itself) triggers a fresh query
local subscription = noctalia.compositor.subscribe({}, function(event, _data)
  if not IGNORED_EVENTS[event] then
    refresh()
  end
end)
if subscription == nil then
  noctalia.log(`no event stream on {noctalia.compositor.name()}, polling only`)
end

render()
refresh()

-- same direction as the waybar module: wheel up goes to the next workspace
function onScroll(axis, steps, startsGesture)
  if axis ~= "vertical" or not startsGesture then
    return
  end
  focusWorkspace(if steps < 0 then "e+1" else "e-1")
end

function onConfigChanged()
  render()
end

function update()
  noctalia.setUpdateInterval(POLL_MS)
  refresh()
end
