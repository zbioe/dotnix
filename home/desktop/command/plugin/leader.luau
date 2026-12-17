--!nonstrict
-- The leader menu (Super+D): one key per action, menus nested; Backspace goes
-- back up, Escape closes. The tree is leader.json (home/desktop/command).

local root = noctalia.json.decode(noctalia.readFile(noctalia.pluginDir() .. "/leader.json") or "{}") or {}
local trail = {}

local keyNames = { space = "Space", slash = "/", backspace = "⌫" }

local function current()
  return trail[#trail] or root
end

local function keycap(key)
  return ui.row(
    { paddingH = 6, paddingV = 2, radius = 5, fill = "surface_variant", border = "outline/0.3", borderWidth = 1 },
    { ui.label({ text = keyNames[key] or key:upper(), fontSize = 11, fontWeight = "bold" }) }
  )
end

local render

local function activate(item)
  if item.items then
    table.insert(trail, item)
    render()
    return
  end
  panel.close()
  noctalia.runAsync(item.cmd)
end

local function row(item)
  local cells = {
    ui.row({ width = 56, align = "center" }, { keycap(item.key) }),
    ui.glyph({ name = item.glyph or "point", size = 16, color = item.items and "primary" or "on_surface_variant" }),
    ui.label({ text = item.label, fontSize = 13, flexGrow = 1, maxLines = 1 }),
  }
  if item.items then
    table.insert(cells, ui.glyph({ name = "chevron-right", size = 14, color = "primary" }))
  end
  return ui.row({
    key = item.key,
    gap = 10,
    align = "center",
    paddingH = 8,
    paddingV = 5,
    onClick = function()
      activate(item)
    end,
  }, cells)
end

render = function()
  local menu = current()
  local names = { root.label or "Leader" }
  for _, step in ipairs(trail) do
    table.insert(names, step.label)
  end

  -- two columns: actions first, then the menus
  local actions, menus = {}, {}
  for _, item in ipairs(menu.items or {}) do
    table.insert(item.items and menus or actions, item)
  end
  local ordered = table.clone(actions)
  for _, item in ipairs(menus) do
    table.insert(ordered, item)
  end
  local half = math.ceil(#ordered / 2)
  local left, right = {}, {}
  for i, item in ipairs(ordered) do
    table.insert(i <= half and left or right, row(item))
  end

  local hint = #trail > 0 and "⌫ back · Esc close" or "Esc close"
  panel.render(ui.column({ gap = 12 }, {
    ui.row({ align = "center", gap = 10 }, {
      ui.glyph({ name = "command", size = 18, color = "primary" }),
      ui.label({ text = table.concat(names, "  ›  "), fontSize = 15, fontWeight = "bold", flexGrow = 1 }),
      ui.label({ text = hint, fontSize = 11, color = "on_surface_variant" }),
    }),
    ui.row({ gap = 12 }, {
      ui.column({ width = 290, gap = 2 }, left),
      ui.column({ width = 290, gap = 2 }, right),
    }),
  }))
end

function onOpen(_context)
  trail = {}
  render()
end

function onKey(chord, pressed)
  if not pressed then
    return
  end
  if chord == "backspace" then
    if #trail > 0 then
      table.remove(trail)
      render()
    end
    return
  end
  for _, item in ipairs(current().items or {}) do
    if item.key == chord then
      activate(item)
      return
    end
  end
end
