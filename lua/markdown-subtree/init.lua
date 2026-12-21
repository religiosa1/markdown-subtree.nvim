-- org-mode style subtree editing for markdown headings.
-- Every action works on the subtree whose heading owns the cursor line, returns true when it
-- acted, and reports why not (with org's messages) otherwise.
local Ops = require("markdown-subtree.ops")

local M = {}

local function notify(msg, level)
	vim.notify(msg, level or vim.log.levels.WARN, { title = "markdown-subtree" })
end

local function report(err)
	if err then
		notify(err)
		return false
	end
	return true
end

---@param opts? MarkdownSubtreeConfig
function M.setup(opts)
	require("markdown-subtree.config").setup(opts)
end

---Cursor is in a subtree: on or below a heading.
---@return boolean
function M.in_subtree()
	return Ops.current() ~= nil
end

---Cursor is on a heading line (any line of a setext heading).
---@return boolean
function M.is_heading()
	local subtree = Ops.current()
	if not subtree then
		return false
	end
	local row = vim.api.nvim_win_get_cursor(0)[1]
	return row <= subtree.headings[subtree.index].last
end

---Promotes every heading of the subtree one level (org-promote-subtree).
---@return boolean
function M.promote()
	return report(Ops.shift(-1))
end

---Demotes every heading of the subtree one level (org-demote-subtree).
---@return boolean
function M.demote()
	return report(Ops.shift(1))
end

---Decrements the level of the heading under the cursor only, not of its children
---(org-do-promote).
---@return boolean
function M.promote_heading()
	return report(Ops.shift(-1, true))
end

---Increments the level of the heading under the cursor only (org-do-demote).
---@return boolean
function M.demote_heading()
	return report(Ops.shift(1, true))
end

---Swaps the subtree with its previous sibling (org-move-subtree-up).
---@return boolean
function M.move_up()
	return report(Ops.move("up"))
end

---Swaps the subtree with its next sibling (org-move-subtree-down).
---@return boolean
function M.move_down()
	return report(Ops.move("down"))
end

---Goes to the next heading of the same level under the same parent, [count] times
---(org-forward-heading-same-level). Stays on the last one there is, like org.
---@param count? integer default v:count1
---@return boolean
function M.next_sibling(count)
	return report(Ops.goto_sibling("down", count or vim.v.count1))
end

---Goes to the previous heading of the same level under the same parent, [count] times
---(org-backward-heading-same-level). Stays on the first one there is, like org.
---@param count? integer default v:count1
---@return boolean
function M.prev_sibling(count)
	return report(Ops.goto_sibling("up", count or vim.v.count1))
end

---Adds an empty heading at the current subtree's level after the subtree, and starts insert
---mode on it (org-insert-heading, with org-insert-heading-respect-content as in doom emacs).
---@return boolean
function M.insert_heading()
	local ok = report(Ops.insert_heading())
	if ok then
		vim.cmd.startinsert({ bang = true })
	end
	return ok
end

---@class DeleteArgs
---@field register? string register to delete into; defaults to v:register, "_" discards

---Deletes the subtree into a register (org-cut-subtree).
---@param args? DeleteArgs
---@return boolean
function M.delete(args)
	return report(Ops.delete((args or {}).register or vim.v.register))
end

---@class RefileArgs
---@field scope? "buffer"|"dir" targets from the current buffer only, or from every markdown
---file of the project (see `refile.root_markers`). Default "buffer"

---Picks a heading with vim.ui.select and moves the subtree under it as its last child, or to
---the top level of a file (org-refile).
---@param args? RefileArgs
---@return boolean picker opened
function M.refile(args)
	return report(require("markdown-subtree.refile").refile((args or {}).scope or "buffer", notify))
end

---Visually selects the subtree: "a" the whole of it, "i" its body. A count, or repeating
---it in visual mode, selects the enclosing subtrees. For `x` and `o` mappings.
---@param ai_type "a"|"i"
function M.select_textobject(ai_type)
	local ranges = Ops.ranges(ai_type)
	local index = vim.v.count1
	local mode = vim.fn.mode()
	local visual = mode == "v" or mode == "V" or mode == "\22"
	-- a one-character selection is a fresh one, as with vim's own textobjects (`vap`)
	local growing = mode == "V" or (visual and not vim.deep_equal(vim.fn.getpos("v"), vim.fn.getpos(".")))
	if growing then
		local first, last = vim.fn.line("v"), vim.fn.line(".")
		first, last = math.min(first, last), math.max(first, last)
		-- skip the ranges the selection already covers
		while ranges[index] and ranges[index].first >= first and ranges[index].last <= last do
			index = index + 1
		end
	end
	local range = ranges[index] or ranges[#ranges]
	if not range then
		return
	end
	if visual then
		vim.cmd("normal! \27")
	end
	vim.api.nvim_win_set_cursor(0, { range.first, 0 })
	vim.cmd("normal! V")
	vim.api.nvim_win_set_cursor(0, { range.last, 0 })
end

---Subtree regions for a mini.ai custom textobject, innermost first:
---`custom_textobjects = { h = require("markdown-subtree").mini_ai_regions }`.
---@param ai_type "a"|"i"
---@return table[]
function M.mini_ai_regions(ai_type)
	return vim.tbl_map(function(range)
		local last_line = vim.fn.getline(range.last)
		return {
			from = { line = range.first, col = 1 },
			to = { line = range.last, col = math.max(1, #last_line) },
			vis_mode = "V",
		}
	end, Ops.ranges(ai_type))
end

return M
