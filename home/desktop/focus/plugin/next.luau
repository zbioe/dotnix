--!nonstrict
-- The next calendar event, shown from a few minutes before it starts until it
-- ends (hidden otherwise); click opens its call link. While an event with a
-- call link is on, do not disturb (focus-dnd, home/desktop/focus).

local cfg = noctalia.json.decode(noctalia.readFile(noctalia.pluginDir() .. "/focus.json") or "{}") or {}
local leadMs = (cfg.leadMinutes or 15) * 60000
local shown = nil
local inCall = false

local function pick(events, now)
  local best = nil
  for _, e in ipairs(events) do
    if not e.allDay and e.endMs > now and e.startMs - now <= leadMs then
      if best == nil or e.startMs < best.startMs then
        best = e
      end
    end
  end
  return best
end

local function setCall(on)
  if on ~= inCall then
    inCall = on
    noctalia.runAsync({ cfg.dnd, on and "add" or "del", "meeting" })
  end
end

function update()
  local events = noctalia.calendarEvents()
  if events == nil then
    -- not synced yet: keep what is shown
    return
  end
  local now = noctalia.nowMs()
  local e = pick(events, now)
  shown = e
  local calling = false
  for _, ev in ipairs(events) do
    if not ev.allDay and ev.url ~= "" and ev.startMs <= now and now < ev.endMs then
      calling = true
    end
  end
  setCall(calling)

  if e == nil then
    barWidget.setVisible(false)
    return
  end
  local when
  if e.startMs <= now then
    when = `now · until {noctalia.formatTime("%H:%M", math.floor(e.endMs / 1000))}`
  else
    when = `in {math.max(1, math.ceil((e.startMs - now) / 60000))} min`
  end
  barWidget.setVisible(true)
  barWidget.setGlyph(e.url ~= "" and "video" or "calendar-event")
  local title = #e.title > 32 and (e.title:sub(1, 31) .. "…") or e.title
  barWidget.setText(`{when} · {title}`)
  barWidget.setColor(e.startMs <= now and "primary" or "on_surface", "script")
  local tip = { { "Event", e.title }, { "Starts", noctalia.formatTime("%H:%M", math.floor(e.startMs / 1000)) } }
  if e.location ~= "" then
    table.insert(tip, { "Where", e.location })
  end
  if e.url ~= "" then
    table.insert(tip, { "Click", "join the call" })
  end
  barWidget.setTooltip(tip)
end

function onClick()
  if shown and shown.url ~= "" then
    noctalia.runAsync({ "xdg-open", shown.url })
  else
    noctalia.runAsync({ "noctalia", "msg", "panel-open", "control-center" })
  end
end

function onExit(_signal, _reason)
  if inCall then
    noctalia.runAsync({ cfg.dnd, "del", "meeting" })
  end
end

noctalia.setUpdateInterval(20000)
barWidget.setVisible(false)
update()
