-- Narrow phone-width layout: full-screen tree and modals, split fallback.
-- Runs INSIDE nvim with the real config against fixture.sh's synthetic repo.
local R = assert(os.getenv("REVIEW_E2E_DIR"))
local _of = os.getenv("REVIEW_E2E_OUT")
local fails = 0
local function log(s)
  if _of then
    local fd = io.open(_of, "a")
    if fd then fd:write(s, "\n"); fd:close() end
  end
end
local function ck(cond, tag)
  if cond then log("ok   " .. tag) else fails = fails + 1; log("FAIL " .. tag) end
end
local function tc(k) return vim.api.nvim_replace_termcodes(k, true, false, true) end
local function wait(ms) vim.wait(ms or 500, function() return false end, 10) end
local function press(k) vim.api.nvim_feedkeys(tc(k), "x", false); wait(600) end

vim.o.columns, vim.o.lines = 52, 37
wait(200)
local screen = require("config.screen")
ck(vim.o.timeoutlen == 800 and vim.o.numberwidth == 2, "N0 narrow gutter and leader timeout")
ck(screen.is_narrow(), "N0b narrow helper")
vim.cmd("edit " .. vim.fn.fnameescape(R .. "/src/keep.ts")); wait(500)

local core = require("review.core")
local function nt_info()
  for _, w in ipairs(vim.api.nvim_tabpage_list_wins(0)) do
    local b = vim.api.nvim_win_get_buf(w)
    if vim.bo[b].filetype == "neo-tree" then
      local ok_s, s = pcall(vim.api.nvim_buf_get_var, b, "neo_tree_source")
      local ok_p, p = pcall(vim.api.nvim_buf_get_var, b, "neo_tree_position")
      return { win = w, source = ok_s and s or nil, position = ok_p and p or nil,
        width = vim.api.nvim_win_get_width(w) }
    end
  end
end
local function current_is_file(rel)
  return vim.bo.filetype ~= "neo-tree" and vim.api.nvim_buf_get_name(0) == R .. "/" .. rel
end

press(" s")
local info = nt_info()
ck(info and info.position == "current" and info.source == "git_status"
  and #vim.api.nvim_tabpage_list_wins(0) == 1 and info.width == 52,
  "N1 <leader>s opens changed full width")

press(" s")
info = nt_info()
ck(info and info.position == "current" and info.source == "filesystem",
  "N2 <leader>s toggles to all full width")

press(" s")
info = nt_info()
ck(info and info.source == "git_status", "N3 back to changed")

vim.o.lines = 20; wait(400)
info = nt_info()
ck(info ~= nil and info.position == "current", "N4 resize height keeps tree open")
vim.o.lines = 37; wait(400)
info = nt_info()
ck(info ~= nil and info.position == "current", "N5 height back keeps tree open")

-- Focus is inside the tree here: shortcuts must work from there too.
press("q")
ck(current_is_file("src/keep.ts") and #vim.api.nvim_tabpage_list_wins(0) == 1,
  "N6 q closes tree and restores file")

press(" s")
info = nt_info()
ck(info and info.source == "filesystem" and info.position == "current" and info.width == 52,
  "N7 <leader>s after close alternates to all full width")

press(" e")
ck(current_is_file("src/keep.ts") and #vim.api.nvim_tabpage_list_wins(0) == 1,
  "N8 <leader>e inside tree closes and restores file")

press(" s")
info = nt_info()
ck(info and info.source == "git_status" and info.position == "current",
  "N8b <leader>s alternates back to changed")

press(" e")
ck(current_is_file("src/keep.ts"), "N8c <leader>e inside changed tree closes and restores file")

press(" e")
info = nt_info()
ck(info and info.source == "git_status" and info.position == "current",
  "N8d <leader>e reopens last source (changes) full width")

press(" e")
ck(current_is_file("src/keep.ts"), "N8e <leader>e closes and restores file again")

press(" s")
info = nt_info()
ck(info and info.source == "filesystem" and info.position == "current",
  "N8f <leader>s chooses opposite of last opened source")
press("q")
ck(current_is_file("src/keep.ts"), "N8g q restores file")

local views = require("review.features.views")
views.set(core, "split"); wait(300)
ck(views.mode == "inline", "N9 split falls back to inline on narrow terminal")
views.set(core, "normal"); wait(300)

press(" rc")
local pwin = vim.api.nvim_get_current_win()
local pcfg = vim.api.nvim_win_get_config(pwin)
ck(pcfg.relative ~= "" and pcfg.width <= 52 and pcfg.height <= 37,
  "N10 comment popup fits narrow window")
vim.cmd("stopinsert")
vim.api.nvim_feedkeys(tc("q"), "x", false); wait(400)

local c = core.state.add({ path = "src/keep.ts", lnum = 2, text = string.rep("long comment ", 8), author = "user" })
core.state.add({ path = "src/keep.ts", lnum = 2, text = string.rep("long agent reply ", 8),
  author = "agent", reply_to = c.id })
vim.api.nvim_set_current_buf(vim.fn.bufnr(R .. "/src/keep.ts"))
vim.api.nvim_win_set_cursor(0, { 2, 0 }); wait(200)
press(" rp")
local mode = require("review.features.comments.mode")
local pw = mode._peek_wins[1]
ck(pw and vim.api.nvim_win_is_valid(pw) and vim.api.nvim_win_get_config(pw).width <= 52,
  "N11 peek card fits narrow window")
press("q")
core.state.remove(c.id)

log("TOTAL fails=" .. fails)
log("__DONE__")
vim.cmd("qa!")
