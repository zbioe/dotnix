--!nonstrict
-- /do: the leader menu's actions by name; they also answer the plain search,
-- so the launcher (Super+P) finds "lock", "rebuild" or "bluetooth" like an app.

local actions = noctalia.json.decode(noctalia.readFile(noctalia.pluginDir() .. "/actions.json") or "[]") or {}

function onQuery(text)
  local results = {}
  for i, a in ipairs(actions) do
    local score
    if text == "" then
      score = 1000 - i
    else
      score = noctalia.fuzzyScore(text, a.title) or noctalia.fuzzyScore(text, a.subtitle .. " " .. a.title)
    end
    if score then
      table.insert(
        results,
        { id = tostring(i), title = a.title, subtitle = a.subtitle, glyph = a.glyph, score = score }
      )
    end
  end
  launcher.setResults(text, results)
end

function onActivate(id)
  local a = actions[tonumber(id)]
  if a then
    noctalia.runAsync(a.cmd)
  end
end
