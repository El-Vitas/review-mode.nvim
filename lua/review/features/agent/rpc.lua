local reconcile = require("review.features.agent.reconcile")
local clean = require("review.core.merge").persistable

local M = {}

-- Limits on what the API accepts. What arrives over RPC is written by an agent
-- that can make mistakes: a value of the wrong type got persisted and broke the
-- render on every startup, and a huge range froze the editor.
local MAX_TEXT = 64 * 1024
local MAX_PATH = 4096
local MAX_LNUM = 10000000
local MAX_CONTEXT_LINES = 500

local function decode_maybe(x)
  if type(x) == "string" then
    -- luanil: a JSON `null` arrives as nil and not as vim.NIL (which is truthy).
    local ok, d = pcall(vim.json.decode, x, { luanil = { object = true, array = true } })
    if not ok then return nil end
    return d
  end
  return x
end

local function is_lnum(n)
  return type(n) == "number" and n == math.floor(n) and n >= 1 and n <= MAX_LNUM
end

local function is_text(s)
  return type(s) == "string" and #s <= MAX_TEXT and vim.trim(s) ~= ""
end

--- Path relative to the repo and not escaping it: neither absolute nor with `..` segments.
local function is_relpath(p)
  if type(p) ~= "string" or p == "" or #p > MAX_PATH or p:sub(1, 1) == "/" then return false end
  for seg in p:gmatch("[^/]+") do
    if seg == ".." then return false end
  end
  return true
end

--- Finds the open bufnr for a relpath (or nil). Compares by relative path
--- resolved from the buffer's own root (symlinks included): comparing the buffer
--- name against `cwd root .. relpath` failed if the cwd was not the root
--- or the file was opened through a symlink, and then `is_modified`
--- answered false despite unsaved changes.
local function buf_for_path(core, relpath)
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) and vim.bo[b].buftype == "" and core.git.rel_path(b) == relpath then
      return b
    end
  end
  return nil
end

--- Lines `first`..`last` of a repo file: from the open buffer if there is one, else from disk.
local function file_lines(core, path, first, last)
  local buf = buf_for_path(core, path)
  if buf then return vim.api.nvim_buf_get_lines(buf, first - 1, last, false) end
  local root = core.git.root()
  local full = root and (root:gsub("/$", "") .. "/" .. path) or nil
  -- Confined to the repo also after resolving symlinks.
  local real, real_root = full and vim.uv.fs_realpath(full), root and vim.uv.fs_realpath(root)
  if not (real and real_root and vim.startswith(real, real_root .. "/")) then return {} end
  local ok, disk = pcall(vim.fn.readfile, real, "", last)
  if not ok then return {} end
  return vim.list_slice(disk, first, last)
end

function M.list(core, filter_json)
  local filter = decode_maybe(filter_json)
  if filter_json ~= nil and type(filter) ~= "table" then return "[]" end -- broken filter: nothing
  filter = filter or {}
  local out = {}
  for _, c in ipairs(core.state.all()) do
    local ok = true
    if filter.author ~= nil and c.author ~= filter.author then ok = false end
    if filter.path ~= nil and c.path ~= filter.path then ok = false end
    if filter.resolved ~= nil and (not not c.resolved) ~= filter.resolved then ok = false end
    if filter.answered ~= nil then
      local answered = #core.state.replies(c.id) > 0
      if answered ~= filter.answered then ok = false end
    end
    if ok then out[#out + 1] = clean(c) end
  end
  if #out == 0 then return "[]" end
  return vim.json.encode(out)
end

function M.get(core, id)
  local c = core.state.by_id(id)
  if not c then return "null" end
  local obj = clean(c)
  obj.replies = {}
  for _, r in ipairs(core.state.replies(id)) do obj.replies[#obj.replies + 1] = clean(r) end
  return vim.json.encode(obj)
end

function M.context(core, id)
  local c = core.state.by_id(id)
  if not c then return "null" end
  local lines = {}
  -- FILE comment: there are no context lines (it applies to the whole file).
  if c.file_level or not c.lnum then
    return vim.json.encode({ comment = clean(c), lines = lines })
  end
  if not is_relpath(c.path) then return vim.json.encode({ comment = clean(c), lines = lines }) end
  local first = c.lnum
  local last = math.min(c.end_lnum or c.lnum, first + MAX_CONTEXT_LINES - 1)
  return vim.json.encode({ comment = clean(c), lines = file_lines(core, c.path, first, last) })
end

function M.add(core, json_or_table)
  local data = decode_maybe(json_or_table)
  if type(data) ~= "table" or not is_relpath(data.path) or not is_text(data.text) then return "" end
  -- FILE comment (file_level, no line) or line/range comment.
  local file_level = data.file_level == true
  if not file_level then
    if not is_lnum(data.lnum) then return "" end
    if data.end_lnum ~= nil and not (is_lnum(data.end_lnum) and data.end_lnum >= data.lnum) then return "" end
  end
  -- An agent may sign with its own name, but not as the human.
  local author = data.author
  if author == nil then author = "agent" end
  if type(author) ~= "string" or author == "" or author == "user" or #author > 64 then return "" end
  -- Only these fields: the client does not set id, resolved, reply_to or internal fields.
  local c = core.state.add({
    path = data.path,
    lnum = (not file_level) and data.lnum or nil,
    end_lnum = (not file_level) and data.end_lnum or nil,
    file_level = file_level or nil,
    text = data.text,
    author = author,
    -- What lets the comment follow its line when the file changes while it is closed.
    anchor_text = (not file_level) and file_lines(core, data.path, data.lnum, data.lnum)[1] or nil,
  })
  core.state.persist()
  return c.id
end

function M.reply(core, parent_id, text)
  local parent = core.state.by_id(parent_id)
  if not parent or not is_text(text) then return "" end
  local c = core.state.add({
    path = parent.path,
    lnum = parent.lnum,
    end_lnum = parent.end_lnum,
    text = text,
    author = "agent",
    reply_to = parent_id,
  })
  core.state.persist()
  return c.id
end

local function set_resolved(core, id, value)
  local ok = core.state.update(id, { resolved = value })
  if ok then core.state.persist() end
  return ok
end

function M.resolve(core, id) return set_resolved(core, id, true) end
function M.unresolve(core, id) return set_resolved(core, id, false) end

function M.update(core, id, text)
  if not is_text(text) then return false end
  local ok = core.state.update(id, { text = text })
  if ok then core.state.persist() end
  return ok
end

function M.delete(core, id)
  local ok = core.state.remove(id)
  if ok then core.state.persist() end
  return ok
end

function M.clean_resolved(core, path)
  local ids = {}
  for _, c in ipairs(core.state.all()) do
    if c.resolved and (path == nil or c.path == path) then ids[#ids + 1] = c.id end
  end
  for _, id in ipairs(ids) do core.state.remove(id) end
  if #ids > 0 then core.state.persist() end
  return #ids
end

function M.is_modified(core, path)
  local b = buf_for_path(core, path)
  if not b then return false end
  return vim.bo[b].modified
end

function M.notify_changed(core, path)
  local b = buf_for_path(core, path)
  if not b then return false end
  return reconcile.patch(core, b) == "applied"
end

return M
