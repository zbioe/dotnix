--!nonstrict
-- System Update: the rebuild's state and its log (plain, the last lines,
-- followed live while it runs); copy the whole log, cancel, or run again.

local cfg = noctalia.json.decode(noctalia.readFile(noctalia.pluginDir() .. "/rebuild.json") or "{}") or {}
local lines = {}
local status = "idle"
local ok = nil
local took = ""
local busy = false

local render

local function refresh()
  if busy then
    return
  end
  busy = true
  noctalia.runAsync({ cfg.command, "--state" }, function(s)
    local st, res, rest = (s.stdout or ""):match("^(%S+)%s*(%S*)%s*(.-)%s*$")
    status = st or "idle"
    ok = res == "1" and true or (res == "0" and false or nil)
    took = rest or ""
    noctalia.runAsync({ cfg.command, "--tail", "300" }, function(t)
      busy = false
      lines = {}
      for line in (t.stdout or ""):gmatch("([^\n]*)\n?") do
        table.insert(lines, line)
      end
      while #lines > 0 and lines[#lines] == "" do
        table.remove(lines)
      end
      render()
    end)
  end)
end

local function headline()
  if status == "running" then
    return "Updating…", "loader-2", "primary"
  elseif ok == true then
    return `Updated in {took}`, "circle-check", "primary"
  elseif ok == false then
    return `Failed after {took}`, "alert-triangle", "error"
  end
  return "No update yet", "package", "on_surface_variant"
end

render = function()
  local title, glyph, color = headline()
  local rows = {}
  for i, line in ipairs(lines) do
    table.insert(
      rows,
      ui.label({
        key = "l" .. i,
        text = line == "" and " " or line,
        fontFamily = "monospace",
        fontSize = 11,
        color = line:find("error") and "error" or "on_surface",
      })
    )
  end
  if #rows == 0 then
    table.insert(rows, ui.label({ text = "The log is empty.", color = "on_surface_variant" }))
  end

  local actions = {
    ui.button({
      text = "Copy log",
      glyph = "copy",
      variant = "ghost",
      onClick = function()
        noctalia.runAsync({ cfg.command, "--copy" })
      end,
    }),
  }
  if status == "running" then
    table.insert(
      actions,
      ui.button({
        text = "Cancel",
        glyph = "player-stop",
        variant = "ghost",
        onClick = function()
          noctalia.runAsync({ cfg.command, "--cancel" }, function(_r)
            refresh()
          end)
        end,
      })
    )
  else
    table.insert(
      actions,
      ui.button({
        text = ok == false and "Try again" or "Update now",
        glyph = "refresh",
        onClick = function()
          noctalia.runAsync({ cfg.command }, function(_r)
            refresh()
          end)
        end,
      })
    )
  end

  panel.render(ui.column({ flexGrow = 1, gap = 12 }, {
    ui.row({ align = "center", gap = 10 }, {
      ui.glyph({ name = glyph, size = 18, color = color }),
      ui.label({ text = "System Update", fontSize = 16, fontWeight = "bold" }),
      ui.label({ text = title, fontSize = 13, color = color, flexGrow = 1 }),
      ui.row({ gap = 6 }, actions),
      ui.button({
        glyph = "close",
        variant = "ghost",
        controlSize = "sm",
        onClick = function()
          panel.close()
        end,
      }),
    }),
    ui.scroll({
      flexGrow = 1,
      gap = 0,
      padding = 10,
      radius = 8,
      fill = "surface_variant/0.3",
      revealKey = "l" .. #lines,
    }, rows),
  }))
end

function onOpen(_context)
  panel.setWantsSecondTicks(true)
  render()
  refresh()
end

function update()
  refresh()
end
