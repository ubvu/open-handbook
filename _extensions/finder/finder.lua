--[[
finder.lua – build an interactive "finder" from a YAML data model.

Usage in a .qmd page:

    ---
    filters:
      - finder
    ---

    ::: {.finder data="data.yml"}
    :::

Other classes on the div are kept, e.g. `.column-page` or
`.column-screen-inset` to make the finder wider than the text.

The data file defines `filter` (the filter groups shown on the left) and
`tiles` (the tiles on the right, in display order). Each tile <name> is
the file _tiles/<name>.qmd next to the data file:

    ---
    title: SciStor
    filter:          # quote the values: YAML reads y/n as true/false
      volume: ["s", "l"]
      features: ["b", "hpc"]
    ---

    Short text shown on the tile.

    <!--more-->

    Further text; the popup shows the whole file.

A tile without <!--more--> has no popup. A filter <key> gets the
"More information" popup when there is a file _filter/<key>.qmd next to
the data file. Folders starting with "_" (_tiles/, _filter/) are not
rendered as pages by Quarto.
The HTML layout comes from the pandoc templates in templates/ (see
https://pandoc.org/MANUAL.html#template-syntax). Filtering itself is done
client side by finder.js.
]]

local path = pandoc.path
local stringify = pandoc.utils.stringify

local function warn(msg)
  quarto.log.warning("[finder] " .. msg)
end

local function html_escape(s)
  return (s:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub('"', "&quot;"))
end

local function raw(s) return pandoc.RawBlock("html", s) end

-- The data model uses lists of single-key maps to keep order:
--   - volume: [...]
--   - classification: [...]
-- Return them as an ordered list of {key=..., value=...}.
local function ordered(list)
  local out = {}
  for _, item in ipairs(list or {}) do
    for k, v in pairs(item) do
      table.insert(out, { key = k, value = v })
    end
  end
  return out
end

-- Turn a list of single-key maps into a plain lookup table.
local function as_map(list)
  local out = {}
  for _, kv in ipairs(ordered(list)) do out[kv.key] = kv.value end
  return out
end

local function resolve(p, doc_dir)
  if p:sub(1, 1) == "/" then
    return path.join({ quarto.project.directory or doc_dir, p:sub(2) })
  end
  return path.join({ doc_dir, p })
end

local function read_file(file)
  local fh = io.open(file, "r")
  if not fh then return nil end
  local text = fh:read("*a")
  fh:close()
  return text
end

-- Read a markdown/qmd file; returns its blocks and metadata.
local function read_markdown(file)
  local text = read_file(file)
  if not text then return nil end
  local doc = pandoc.read(text, "markdown", PANDOC_READER_OPTIONS)
  return doc.blocks, doc.meta
end

-- Content blocks (tile bodies, filter descriptions) stay pandoc AST so that
-- Quarto still processes them. The templates get a marker for each, which is
-- swapped for the real blocks after rendering.
-- Each slot is wrapped in a Div: Pandoc turns a heading and what follows it
-- into a <section>, which must not run across the template's HTML.
local slots = {}
local function slot(blocks)
  table.insert(slots, pandoc.Div(blocks, { class = "finder-content" }))
  return string.format("<!--finder-slot-%d-->", #slots)
end

local function render_template(dir, name, context)
  local file = path.join({ dir, name })
  local text = read_file(file)
  if not text then
    error("[finder] template not found: " .. file)
  end
  local tpl = pandoc.template.compile(text, file)
  local html = pandoc.layout.render(pandoc.template.apply(tpl, context))

  -- Split the rendered HTML at the slot markers.
  local out, pos = {}, 1
  local function add_raw(s)
    if s:match("%S") then table.insert(out, raw(s)) end
  end
  while true do
    local s, e, n = html:find("<!%-%-finder%-slot%-(%d+)%-%->", pos)
    if not s then break end
    add_raw(html:sub(pos, s - 1))
    table.insert(out, slots[tonumber(n)])
    pos = e + 1
  end
  add_raw(html:sub(pos))
  return out
end

-- Warn about .qmd files in `dir` whose name is not a key of `known`.
local function warn_unused(dir, known, what)
  local ok, files = pcall(pandoc.system.list_directory, dir)
  for _, f in ipairs(ok and files or {}) do
    local name = f:match("^(.+)%.qmd$")
    if name and not known[name] then
      warn(string.format("%s does not match any %s", path.join({ dir, f }), what))
    end
  end
end

local function group_context(g, filter_dir)
  local ctx = {
    key = html_escape(g.key),
    type = html_escape(g.type),
    title = html_escape(g.title),
    options = {},
  }
  -- The description is optional: _filter/<key>.qmd, if it exists.
  local desc = read_markdown(path.join({ filter_dir, g.key .. ".qmd" }))
  if desc then ctx.description = slot(desc) end
  local input_type = g.type == "multi" and "checkbox" or "radio"
  for _, opt in ipairs(g.options) do
    table.insert(ctx.options, {
      input_type = input_type,
      name = html_escape(g.key),
      value = html_escape(opt.key),
      id = html_escape("finder-" .. g.key .. "-" .. opt.key),
      label = html_escape(opt.label),
    })
  end
  return ctx
end

local function is_more_marker(b)
  return b.t == "RawBlock" and b.format == "html"
    and b.text:match("^%s*<!%-%-%s*more%s*%-%->%s*$") ~= nil
end

-- A tile is the file _tiles/<name>.qmd next to the data file. Its front
-- matter holds the title and the filter values; the text above <!--more-->
-- is shown on the tile, the whole text in the popup.
local function tile_context(name, tiles_dir, groups_by_key)
  local file = path.join({ tiles_dir, name .. ".qmd" })
  local content, meta = read_markdown(file)
  if not content then
    warn("tile file not found: " .. file)
    content, meta = {}, {}
  end

  -- Collect and validate the filter values of this tile.
  local match = {}
  for key, list in pairs(meta.filter or {}) do
    local group = groups_by_key[key]
    if not group then
      warn(string.format("tile %s: unknown filter '%s'", name, key))
    end
    local values = pandoc.List()
    for _, v in ipairs(list) do
      local s = stringify(v)
      if group and not group.option_keys[s] then
        warn(string.format("tile %s: unknown option '%s' for filter '%s'", name, s, key))
      end
      values:insert(s)
    end
    match[key] = values
  end

  local intro, details = {}, nil
  for _, b in ipairs(content) do
    if not details and is_more_marker(b) then
      details = {}
      for _, ib in ipairs(intro) do table.insert(details, ib:clone()) end
    elseif details then
      table.insert(details, b)
    else
      table.insert(intro, b)
    end
  end

  return {
    id = html_escape(name),
    title = meta.title and html_escape(stringify(meta.title)) or nil,
    filter = html_escape(pandoc.json.encode(match)),
    intro = slot(intro),
    details = details and slot(details) or nil,
  }
end

function Div(div)
  if not div.classes:includes("finder") then return nil end

  local doc_dir = path.directory(quarto.doc.input_file)
  local data_file = resolve(div.attributes["data"] or "data.yml", doc_dir)
  local yaml = read_file(data_file)
  if not yaml then
    warn("data file not found: " .. data_file)
    return nil
  end
  -- Pandoc parses YAML string values as markdown. Escape a leading block
  -- marker in double-quoted values so labels like ">500GB" survive.
  yaml = yaml:gsub('(:%s*)"([>#%-%+%*|])', '%1"\\\\%2')
  local data = pandoc.read("---\n" .. yaml .. "\n---\n", "markdown").meta

  quarto.doc.add_html_dependency({
    name = "finder",
    version = "0.1.0",
    scripts = { "finder.js" },
    stylesheets = { "finder.css" },
  })

  -- Normalise filter groups.
  local groups, groups_by_key = {}, {}
  for _, kv in ipairs(ordered(data.filter)) do
    local props = as_map(kv.value)
    local g = {
      key = kv.key,
      title = props.title and stringify(props.title) or kv.key,
      type = props.type and stringify(props.type) or "single",
      options = {},
      option_keys = {},
    }
    for _, o in ipairs(ordered(props.options)) do
      table.insert(g.options, { key = o.key, label = stringify(o.value) })
      g.option_keys[o.key] = true
    end
    table.insert(groups, g)
    groups_by_key[g.key] = g
  end

  local data_dir = path.directory(data_file)

  -- Tiles, in the order of the `tiles` list.
  local tiles_dir = path.join({ data_dir, "_tiles" })
  local tiles, listed = {}, {}
  for _, t in ipairs(data.tiles or {}) do
    local name = stringify(t)
    listed[name] = true
    table.insert(tiles, tile_context(name, tiles_dir, groups_by_key))
  end
  warn_unused(tiles_dir, listed, "tile in the tiles list of " .. data_file)

  local filter_dir = path.join({ data_dir, "_filter" })
  local group_ctx = {}
  for _, g in ipairs(groups) do table.insert(group_ctx, group_context(g, filter_dir)) end
  warn_unused(filter_dir, groups_by_key, "filter in " .. data_file)

  -- Templates live next to this filter, unless the page points elsewhere
  -- with `templates="dir"` (which must contain finder.html, group.html and
  -- tile.html).
  local template_dir = div.attributes["templates"]
    and resolve(div.attributes["templates"], doc_dir)
    or path.join({ path.directory(PANDOC_SCRIPT_FILE), "templates" })

  -- Keep the div itself, with any content written inside it above the
  -- finder, so that other classes on it still apply; e.g. Quarto's
  -- `.column-page` to make the finder wider than the text column. The
  -- `finder` class moves to the rendered finder inside it.
  for _, b in ipairs(render_template(template_dir, "finder.html",
      { groups = group_ctx, tiles = tiles })) do
    div.content:insert(b)
  end
  div.classes = div.classes:filter(function(c) return c ~= "finder" end)
  div.classes:insert("finder-container")
  div.attributes["data"] = nil
  div.attributes["templates"] = nil
  return div
end
