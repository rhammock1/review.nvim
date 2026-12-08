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

  -- In Telescope's default layout the first entry is at the bottom, so <C-p>
  -- moves to the next comment.
  -- Telescope's prompt and actions only run from Neovim's input loop, so these
  -- drive a second Neovim over RPC.
  describe("after an action rebuilds the list", function()
    local chan
    local function lua(code, ...) return vim.rpcrequest(chan, "nvim_exec_lua", code, { ... }) end
    local function keys(k) vim.rpcrequest(chan, "nvim_input", k) end
    -- The selected comment, or nil while the list isn't up.
    local function selected()
      local id = lua([[
        local ok, state = pcall(require, "telescope.actions.state")
        local e = ok and state.get_selected_entry()
        return vim.bo.filetype == "TelescopePrompt" and e and e.value.id or nil
      ]])
      return id ~= vim.NIL and id or nil
    end
    local function wait_for(id) return vim.wait(3000, function() return selected() == id end, 30) end
    before_each(function()
      local root = vim.fn.fnamemodify(debug.getinfo(1, "S").source:sub(2), ":p:h:h")
      local deps = vim.env.REVIEW_TEST_DEPS
      if not deps or deps == "" then deps = vim.fn.stdpath("data") .. "/lazy" end
      chan = vim.fn.jobstart({ vim.v.progpath, "--embed", "--headless", "--clean", "--cmd",
        "set rtp^=" .. root .. " rtp+=" .. deps .. "/plenary.nvim," .. deps .. "/telescope.nvim" }, { rpc = true })
      lua([[
        vim.o.columns, vim.o.lines = 200, 50
        require("review.config").setup()
        local review = { branch = "x", number = 1, comments = {} }
        for i = 1, 4 do
          table.insert(review.comments, { id = "c_" .. i, status = "POSTED", path = "a.txt", side = "new",
            line_start = i, line_end = i, snippet = "x", created_at = tostring(i),
            thread = { { id = "m_" .. i, author = "user", body = "note " .. i, at = "1" } } })
        end
        _G.review = review
        local actions = {
          toggle_resolved = function(c) c.status = c.status == "RESOLVED" and "POSTED" or "RESOLVED" end,
          delete = function(c) c.deleted = true end,
          refresh = function() return review end,
        }
        require("review.picker").open(review, actions, {})
      ]])
      -- Keys sent before the list is up are lost.
      assert.is_true(wait_for("c_1"))
    end)
    after_each(function() vim.fn.jobstop(chan) end)

    it("resolving keeps the cursor in place, on the next comment", function()
      keys("<C-p>")
      assert.is_true(wait_for("c_2"))
      keys("<M-r>")
      assert.is_true(vim.wait(3000, function() return lua([[return _G.review.comments[2].status]]) == "RESOLVED" end, 20))
      assert.is_true(wait_for("c_3"))
    end)

    it("resolving the last comment moves to the one before", function()
      keys("<C-p><C-p><C-p>")
      assert.is_true(wait_for("c_4"))
      keys("<M-r>")
      assert.is_true(vim.wait(3000, function() return lua([[return _G.review.comments[4].status]]) == "RESOLVED" end, 20))
      assert.is_true(wait_for("c_3"))
    end)

    it("showing resolved comments keeps the same one selected, and keeps the filter", function()
      local function prompt() return (lua([[return vim.api.nvim_get_current_line():gsub("^%S*%s*", "")]])) end
      local function title() return lua([[
        local ok, state = pcall(require, "telescope.actions.state")
        local p = ok and state.get_current_picker(vim.api.nvim_get_current_buf())
        return p and p.prompt_title or ""
      ]]) end
      keys("<C-p>")
      assert.is_true(wait_for("c_2"))
      keys("<M-r>")
      assert.is_true(wait_for("c_3"))
      -- Typing re-sorts in the background and resets to the top entry; let it
      -- settle before moving.
      -- Telescope filters as each letter arrives; wait until it has finished
      -- loading for the whole word, or a late reset undoes the next move.
      local function loaded_for(text)
        return lua([[
          local state = require("telescope.actions.state")
          local p = state.get_current_picker(vim.api.nvim_get_current_buf())
          if not p then return false end
          if not p._rv_watch then
            p._rv_watch = true
            p:register_completion_callback(function(picker) picker._rv_loaded = picker:_get_prompt() end)
          end
          return p._rv_loaded == ...
        ]], text)
      end
      loaded_for("") -- start listening before typing
      keys("note")
      assert.is_true(vim.wait(3000, function() return loaded_for("note") == true end, 30))
      -- A filter can reorder entries that match equally well, so use whichever
      -- comment this lands on rather than assuming one.
      local start = selected()
      keys("<C-p>")
      local chosen
      assert.is_true(vim.wait(3000, function()
        chosen = selected()
        return chosen ~= nil and chosen ~= start
      end, 30))
      keys("<M-h>")
      -- The reopened list shows resolved ones, "(all)": wait for it, not the old one.
      assert.is_true(vim.wait(3000, function() return title():find("(all)", 1, true) ~= nil end, 30))
      assert.is_true(vim.wait(3000, function() return prompt() == "note" and selected() == chosen end, 30))
    end)

    it("stops placing the cursor once you've changed the prompt", function()
      keys("<C-p>")
      assert.is_true(wait_for("c_2"))
      keys("<M-r>")
      assert.is_true(wait_for("c_3"))
      keys("<C-p>")
      assert.is_true(wait_for("c_4"))
      keys("x")
      vim.wait(300)
      keys("<BS>")
      -- Telescope itself goes back to the top entry when the prompt changes;
      -- what must not happen is a snap back to the comment we restored (c_3).
      assert.is_true(wait_for("c_1"))
      vim.wait(500)
      assert.equals("c_1", selected())
    end)
  end)
end)
