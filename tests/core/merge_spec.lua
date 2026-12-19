local store = require("review.core.store")
local state = require("review.core.state")
local merge = require("review.core.merge")

local function comment(id, text, lnum)
  return { id = id, path = "a.ts", lnum = lnum or 1, end_lnum = lnum or 1, text = text }
end

local function texts(comments)
  local out = vim.tbl_map(function(c) return c.text end, comments)
  table.sort(out)
  return out
end

describe("core.merge", function()
  it("keeps what both instances added", function()
    local merged = merge.merge({}, { comment("a", "mine") }, { comment("b", "theirs") })
    assert.are.same({ "mine", "theirs" }, texts(merged))
  end)

  it("a removal on either side stays removed", function()
    local base = merge.snapshot({ comment("a", "one"), comment("b", "two") })
    local merged = merge.merge(base, { comment("b", "two") }, { comment("a", "one") })
    assert.are.same({}, texts(merged))
  end)

  it("the side that edited a comment wins over the side that did not", function()
    local base = merge.snapshot({ comment("a", "old"), comment("b", "old") })
    local merged = merge.merge(base,
      { comment("a", "edited here"), comment("b", "old") },
      { comment("a", "old"), comment("b", "edited there") })
    assert.are.same({ "edited here", "edited there" }, texts(merged))
  end)

  it("drops the extmark of a comment the other instance moved", function()
    local base = merge.snapshot({ comment("a", "x", 1) })
    local mine = comment("a", "x", 1)
    mine._extmark_id = 3
    local merged = merge.merge(base, { mine }, { comment("a", "x", 5) })
    assert.are.equal(5, merged[1].lnum)
    assert.is_nil(merged[1]._extmark_id)
  end)
end)

describe("core.state with another instance on the same repo", function()
  local repo

  before_each(function()
    repo = vim.fn.tempname()
    vim.fn.mkdir(repo, "p")
    store.root_fn = function() return repo end
    state._reset()
    state.load()
  end)

  local function other_instance_saves(comments)
    store.save({ version = 1, comments = comments }, repo)
  end

  it("persist keeps the comments the other instance saved", function()
    other_instance_saves({ comment("other", "from B") })
    state.add({ path = "a.ts", lnum = 1, text = "from A" })
    state.persist()
    assert.are.same({ "from A", "from B" }, texts(store.load(repo).comments))
  end)

  it("refresh brings them in without writing", function()
    other_instance_saves({ comment("other", "from B") })
    state.refresh()
    assert.are.same({ "from B" }, texts(state.all()))
  end)
end)

describe("core.store in a git worktree", function()
  it("saves inside the git folder that the .git file points to", function()
    local base = vim.fn.tempname()
    local git_dir, worktree = base .. "/main/.git/worktrees/wt", base .. "/wt"
    vim.fn.mkdir(git_dir, "p")
    vim.fn.mkdir(worktree, "p")
    vim.fn.writefile({ "gitdir: " .. git_dir }, worktree .. "/.git")
    assert.is_true(store.save({ version = 1, comments = { comment("a", "x") } }, worktree))
    assert.are.equal(1, vim.fn.filereadable(git_dir .. "/review.nvim/comments.json"))
  end)
end)
