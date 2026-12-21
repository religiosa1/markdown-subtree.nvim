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
function M.subtree(buf, headings, index)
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
	return M.subtree(buf, headings, index)
end

---Changes every heading level of the subtree by `delta`, keeping the cursor on its text.
---@param delta integer
---@return string? err
function M.shift(delta)
	local subtree, err = M.current()
	if not subtree then
		return err
	end
	local headings = vim.list_slice(subtree.headings, subtree.index, subtree.stop - 1)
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

---Swaps the subtree with its previous or next sibling; the cursor goes to its heading.
---@param direction "up"|"down"
---@return string? err
function M.move(direction)
	local subtree, err = M.current()
	if not subtree then
		return err
	end
	local headings, buf = subtree.headings, subtree.buf
	local sibling
	if direction == "up" then
		sibling = Model.prev_sibling(headings, subtree.index)
	else
		sibling = Model.next_sibling(headings, subtree.index)
	end
	if not sibling then
		return "Cannot move past superior level or buffer limit"
	end
	local other = M.subtree(buf, headings, sibling)
	local upper, lower = subtree, other
	if direction == "up" then
		upper, lower = other, subtree
	end
	local upper_lines = vim.api.nvim_buf_get_lines(buf, upper.first - 1, upper.last, false)
	local lower_lines = vim.api.nvim_buf_get_lines(buf, lower.first - 1, lower.last, false)
	local swapped = vim.list_extend(vim.list_slice(lower_lines), upper_lines)
	vim.api.nvim_buf_set_lines(buf, upper.first - 1, lower.last, false, swapped)
	local row = direction == "up" and upper.first or upper.first + #lower_lines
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
	-- `"` starts a comment on the Ex command line; the unnamed register is the default anyway
	local reg = register == '"' and "" or register
	vim.cmd(("silent keepjumps %d,%ddelete %s"):format(subtree.first, subtree.last, reg))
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
		local outer = M.subtree(buf, headings, index)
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
