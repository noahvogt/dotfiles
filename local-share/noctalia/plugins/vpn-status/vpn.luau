--!nonstrict
-- Shows the names of the active vpn and wireguard connections, refreshed on
-- every `nmcli monitor` line and, as a fallback, every few seconds.

local POLL_MS = 10000

local refreshing = false
local refreshAgain = false

local function render(names)
  if #names == 0 then
    barWidget.setVisible(false)
    return
  end
  barWidget.setVisible(true)
  barWidget.setGlyph("shield-lock")
  barWidget.setText(table.concat(names, " "))
end

-- `nmcli -t -f TYPE,NAME` prints "type:name" with ":" in names escaped as "\:"
local function parse(output)
  local names = {}
  for line in string.gmatch(output, "[^\n]+") do
    local kind, name = string.match(line, "^([^:]+):(.*)$")
    if kind == "vpn" or kind == "wireguard" then
      table.insert(names, (string.gsub(name, "\\:", ":")))
    end
  end
  return names
end

local function refresh()
  -- coalesce bursts of monitor lines into at most one extra query round
  if refreshing then
    refreshAgain = true
    return
  end
  refreshing = true
  noctalia.runAsync({ "nmcli", "-t", "-f", "TYPE,NAME", "connection", "show", "--active" }, function(result)
    refreshing = false
    if result.exitCode == 0 then
      render(parse(result.stdout))
    else
      noctalia.log(`nmcli failed: {result.stderr}`)
    end
    if refreshAgain then
      refreshAgain = false
      refresh()
    end
  end)
end

noctalia.runStream("nmcli monitor", function(_line)
  refresh()
end)

render({})
refresh()

function onClick()
  noctalia.runAsync({ "fuzzel-vpn" })
end

function update()
  noctalia.setUpdateInterval(POLL_MS)
  refresh()
end
