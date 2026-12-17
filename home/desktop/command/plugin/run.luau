--!nonstrict
-- /run: a shell command, in the background or in a terminal that stays open
-- until Enter.

local tools = noctalia.json.decode(noctalia.readFile(noctalia.pluginDir() .. "/tools.json") or "{}") or {}

function onQuery(text)
  if text == "" then
    launcher.setResults(text, { { id = "none", title = "Type a command", glyph = "terminal-2" } })
    return
  end
  launcher.setResults(text, {
    { id = "term\t" .. text, title = text, subtitle = "run in a terminal", glyph = "terminal-2", score = 2 },
    { id = "bg\t" .. text, title = text, subtitle = "run in the background", glyph = "player-play", score = 1 },
  })
end

function onActivate(id)
  local where, cmd = id:match("^(%a+)\t(.+)$")
  if where == "bg" then
    noctalia.runAsync({ "sh", "-c", cmd })
  elseif where == "term" then
    local argv = table.clone(tools.terminal)
    for _, a in ipairs({ "sh", "-c", cmd .. '; printf "\\n[exit %s · Enter closes] " "$?"; read -r _' }) do
      table.insert(argv, a)
    end
    noctalia.runAsync(argv)
  end
end
