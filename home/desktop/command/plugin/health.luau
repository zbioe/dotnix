--!nonstrict
-- All probes run as the session user. A nonzero exit still carries a report.
local report = nil
local loading = false
local render

local function refresh()
  if loading then
    return
  end
  loading = true
  render()
  noctalia.runAsync({ "dotnix", "doctor", "--json" }, function(result)
    loading = false
    local ok, data = pcall(noctalia.json.decode, result.stdout or "")
    report = ok and data or nil
    render()
  end)
end

local function shortcut(label, icon, argv)
  return ui.button({
    text = label,
    glyph = icon,
    variant = "outline",
    controlSize = "sm",
    flexGrow = 1,
    onClick = function()
      panel.close()
      noctalia.runAsync(argv)
    end,
  })
end

local function terminal(label, icon, ...)
  return shortcut(label, icon, { "foot", "--hold", ... })
end

local function open(label, icon, ...)
  return shortcut(label, icon, { "noctalia", "msg", "panel-open", ... })
end

render = function()
  local rows = {}
  if report then
    for _, item in ipairs(report.checks) do
      local color = item.status == "ok" and "primary" or (item.status == "warn" and "error" or "on_surface_variant")
      local detail = string.split(item.detail, "\n")[1]
      if #detail > 55 then
        local boundary = utf8.offset(detail, 0, 53)
        detail = string.sub(detail, 1, boundary - 1) .. "…"
      end
      table.insert(
        rows,
        ui.column({ gap = 3, padding = 6 }, {
          ui.row({ align = "center", gap = 8 }, {
            ui.glyph({ name = item.status == "ok" and "circle-check" or "alert-triangle", size = 15, color = color }),
            ui.label({ text = item.name, fontWeight = "bold", flexGrow = 1, fontSize = 12 }),
            ui.label({ text = item.status, color = color, fontSize = 11 }),
          }),
          ui.label({ text = detail, fontSize = 10, color = "on_surface_variant" }),
        })
      )
    end
  else
    table.insert(
      rows,
      ui.label({ text = loading and "Reading system health…" or "No report. Open Details to see the error." })
    )
  end
  panel.render(ui.column({ gap = 10, flexGrow = 1 }, {
    ui.row({ gap = 8, align = "center" }, {
      ui.glyph({ name = "activity", size = 19, color = "primary" }),
      ui.label({ text = "Dotnix", fontSize = 16, fontWeight = "bold", flexGrow = 1 }),
      ui.button({ glyph = "refresh", enabled = not loading, variant = "ghost", onClick = refresh }),
      ui.button({
        glyph = "close",
        variant = "ghost",
        onClick = function()
          panel.close()
        end,
      }),
    }),
    ui.label({ text = report and (report.host .. "  ·  Linux " .. report.kernel) or "System health", fontSize = 12 }),
    ui.scroll({ flexGrow = 1, gap = 4, padding = 8, radius = 12, fill = "surface_variant/0.3" }, rows),
    ui.row({ gap = 6 }, {
      terminal("Details", "terminal", "dotnix", "doctor", "--verbose"),
      open("Updates", "package", "dotnix/updates:panel"),
      terminal("Changes", "list", "flake-updates", "diff"),
    }),
    ui.row({ gap = 6 }, {
      terminal("Backups", "history", "backup", "status"),
      open("Bluetooth", "bluetooth", "control-center", "bluetooth"),
      open("Wi-Fi", "wifi", "control-center", "network"),
    }),
  }))
end

function onOpen(_context)
  refresh()
end
