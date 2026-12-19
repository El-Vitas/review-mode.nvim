local text = require("review.core.text")

describe("core.text", function()
  it("leaves short text alone", function()
    assert.are.equal("año", text.truncate("año", 3))
  end)

  it("cuts by characters, never in the middle of one", function()
    assert.are.equal("ññ…", text.truncate("ññññ", 3))
  end)
end)
