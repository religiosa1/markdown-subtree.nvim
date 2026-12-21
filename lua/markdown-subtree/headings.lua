-- Document headings out of the markdown treesitter tree. Only the heading list comes from
-- treesitter (it knows about code fences, front matter, html blocks); the subtree ranges are
-- computed from levels in model.lua, as treesitter's `section` nodes don't account for setext
-- headings.
local M = {}

---@class Heading
---@field first integer 1-based first line
---@field last integer 1-based last line: the underline of a setext heading
---@field level integer 1..6
---@field setext boolean
---@field text string heading text, without markers

local LEVELS = {
	atx_h1_marker = 1,
	atx_h2_marker = 2,
	atx_h3_marker = 3,
	atx_h4_marker = 4,
	atx_h5_marker = 5,
	atx_h6_marker = 6,
	setext_h1_underline = 1,
	setext_h2_underline = 2,
}

local query

-- headings inside list items or block quotes don't structure the document
local function is_structural(node)
	local parent = node:parent()
	while parent do
		local parent_type = parent:type()
		if parent_type ~= "section" and parent_type ~= "document" then
			return false
		end
		parent = parent:parent()
	end
	return true
end

---@param node TSNode
---@param source integer|string
---@return Heading
local function to_heading(node, source)
	local start_row, _, end_row, end_col = node:range()
	local heading = {
		first = start_row + 1,
		-- the node usually ends at column 0 of the following line
		last = (end_col == 0 and end_row > start_row) and end_row or end_row + 1,
		setext = node:type() == "setext_heading",
		text = "",
	}
	for child in node:iter_children() do
		heading.level = heading.level or LEVELS[child:type()]
	end
	local content = node:field("heading_content")[1]
	if content then
		local text = vim.treesitter.get_node_text(content, source):gsub("%s+", " ")
		-- the leading space lets a bare closing sequence (`# #`) go too
		heading.text = vim.trim(heading.setext and text or (" " .. text):gsub("%s#+%s*$", ""))
	end
	return heading
end

---@param tree TSTree
---@param source integer|string
---@return Heading[]
local function collect(tree, source)
	query = query or vim.treesitter.query.parse("markdown", "[(atx_heading) (setext_heading)] @heading")
	local headings = {}
	for _, node in query:iter_captures(tree:root(), source, 0, -1) do
		if is_structural(node) then
			table.insert(headings, to_heading(node, source))
		end
	end
	return headings
end

---@param source integer|string buffer or text
---@param get_parser fun(source: integer|string, lang: string): vim.treesitter.LanguageTree?
---@return Heading[]? headings
---@return string? err
local function parse(source, get_parser)
	local ok, parser = pcall(get_parser, source, "markdown")
	if not ok or not parser then
		return nil, "markdown treesitter parser missing"
	end
	return collect(parser:parse()[1], source)
end

---@param buf integer
---@return Heading[]? headings
---@return string? err
function M.from_buffer(buf)
	return parse(buf, vim.treesitter.get_parser)
end

---@param lines string[]
---@return Heading[]? headings
---@return string? err
function M.from_lines(lines)
	return parse(table.concat(lines, "\n") .. "\n", vim.treesitter.get_string_parser)
end

return M
