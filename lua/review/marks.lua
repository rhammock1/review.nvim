local anchor = require("review.anchor")
local config = require("review.config")
local context = require("review.context")
local model = require("review.model")
local thread = require("review.thread")

local M = {}

M.ns = vim.api.nvim_create_namespace("review_marks")

local links = {
  PENDING = "DiagnosticHint", POSTED = "DiagnosticInfo",
  RESPONDED = "DiagnosticOk", RESOLVED = "Comment",
}
for status, link in pairs(links) do
  vim.api.nvim_set_hl(0, "Review" .. status, { link = link, default = true })
end

-- Where comments overlap, the bar shows the status that most needs the user.
-- All stay below the status icons (20) and the open popup's bar (30).
local BAR_PRIORITY = { RESPONDED = 19, POSTED = 18, PENDING = 17, RESOLVED = 16 }

local function label(c, moved)
  local s = "💬 " .. #c.thread
  local last = c.thread[#c.thread]
  if c.status == "RESPONDED" and last and last.author == "agent" then
    s = s .. " · agent replied"
  end
  if thread.working(c) then s = s .. " · agent working" end
  if moved then s = s .. " · outdated" end
  return s
end

--- Visible comments for this buffer's path/side, each with its located range.
---@return { comment: review.Comment, loc: { start: integer, finish: integer, moved: boolean } }[]
local function located(bufnr, review, toplevel)
  local info = context.for_buffer(bufnr)
  if not info or (toplevel and info.toplevel ~= toplevel) then return {} end
  local lines = vim.api.nvim_buf_get_lines(bufnr, 0, -1, false)
  local out = {}
  for _, c in ipairs(model.visible(review, config.options.show_resolved)) do
    if c.path == info.path and c.side == info.side then
      table.insert(out, { comment = c, loc = anchor.locate(lines, c) })
    end
  end
  return out
end

---@param bufnr integer
---@param review review.Review
---@param toplevel? string only mark buffers from this repo
function M.refresh(bufnr, review, toplevel)
  if not vim.api.nvim_buf_is_valid(bufnr) then return end
  vim.api.nvim_buf_clear_namespace(bufnr, M.ns, 0, -1)
  for _, item in ipairs(located(bufnr, review, toplevel)) do
    local c = item.comment
    local sign = config.options.signs[c.status] or "?"
    pcall(vim.api.nvim_buf_set_extmark, bufnr, M.ns, item.loc.start - 1, 0, {
      sign_text = sign ~= "" and sign or nil,
      sign_hl_group = "Review" .. tostring(c.status),
      virt_text = { { label(c, item.loc.moved), "Comment" } },
      virt_text_pos = "eol",
      priority = 20,
    })
    if config.options.range_bar then
      for l = item.loc.start + 1, item.loc.finish do
        pcall(vim.api.nvim_buf_set_extmark, bufnr, M.ns, l - 1, 0, {
          sign_text = "▎",
          sign_hl_group = "Review" .. tostring(c.status),
          priority = BAR_PRIORITY[c.status] or 15,
        })
      end
    end
  end
end

function M.refresh_all(review, toplevel)
  for _, b in ipairs(vim.api.nvim_list_bufs()) do
    if vim.api.nvim_buf_is_loaded(b) then M.refresh(b, review, toplevel) end
  end
end

--- First lines of the visible comments in a buffer, in order.
---@return integer[]
function M.starts(bufnr, review, toplevel)
  local seen, out = {}, {}
  for _, item in ipairs(located(bufnr, review, toplevel)) do
    if not seen[item.loc.start] then
      seen[item.loc.start] = true
      table.insert(out, item.loc.start)
    end
  end
  table.sort(out)
  return out
end

--- Every visible comment covering a line, by first line, then age.
---@return { comment: review.Comment, loc: { start: integer, finish: integer, moved: boolean } }[]
function M.comments_at(bufnr, lnum, review, toplevel)
  if bufnr == 0 then bufnr = vim.api.nvim_get_current_buf() end
  local out = {}
  for i, item in ipairs(located(bufnr, review, toplevel)) do
    if lnum >= item.loc.start and lnum <= item.loc.finish then
      item.order = i
      table.insert(out, item)
    end
  end
  table.sort(out, function(a, b)
    if a.loc.start ~= b.loc.start then return a.loc.start < b.loc.start end
    local ac, bc = tostring(a.comment.created_at or ""), tostring(b.comment.created_at or "")
    if ac ~= bc then return ac < bc end
    return a.order < b.order
  end)
  return out
end

--- The narrowest comment covering a line (the most specific one).
---@return review.Comment|nil, { start: integer, finish: integer, moved: boolean }|nil
function M.comment_at(bufnr, lnum, review, toplevel)
  local best
  for _, item in ipairs(M.comments_at(bufnr, lnum, review, toplevel)) do
    if not best or item.loc.finish - item.loc.start < best.loc.finish - best.loc.start then best = item end
  end
  if best then return best.comment, best.loc end
end

return M
