local picker = require("review.picker")
require("review.config").setup()

describe("picker", function()
  local function preview_win()
    for _, w in ipairs(vim.api.nvim_list_wins()) do
      local b = vim.api.nvim_win_get_buf(w)
      if vim.bo[b].filetype == "markdown" and table.concat(vim.api.nvim_buf_get_lines(b, 0, -1, false), "\n"):find("a long", 1, true) then
        return w
      end
    end
  end

  it("wraps the preview at words", function()
    local body = ("a long question about this code "):rep(12)
    local review = { branch = "feat/x", number = 1, comments = {
      { id = "c_1", status = "POSTED", path = "a.txt", side = "new", line_start = 2, line_end = 2, snippet = "line 2",
        thread = { { id = "m_1", author = "user", body = body, at = "1" } } } } }
    -- Telescope hides its preview below 120 columns.
    vim.o.columns, vim.o.lines = 200, 50
    picker.open(review, {}, {})
    assert.is_true(vim.wait(3000, function() return preview_win() ~= nil end, 20))
    local w = preview_win()
    assert.is_true(vim.wo[w].wrap)
    assert.is_true(vim.wo[w].linebreak)
    vim.api.nvim_feedkeys(vim.api.nvim_replace_termcodes("<Esc><Esc>", true, false, true), "x", false)
  end)
end)
