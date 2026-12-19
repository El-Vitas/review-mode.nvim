local M = {}

--- At most `max_chars` characters, ending in "…" when something was cut. Counts characters and
--- not bytes: a byte cut splits "ñ" or an accent in half.
--- @param text string
--- @param max_chars integer
--- @return string
function M.truncate(text, max_chars)
  if vim.fn.strchars(text) <= max_chars then return text end
  return vim.fn.strcharpart(text, 0, max_chars - 1) .. "…"
end

return M
