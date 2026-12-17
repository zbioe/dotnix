--!nonstrict
-- /f: files and folders under the home by name (fd: hidden and git-ignored
-- ones left out); Enter opens with the default app.

local tools = noctalia.json.decode(noctalia.readFile(noctalia.pluginDir() .. "/tools.json") or "{}") or {}
local home = tools.home or ""

local function tilde(path)
  if path:sub(1, #home) == home then
    return "~" .. path:sub(#home + 1)
  end
  return path
end

function onQuery(text)
  if text == "" then
    launcher.setResults(text, { { id = "none", title = "Type part of a file or folder name", glyph = "file-search" } })
    return
  end
  launcher.setResults(text, { { id = "none", title = "Searching…", glyph = "loader-2" } })
  local argv =
    { tools.fd, "--fixed-strings", "--ignore-case", "--max-results", "60", "--absolute-path", "--", text, home }
  noctalia.runAsync(argv, function(result)
    local results = {}
    local i = 0
    for path in (result.stdout or ""):gmatch("[^\n]+") do
      i += 1
      local isDir = path:sub(-1) == "/"
      local clean = isDir and path:sub(1, -2) or path
      local name = clean:match("([^/]+)$") or clean
      local dir = clean:sub(1, #clean - #name - 1)
      local score = (noctalia.fuzzyScore(text, name) or 0) - i
      table.insert(results, {
        id = clean,
        title = name,
        subtitle = tilde(dir),
        glyph = isDir and "folder" or "file",
        score = score,
      })
    end
    if #results == 0 then
      table.insert(results, { id = "none", title = "Nothing found", glyph = "search" })
    end
    launcher.setResults(text, results)
  end)
end

function onActivate(id)
  if id ~= "none" then
    noctalia.runAsync({ "xdg-open", id })
  end
end
