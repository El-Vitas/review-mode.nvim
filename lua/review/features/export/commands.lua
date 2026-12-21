local markdown = require("review.features.export.markdown")

local M = {}

-- Agent-ready header: if the agent is enabled (`_G.ReviewAgent` exists),
-- we prepend to the yank the RPC socket of this Neovim instance + the API, so
-- the agent has EVERYTHING it needs just by pasting the markdown (without asking
-- for the socket by hand). If the agent is not enabled, nothing is added.
local function agent_header()
  if _G.ReviewAgent == nil then return "" end
  local sock = vim.v.servername
  if not sock or sock == "" then return "" end
  return table.concat({
    "<!-- review.nvim agent",
    "socket: " .. sock,
    "connect: nvim --server <socket> --remote-expr 'luaeval(\"ReviewAgent.<fn>(...)\")'",
    "api: list(filter?) get(id) context(id) add(json) reply(id,text) resolve(id) unresolve(id) update(id,text) delete(id) clean_resolved(path?) is_modified(path) notify_changed(path)",
    "each comment below carries its `id:<id>` token to target it.",
    "-->",
    "",
    "",
  }, "\n")
end

local function copy_to_client(text)
  local ok, osc = pcall(require, "vim.ui.clipboard.osc52")
  if not ok then return end
  pcall(osc.copy("+"), vim.split(text, "\n", { plain = true }))
end

local function yank(text)
  if not text or text == "" then
    vim.notify("review.nvim: no comments", vim.log.levels.INFO)
    return
  end
  local payload = agent_header() .. text
  vim.fn.setreg("+", payload)
  copy_to_client(payload)
  vim.notify("review.nvim: comments copied to the clipboard", vim.log.levels.INFO)
end

local function yank_file(core)
  local relpath = core.git.rel_path(0)
  if not relpath then
    vim.notify("review.nvim: current buffer is not in the repo", vim.log.levels.WARN)
    return
  end
  yank(markdown.file(core, relpath))
end

local function yank_all(core)
  yank(markdown.all(core))
end

function M.setup(core, opts)
  opts = opts or {}
  local leader = opts.leader or "<leader>r"

  vim.api.nvim_create_user_command("ReviewYankFile", function() yank_file(core) end, {})
  vim.api.nvim_create_user_command("ReviewYankAll", function() yank_all(core) end, {})
  vim.api.nvim_create_user_command("Ryf", function() yank_file(core) end, {})
  vim.api.nvim_create_user_command("Rya", function() yank_all(core) end, {})

  -- Yank/export grouped under <leader>ry: yf = file, ya = all.
  vim.keymap.set("n", leader .. "yf", function() yank_file(core) end, { desc = "Review: yank comments (file)" })
  vim.keymap.set("n", leader .. "ya", function() yank_all(core) end, { desc = "Review: yank comments (all)" })
end

return M
