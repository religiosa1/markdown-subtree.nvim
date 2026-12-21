-- Subtree math over a flat, ordered heading list; no buffer access.
-- A subtree is org's: a heading and everything up to the next heading of the same or
-- higher level, trailing blank lines included.
local M = {}

---Index of the heading owning `lnum`: the last one starting on or before it.
---@param headings Heading[]
---@param lnum integer
---@return integer?
function M.at(headings, lnum)
	local found
	for i, heading in ipairs(headings) do
		if heading.first > lnum then
			break
		end
		found = i
	end
	return found
end

---Index of the first heading after subtree `i`, `#headings + 1` if it runs to the end.
---@param headings Heading[]
---@param i integer
---@return integer
function M.end_index(headings, i)
	local level = headings[i].level
	for j = i + 1, #headings do
		if headings[j].level <= level then
			return j
		end
	end
	return #headings + 1
end

---Last line of subtree `i`.
---@param headings Heading[]
---@param i integer
---@param line_count integer
---@return integer
function M.last_line(headings, i, line_count)
	local next_heading = headings[M.end_index(headings, i)]
	return next_heading and next_heading.first - 1 or line_count
end

---Previous heading of the same level under the same parent.
---@param headings Heading[]
---@param i integer
---@return integer?
function M.prev_sibling(headings, i)
	local level = headings[i].level
	for j = i - 1, 1, -1 do
		if headings[j].level <= level then
			return headings[j].level == level and j or nil
		end
	end
end

---Next heading of the same level under the same parent.
---@param headings Heading[]
---@param i integer
---@return integer?
function M.next_sibling(headings, i)
	local j = M.end_index(headings, i)
	local next_heading = headings[j]
	if next_heading and next_heading.level == headings[i].level then
		return j
	end
end

---Heading `i` and the headings it's nested in, innermost first.
---@param headings Heading[]
---@param i integer
---@return integer[]
function M.ancestors(headings, i)
	local chain = { i }
	local level = headings[i].level
	for j = i - 1, 1, -1 do
		if headings[j].level < level then
			table.insert(chain, j)
			level = headings[j].level
		end
	end
	return chain
end

---Heading lines at another level; setext headings turn into ATX.
---@param lines string[] the heading's own lines
---@param heading Heading
---@param level integer
---@return string[]
function M.rewrite(lines, heading, level)
	local marker = string.rep("#", level)
	if heading.setext then
		local text = {}
		for k = 1, #lines - 1 do
			table.insert(text, vim.trim(lines[k]))
		end
		-- escaped, as a trailing ` #` would be an ATX closing sequence
		local joined = table.concat(text, " "):gsub("(%s)(#+)$", "%1\\%2")
		return { joined == "" and marker or marker .. " " .. joined }
	end
	local indent, rest = lines[1]:match("^(%s*)#+(.*)$")
	return { indent .. marker .. rest }
end

---Error for a level shift taking any of the headings out of 1..6.
---@param headings Heading[]
---@param delta integer
---@return string?
function M.check_shift(headings, delta)
	for _, heading in ipairs(headings) do
		local level = heading.level + delta
		if level < 1 then
			return "Cannot promote to level 0"
		elseif level > 6 then
			return "Cannot demote past level 6"
		end
	end
end

---Lines of a block with every heading shifted by `delta` levels.
---@param lines string[]
---@param headings Heading[] headings of the block, lines relative to it
---@param delta integer
---@return string[]? lines
---@return string? err
function M.shift(lines, headings, delta)
	if delta == 0 then
		return vim.list_slice(lines)
	end
	local err = M.check_shift(headings, delta)
	if err then
		return nil, err
	end
	local out, pos = {}, 1
	for _, heading in ipairs(headings) do
		vim.list_extend(out, lines, pos, heading.first - 1)
		local own = vim.list_slice(lines, heading.first, heading.last)
		vim.list_extend(out, M.rewrite(own, heading, heading.level + delta))
		pos = heading.last + 1
	end
	return vim.list_extend(out, lines, pos, #lines)
end

---Headings `from`..`to` with line numbers made relative to `first_line`.
---@param headings Heading[]
---@param from integer
---@param to integer
---@param first_line integer
---@return Heading[]
function M.relative(headings, from, to, first_line)
	local out, offset = {}, first_line - 1
	for j = from, to do
		local heading = headings[j]
		local shifted = { first = heading.first - offset, last = heading.last - offset }
		table.insert(out, vim.tbl_extend("force", heading, shifted))
	end
	return out
end

return M
