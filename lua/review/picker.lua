local export = require("review.export")
local model = require("review.model")

local M = {}

local function entry_text(c)
  local first = vim.split((c.thread[1] or {}).body or "", "\n", { plain = true })[1]
  return string.format("%-9s %s:%d  %s", c.status, c.path, c.line_start, first)
end

---@param review review.Review
---@param actions { jump: fun(c), reply: fun(c), edit: fun(c), delete: fun(c), toggle_resolved: fun(c), refresh: fun(): review.Review }
---@param opts? { show_resolved?: boolean, select_id?: string, default_text?: string }
function M.open(review, actions, opts)
  opts = opts or {}
  local ok = pcall(require, "telescope")
  if not ok then
    vim.notify("review: telescope.nvim is required for :ReviewList", vim.log.levels.ERROR)
    return
  end
  local pickers = require("telescope.pickers")
  local finders = require("telescope.finders")
  local previewers = require("telescope.previewers")
  local conf = require("telescope.config").values
  local tactions = require("telescope.actions")
  local state = require("telescope.actions.state")

  local items = model.visible(review, opts.show_resolved)

  local function run(fn, close_first)
    return function(bufnr)
      local sel = state.get_selected_entry()
      if not sel then return end
      if close_first then tactions.close(bufnr) end
      fn(sel.value, bufnr)
    end
  end

  --- The comments as listed now, top to bottom of the sort order.
  local function listed(bufnr)
    local out = {}
    local picker = state.get_current_picker(bufnr)
    if picker and picker.manager then
      for entry in picker.manager:iter() do table.insert(out, entry.value) end
    end
    return out
  end

  --- Rebuild the list after an action, keeping the user's place: the same
  --- comment if it's still shown, otherwise the one after it (or before, at the end).
  local function reopen(bufnr, show_resolved, current)
    local shown = listed(bufnr)
    local text = state.get_current_line()
    tactions.close(bufnr)
    vim.schedule(function()
      local review = actions.refresh()
      local visible = {}
      for _, c in ipairs(model.visible(review, show_resolved)) do visible[c.id] = true end
      local select_id
      if current then
        for i, c in ipairs(shown) do
          if c.id == current.id then
            -- Positions, not a list of entries: one can be missing at either end.
            for _, j in ipairs({ i, i + 1, i - 1 }) do
              local n = shown[j]
              if n and visible[n.id] then select_id = n.id break end
            end
          end
        end
      end
      M.open(review, actions, { show_resolved = show_resolved, select_id = select_id, default_text = text })
    end)
  end

  local placing = opts.select_id ~= nil
  pickers.new({}, {
    default_text = opts.default_text ~= "" and opts.default_text or nil,
    -- Put the cursor back on the comment the user was at. Telescope finishes
    -- loading more than once and resets the selection each time, so do it every
    -- time until the user first changes the prompt, and never after.
    on_complete = { function(picker)
      if not placing then return end
      if picker:_get_prompt() ~= (opts.default_text or "") then
        placing = false
        return
      end
      local index = 0
      for entry in picker.manager:iter() do
        index = index + 1
        if entry.value.id == opts.select_id then
          picker:set_selection(picker:get_row(index))
          return
        end
      end
    end },
    prompt_title = string.format("Review %s #%d%s", review.branch, review.number,
      opts.show_resolved and " (all)" or ""),
    finder = finders.new_table({
      results = items,
      entry_maker = function(c)
        local text = entry_text(c)
        return { value = c, display = text, ordinal = text }
      end,
    }),
    sorter = conf.generic_sorter({}),
    previewer = previewers.new_buffer_previewer({
      title = "Comment",
      define_preview = function(self, entry)
        vim.api.nvim_buf_set_lines(self.state.bufnr, 0, -1, false, export.render_comment(entry.value))
        vim.bo[self.state.bufnr].filetype = "markdown"
        -- Wrap long messages at words. Telescope shows this buffer in its
        -- preview window only after this returns, and a buffer switch resets
        -- buffer-local window options, so set them as Telescope does.
        for _, name in ipairs({ "wrap", "linebreak", "breakindent" }) do
          vim.wo[self.state.winid][name] = true
        end
      end,
    }),
    attach_mappings = function(bufnr, map)
      tactions.select_default:replace(run(function(c) actions.jump(c) end, true))
      map({ "i", "n" }, "<C-r>", run(function(c) actions.reply(c) end, true))
      map({ "i", "n" }, "<C-e>", run(function(c) actions.edit(c) end, true))
      map({ "i", "n" }, "<M-d>", run(function(c, b)
        if c.status ~= "PENDING" and vim.fn.confirm("Delete posted comment?", "&Yes\n&No", 2) ~= 1 then return end
        actions.delete(c)
        reopen(b, opts.show_resolved, c)
      end))
      map({ "i", "n" }, "<M-r>", run(function(c, b)
        actions.toggle_resolved(c)
        reopen(b, opts.show_resolved, c)
      end))
      map({ "i", "n" }, "<M-h>", function(b) reopen(b, not opts.show_resolved, (state.get_selected_entry() or {}).value) end)
      return true
    end,
  }):find()
end

return M
