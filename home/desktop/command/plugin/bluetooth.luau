--!nonstrict
-- /bt: the paired Bluetooth devices; Enter connects, or disconnects one
-- already connected.

local tools = noctalia.json.decode(noctalia.readFile(noctalia.pluginDir() .. "/tools.json") or "{}") or {}
local devices = nil
local lastText = ""

local function parse(out)
  local list = {}
  for mac, name in (out or ""):gmatch("Device (%x%x:%x%x:%x%x:%x%x:%x%x:%x%x) ([^\n]+)") do
    list[mac] = name
  end
  return list
end

local function publish(text)
  if devices == nil then
    launcher.setResults(text, { { id = "none", title = "Reading the devices…", glyph = "loader-2" } })
    return
  end
  local results = {}
  for _, d in ipairs(devices) do
    local score = text == "" and 0 or noctalia.fuzzyScore(text, d.name)
    if score then
      table.insert(results, {
        id = (d.connected and "disconnect\t" or "connect\t") .. d.mac,
        title = d.name,
        subtitle = d.connected and "connected · Enter disconnects" or "Enter connects",
        glyph = d.connected and "bluetooth-connected" or "bluetooth",
        score = score + (d.connected and 1 or 0),
      })
    end
  end
  if #results == 0 then
    table.insert(
      results,
      {
        id = "none",
        title = "No paired device found",
        subtitle = "pair one in the control center",
        glyph = "bluetooth-off",
      }
    )
  end
  launcher.setResults(text, results)
end

local function refresh()
  local bt = tools.bluetoothctl
  noctalia.runAsync(`{bt} devices Paired; echo ---; {bt} devices Connected`, function(result)
    local paired, connected = (result.stdout or ""):match("^(.-)%-%-%-(.*)$")
    local on = parse(connected)
    devices = {}
    for mac, name in pairs(parse(paired)) do
      table.insert(devices, { mac = mac, name = name, connected = on[mac] ~= nil })
    end
    table.sort(devices, function(a, b)
      return a.name:lower() < b.name:lower()
    end)
    publish(lastText)
  end)
end

function onQuery(text)
  lastText = text
  publish(text)
  if text == "" or devices == nil then
    refresh()
  end
end

function onActivate(id)
  local verb, mac = id:match("^(%a+)\t(.+)$")
  if not verb then
    return
  end
  noctalia.runAsync({ tools.bluetoothctl, verb, mac }, function(result)
    if result.exitCode ~= 0 then
      noctalia.notifyError(`Bluetooth: couldn't {verb}`, result.stdout ~= "" and result.stdout or result.stderr)
    end
  end, 20000)
end
