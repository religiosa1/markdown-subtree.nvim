-- Buffer edits on the subtree under the cursor.
local Headings = require("markdown-subtree.headings")
local Model = require("markdown-subtree.model")

local M = {}

---@class Subtree
---@field buf integer
---@field headings Heading[] all headings of the buffer
---@field index integer root heading of the subtree
---@field stop integer index past the subtree's headings
---@field first integer first line
---@field last integer last line, trailing blank lines included

---@param buf integer
---@param headings Heading[]
---@param index integer
---@return Subtree
local function subtree_at(buf, headings, index)
	return {
		buf = buf,
		headings = headings,
		index = index,
		stop = Model.end_index(headings, index),
		first = headings[index].first,
		last = Model.last_line(headings, index, vim.api.nvim_buf_line_count(buf)),
	}
end

---Subtree owning the cursor line.
---@return Subtree? subtree
---@return string? err
function M.current()
	local buf = vim.api.nvim_get_current_buf()
	local headings, err = Headings.from_buffer(buf)
	if not headings then
		return nil, err
	end
	local index = Model.at(headings, vim.api.nvim_win_get_cursor(0)[1])
	if not index then
		return nil, "Before first heading"
	end
	return subtree_at(buf, headings, index)
end

---Changes every heading level of the subtree by `delta`, keeping the cursor on its text.
---@param delta integer
---@param heading_only? boolean only the heading under the cursor (org-do-promote/demote)
---@return string? err
function M.shift(delta, heading_only)
	local subtree, err = M.current()
	if not subtree then
		return err
	end
	local root = subtree.headings[subtree.index]
	if heading_only and vim.api.nvim_win_get_cursor(0)[1] > root.last then
		return "Not on a heading"
	end
	local headings = vim.list_slice(subtree.headings, subtree.index, heading_only and subtree.index or subtree.stop - 1)
	err = Model.check_shift(headings, delta)
	if err then
		return err
	end
	local row, col = unpack(vim.api.nvim_win_get_cursor(0))
	-- bottom-up, so the line numbers of the headings still to go stay valid
	for k = #headings, 1, -1 do
		local heading = headings[k]
		local old = vim.api.nvim_buf_get_lines(subtree.buf, heading.first - 1, heading.last, false)
		local new = Model.rewrite(old, heading, heading.level + delta)
		vim.api.nvim_buf_set_lines(subtree.buf, heading.first - 1, heading.last, false, new)
		if row > heading.last then
			row = row - (#old - #new)
		elseif row >= heading.first then
			row, col = heading.first, heading.setext and 0 or math.max(0, col + delta)
		end
	end
	vim.api.nvim_win_set_cursor(0, { row, col })
end

---Adds an empty heading at the level of the one owning the cursor, after its subtree
---(org-insert-heading with org-insert-heading-respect-content), and puts the cursor on it.
---@return string? err
function M.insert_heading()
	local buf = vim.api.nvim_get_current_buf()
	local headings, err = Headings.from_buffer(buf)
	if not headings then
		return err
	end
	local row = vim.api.nvim_win_get_cursor(0)[1]
	local line_count = vim.api.nvim_buf_line_count(buf)
	local index = Model.at(headings, row)
	local level, last = 1, row -- no headings at all: below the cursor line
	if index then
		level, last = headings[index].level, Model.last_line(headings, index, line_count)
	elseif headings[1] then
		last = headings[1].first - 1
	end
	local new = { string.rep("#", level) .. " " }
	-- a subtree ending in blank lines keeps them; then one more separates whatever follows
	local last_text = vim.api.nvim_buf_get_lines(buf, last - 1, last, false)[1]
	if last_text and last_text:match("^%s*$") and last < line_count then
		table.insert(new, "")
	end
	vim.api.nvim_buf_set_lines(buf, last, last, false, new)
	vim.api.nvim_win_set_cursor(0, { last + 1, #new[1] })
end

---Makes the setext heading starting at `lnum`, if any, ATX when it joined the paragraph above.
---@param buf integer
---@param lnum integer
---@return integer removed lines
local function detach_setext_at(buf, lnum)
	if lnum <= 1 or lnum > vim.api.nvim_buf_line_count(buf) then
		return 0
	end
	local above = vim.api.nvim_buf_get_lines(buf, lnum - 2, lnum - 1, false)[1]
	if above:match("^%s*$") then
		return 0
	end
	-- a heading, fence or thematic break above doesn't continue into it
	for _, heading in ipairs(Headings.from_buffer(buf) or {}) do
		if heading.first == lnum then
			return 0
		end
	end
	-- parsed on their own, the lines below don't join the line above
	local rest = vim.api.nvim_buf_get_lines(buf, lnum - 1, -1, false)
	local heading = (Headings.from_lines(rest) or {})[1]
	if not (heading and heading.first == 1 and heading.setext) then
		return 0
	end
	local atx = Model.rewrite(vim.list_slice(rest, 1, heading.last), heading, heading.level)
	vim.api.nvim_buf_set_lines(buf, lnum - 1, lnum - 1 + heading.last, false, atx)
	return heading.last - 1
end

---Detaches the setext headings at `lnums` (see detach_setext_at): the lines where an edit put
---a block next to other content.
---@param buf integer
---@param lnums integer[]
---@param row integer a line below them
---@return integer row moved up by the lines removed above it
function M.detach_setext(buf, lnums, row)
	-- bottom-up, so the lines still to go stay valid
	table.sort(lnums, function(a, b)
		return a > b
	end)
	for _, lnum in ipairs(lnums) do
		local removed = detach_setext_at(buf, lnum)
		if row > lnum then
			row = row - removed
		end
	end
	return row
end

---Puts the cursor on the heading `count` siblings away, or as far as the siblings go: at least
---on the heading owning the cursor line. Before the first heading "down" goes to it.
---@param direction "up"|"down"
---@param count integer
---@return string? err
function M.goto_sibling(direction, count)
	local headings, err = Headings.from_buffer(vim.api.nvim_get_current_buf())
	if not headings then
		return err
	end
	local row = vim.api.nvim_win_get_cursor(0)[1]
	local index = Model.at(headings, row)
	if not index then
		if direction == "up" or not headings[1] then
			return
		end
		index, count = 1, count - 1
	end
	local find_sibling = direction == "up" and Model.prev_sibling or Model.next_sibling
	for _ = 1, count do
		local sibling = find_sibling(headings, index)
		if not sibling then
			break
		end
		index = sibling
	end
	if headings[index].first ~= row then
		vim.cmd("normal! m'")
	end
	vim.api.nvim_win_set_cursor(0, { headings[index].first, 0 })
end

---Swaps the subtree with its previous or next sibling; the cursor goes to its heading.
---@param direction "up"|"down"
---@return string? err
function M.move(direction)
	local subtree, err = M.current()
	if not subtree then
		return err
	end
	local headings, buf = subtree.headings, subtree.buf
	local find_sibling = direction == "up" and Model.prev_sibling or Model.next_sibling
	local sibling = find_sibling(headings, subtree.index)
	if not sibling then
		return "Cannot move past superior level or buffer limit"
	end
	local other = subtree_at(buf, headings, sibling)
	local upper, lower = subtree, other
	if direction == "up" then
		upper, lower = other, subtree
	end
	local upper_lines = vim.api.nvim_buf_get_lines(buf, upper.first - 1, upper.last, false)
	local lower_lines = vim.api.nvim_buf_get_lines(buf, lower.first - 1, lower.last, false)
	local swapped = vim.list_extend(vim.list_slice(lower_lines), upper_lines)
	vim.api.nvim_buf_set_lines(buf, upper.first - 1, lower.last, false, swapped)
	local upper_now = upper.first + #lower_lines
	local row = direction == "up" and upper.first or upper_now
	row = M.detach_setext(buf, { upper.first, upper_now, lower.last + 1 }, row)
	vim.api.nvim_win_set_cursor(0, { row, 0 })
end

---Deletes the subtree linewise, like `:delete` (numbered registers shift as with `dd`).
---@param register string
---@return string? err
function M.delete(register)
	local subtree, err = M.current()
	if not subtree then
		return err
	end
	-- not `vim.cmd("delete 1")`: a digit there is a count, not a register
	vim.cmd.delete({
		range = { subtree.first, subtree.last },
		reg = register ~= "" and register or nil,
		mods = { silent = true, keepjumps = true },
	})
	M.detach_setext(subtree.buf, { subtree.first }, 0)
end

---Line ranges of the subtrees around the cursor, innermost first. "a" is the whole
---subtree, "i" its body without the heading and trailing blank lines (skipped if empty).
---@param ai_type "a"|"i"
---@return { first: integer, last: integer }[]
function M.ranges(ai_type)
	local subtree = M.current()
	if not subtree then
		return {}
	end
	local buf, headings = subtree.buf, subtree.headings
	local ranges = {}
	for _, index in ipairs(Model.ancestors(headings, subtree.index)) do
		local outer = subtree_at(buf, headings, index)
		local first, last = outer.first, outer.last
		if ai_type == "i" then
			first = headings[index].last + 1
			local lines = vim.api.nvim_buf_get_lines(buf, first - 1, last, false)
			while last >= first and lines[last - first + 1]:match("^%s*$") do
				last = last - 1
			end
		end
		if first <= last then
			table.insert(ranges, { first = first, last = last })
		end
	end
	return ranges
end

return M
