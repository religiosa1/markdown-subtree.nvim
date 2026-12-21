local Headings = require("markdown-subtree.headings")

local function summary(headings)
	return vim.tbl_map(function(heading)
		return { heading.first, heading.last, heading.level, heading.setext, heading.text }
	end, headings)
end

describe("headings", function()
	local lines = {
		"---",
		"title: x",
		"---",
		"# A #",
		"```",
		"# not a heading",
		"```",
		"<!--",
		"# hidden",
		"-->",
		"Setext",
		"two lines",
		"======",
		"- list",
		"  # in a list",
		"> # quoted",
		"  ### indented",
		"##",
		"# #",
	}

	it("lists structural headings only", function()
		local expected = {
			{ 4, 4, 1, false, "A" },
			{ 11, 13, 1, true, "Setext two lines" },
			{ 17, 17, 3, false, "indented" },
			{ 18, 18, 2, false, "" },
			{ 19, 19, 1, false, "" },
		}
		assert.same(expected, summary(Headings.from_lines(lines)))

		vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
		assert.same(expected, summary(Headings.from_buffer(0)))
	end)
end)
