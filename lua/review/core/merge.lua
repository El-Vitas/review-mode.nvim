-- Three-way merge of comment lists, so two Neovim instances on the same repo do not overwrite
-- each other: `base` is what this instance last read or wrote, `mine` what it holds now and
-- `theirs` what is on disk.
local M = {}

--- The comment without its runtime fields, as it is stored.
function M.persistable(comment)
  local copy = {}
  for key, value in pairs(comment) do
    if key ~= "_extmark_id" then copy[key] = value end
  end
  return copy
end

local function by_id(comments)
  local index = {}
  for _, comment in ipairs(comments) do index[comment.id] = comment end
  return index
end

--- Copy of `comments` indexed by id, to be used as `base` later.
function M.snapshot(comments)
  return by_id(vim.tbl_map(function(comment) return vim.deepcopy(M.persistable(comment)) end, comments))
end

local function unchanged(comment, original)
  return original ~= nil and vim.deep_equal(M.persistable(comment), original)
end

-- Takes the other instance's version. The extmark only survives if the comment did not move:
-- otherwise syncing positions would push it back to where this instance had it.
local function adopt_theirs(mine, theirs)
  if vim.deep_equal(M.persistable(mine), M.persistable(theirs)) then return mine end
  if mine.lnum == theirs.lnum and mine.end_lnum == theirs.end_lnum then
    theirs._extmark_id = mine._extmark_id
  end
  return theirs
end

--- @return table[] merged
function M.merge(base, mine, theirs)
  local mine_by_id, theirs_by_id = by_id(mine), by_id(theirs)
  local merged = {}
  for _, their in ipairs(theirs) do
    local own = mine_by_id[their.id]
    if own then
      merged[#merged + 1] = unchanged(own, base[their.id]) and adopt_theirs(own, their) or own
    elseif not base[their.id] then
      merged[#merged + 1] = their
    end
  end
  for _, own in ipairs(mine) do
    if not theirs_by_id[own.id] and not unchanged(own, base[own.id]) then
      merged[#merged + 1] = own
    end
  end
  return merged
end

--- Do both lists store the same comments?
function M.same(left, right)
  return vim.deep_equal(M.snapshot(left), M.snapshot(right))
end

return M
