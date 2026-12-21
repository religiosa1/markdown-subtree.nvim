-- Buffer-level specs; expectations are emacs -Q org-mode results on the same documents,
-- with `*` headlines written as `#`.
local MS = require("markdown-subtree")

local function set_buf(lines, row, col)
	vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
	vim.api.nvim_win_set_cursor(0, { row, col or 0 })
end
local function get_buf()
	return vim.api.nvim_buf_get_lines(0, 0, -1, false)
end
local function row()
	return vim.api.nvim_win_get_cursor(0)[1]
end

local doc = { "pre", "# A", "a", "## A1", "a1", "", "## A2", "a2", "# B", "b", "", "", "# C" }

local messages
before_each(function()
	messages = {}
	vim.notify = function(msg)
		table.insert(messages, msg)
	end
end)

describe("promote/demote", function()
	it("promotes the subtree from its body", function()
		set_buf(doc, 5)
		assert.is_true(MS.promote())
		assert.same({ "pre", "# A", "a", "# A1", "a1", "", "## A2", "a2", "# B", "b", "", "", "# C" }, get_buf())
		assert.equal(5, row())
	end)

	it("demotes every heading of the subtree", function()
		set_buf(doc, 2)
		assert.is_true(MS.demote())
		assert.same({ "pre", "## A", "a", "### A1", "a1", "", "### A2", "a2", "# B", "b", "", "", "# C" }, get_buf())
	end)

	it("keeps skipped levels", function()
		set_buf({ "# A", "### deep", "# B" }, 1)
		MS.demote()
		assert.same({ "## A", "#### deep", "# B" }, get_buf())
		set_buf({ "# A", "### deep", "# B" }, 2)
		MS.promote()
		assert.same({ "# A", "## deep", "# B" }, get_buf())
	end)

	it("refuses level 0 and past 6", function()
		set_buf(doc, 2)
		assert.is_false(MS.promote())
		assert.same(doc, get_buf())
		assert.same({ "Cannot promote to level 0" }, messages)
		set_buf({ "##### A", "###### B" }, 1)
		assert.is_false(MS.demote())
		assert.same("Cannot demote past level 6", messages[2])
	end)

	it("fails before the first heading", function()
		set_buf(doc, 1)
		assert.is_false(MS.promote())
		assert.same({ "Before first heading" }, messages)
	end)

	it("converts setext headings and keeps the cursor on its line", function()
		local setext = { "Title", "=====", "x", "", "Sub", "---", "y" }
		set_buf(setext, 7)
		MS.demote()
		assert.same({ "Title", "=====", "x", "", "### Sub", "y" }, get_buf())
		assert.equal(6, row())
		set_buf(setext, 2)
		MS.demote()
		assert.same({ "## Title", "x", "", "### Sub", "y" }, get_buf())
		assert.equal(1, row())
	end)

	it("keeps the cursor column on the heading text", function()
		set_buf({ "## Heading" }, 1, 5)
		MS.promote()
		assert.same({ 1, 4 }, vim.api.nvim_win_get_cursor(0))
	end)
end)

it("tells heading lines apart", function()
	set_buf({ "pre", "", "Title", "=====", "x", "# B" }, 1)
	assert.is_false(MS.is_heading())
	for lnum, expected in ipairs({ false, false, true, true, false, true }) do
		vim.api.nvim_win_set_cursor(0, { lnum, 0 })
		assert.equal(expected, MS.is_heading(), "line " .. lnum)
	end
end)

describe("promote/demote heading", function()
	-- emacs -Q org-do-promote / org-do-demote
	it("demotes the heading only, keeping the cursor on its text", function()
		set_buf(doc, 2, 2)
		assert.is_true(MS.demote_heading())
		assert.same({ "pre", "## A", "a", "## A1", "a1", "", "## A2", "a2", "# B", "b", "", "", "# C" }, get_buf())
		assert.same({ 2, 3 }, vim.api.nvim_win_get_cursor(0))
	end)

	it("promotes a child heading only", function()
		set_buf({ "# A", "## A1", "### A11", "x" }, 2, 3)
		assert.is_true(MS.promote_heading())
		assert.same({ "# A", "# A1", "### A11", "x" }, get_buf())
		assert.same({ 2, 2 }, vim.api.nvim_win_get_cursor(0))
	end)

	it("refuses level 0 and past level 6", function()
		set_buf(doc, 2)
		assert.is_false(MS.promote_heading())
		set_buf({ "###### A" }, 1)
		assert.is_false(MS.demote_heading())
		assert.same({ "Cannot promote to level 0", "Cannot demote past level 6" }, messages)
	end)

	it("refuses body lines", function()
		set_buf(doc, 3)
		assert.is_false(MS.demote_heading())
		assert.same(doc, get_buf())
		assert.same({ "Not on a heading" }, messages)
	end)

	it("converts a setext heading to ATX", function()
		set_buf({ "A", "===", "a" }, 2)
		MS.demote_heading()
		assert.same({ "## A", "a" }, get_buf())
		assert.equal(1, row())
	end)
end)

describe("move", function()
	it("swaps with the previous sibling, trailing blanks travel along", function()
		set_buf(doc, 9)
		assert.is_true(MS.move_up())
		assert.same({ "pre", "# B", "b", "", "", "# A", "a", "## A1", "a1", "", "## A2", "a2", "# C" }, get_buf())
		assert.equal(2, row())
	end)

	it("swaps with the next sibling", function()
		set_buf(doc, 3)
		assert.is_true(MS.move_down())
		assert.same({ "pre", "# B", "b", "", "", "# A", "a", "## A1", "a1", "", "## A2", "a2", "# C" }, get_buf())
		assert.equal(6, row())
	end)

	it("goes to the heading when moved from its body", function()
		set_buf(doc, 8)
		assert.is_true(MS.move_up())
		assert.same({ "pre", "# A", "a", "## A2", "a2", "## A1", "a1", "", "# B", "b", "", "", "# C" }, get_buf())
		assert.equal(4, row())
	end)

	it("turns a setext heading ATX rather than join it to the paragraph above", function()
		local setext = { "A", "---", "a", "", "B", "---", "b" }
		set_buf(setext, 5)
		assert.is_true(MS.move_up())
		assert.same({ "B", "---", "b", "## A", "a", "" }, get_buf())
		assert.equal(1, row())
		set_buf(setext, 1)
		assert.is_true(MS.move_down())
		assert.same({ "B", "---", "b", "## A", "a", "" }, get_buf())
		assert.equal(4, row())
	end)

	it("keeps a setext heading below a line that ends a paragraph", function()
		set_buf({ "Title", "=====", "x", "# B" }, 4)
		assert.is_true(MS.move_up())
		assert.same({ "# B", "Title", "=====", "x" }, get_buf())
		set_buf({ "# A", "a", "```", "```", "Title", "=====", "x" }, 5)
		assert.is_true(MS.move_up())
		assert.same({ "Title", "=====", "x", "# A", "a", "```", "```" }, get_buf())
	end)

	it("doesn't leave the parent", function()
		set_buf(doc, 2)
		assert.is_false(MS.move_up())
		set_buf(doc, 7)
		assert.is_false(MS.move_down())
		set_buf({ "# A", "### x", "## y" }, 3)
		assert.is_false(MS.move_up())
		assert.same({ "# A", "### x", "## y" }, get_buf())
		assert.same("Cannot move past superior level or buffer limit", messages[1])
	end)
end)

describe("sibling navigation", function()
	-- emacs -Q org-forward/backward-heading-same-level, from heading and body lines
	local nav = { "pre", "# A", "a", "## A1", "a1", "## A2", "a2", "# B", "b", "# C", "c" }
	local cases = {
		{ "next", 2, 1, 8 },
		{ "next", 3, 1, 8 },
		{ "next", 5, 1, 6 },
		{ "next", 6, 1, 6 },
		{ "next", 9, 1, 10 },
		{ "next", 11, 1, 10 },
		{ "next", 2, 2, 10 },
		{ "next", 1, 1, 2 },
		{ "prev", 8, 1, 2 },
		{ "prev", 9, 1, 2 },
		{ "prev", 7, 1, 4 },
		{ "prev", 4, 1, 4 },
		{ "prev", 10, 2, 2 },
		{ "prev", 1, 1, 1 },
	}
	for _, case in ipairs(cases) do
		local direction, from, count, to = unpack(case)
		it(("%s x%d from line %d goes to line %d"):format(direction, count, from, to), function()
			set_buf(nav, from, 0)
			assert.is_true(MS[direction .. "_sibling"](count))
			assert.same({ to, 0 }, vim.api.nvim_win_get_cursor(0))
		end)
	end

	it("stays across a skipped level", function()
		set_buf({ "# A", "### x", "## y" }, 2)
		MS.next_sibling(1)
		assert.equal(2, row())
		set_buf({ "# A", "### x", "## y" }, 3)
		MS.prev_sibling(1)
		assert.equal(3, row())
	end)

	it("leaves a jumplist entry", function()
		set_buf(nav, 2)
		MS.next_sibling(1)
		vim.cmd("normal! \15")
		assert.equal(2, row())
	end)
end)

describe("insert heading", function()
	-- emacs -Q org-insert-heading with doom's org-insert-heading-respect-content t
	it("adds a sibling after the subtree, from its heading", function()
		set_buf({ "# A", "a", "## A1", "a1", "# B" }, 1, 2)
		assert.is_true(MS.insert_heading())
		assert.same({ "# A", "a", "## A1", "a1", "# ", "# B" }, get_buf())
		assert.same({ 5, 2 }, vim.api.nvim_win_get_cursor(0))
	end)

	it("uses the level of the heading owning a body line", function()
		set_buf({ "# A", "## A1", "a1", "### A11", "x", "## A2" }, 3)
		MS.insert_heading()
		assert.same({ "# A", "## A1", "a1", "### A11", "x", "## ", "## A2" }, get_buf())
		assert.equal(6, row())
	end)

	it("keeps the subtree's trailing blank lines and separates the next heading", function()
		set_buf({ "# A", "a", "", "", "# B" }, 2)
		MS.insert_heading()
		assert.same({ "# A", "a", "", "", "# ", "", "# B" }, get_buf())
		assert.equal(5, row())
	end)

	it("appends at the end of the buffer", function()
		set_buf({ "# A", "## A1", "x", "" }, 3)
		MS.insert_heading()
		assert.same({ "# A", "## A1", "x", "", "## " }, get_buf())
	end)

	it("adds a level 1 heading above the first one from the preamble", function()
		set_buf({ "pre", "## A" }, 1)
		MS.insert_heading()
		assert.same({ "pre", "# ", "## A" }, get_buf())
	end)

	it("adds a level 1 heading below the cursor line without headings", function()
		set_buf({ "x", "y" }, 1)
		MS.insert_heading()
		assert.same({ "x", "# ", "y" }, get_buf())
	end)

	it("keeps a setext sibling a heading", function()
		set_buf({ "A", "===", "a", "", "B", "===" }, 3)
		MS.insert_heading()
		assert.same({ "A", "===", "a", "", "# ", "", "B", "===" }, get_buf())
	end)
end)

describe("delete", function()
	it("cuts the subtree linewise into the register", function()
		set_buf(doc, 5)
		assert.is_true(MS.delete({ register = "a" }))
		assert.same({ "pre", "# A", "a", "## A2", "a2", "# B", "b", "", "", "# C" }, get_buf())
		assert.same({ "## A1", "a1", "" }, vim.fn.getreg("a", 1, true))
		assert.equal("V", vim.fn.getregtype("a"))
	end)

	it("goes to the unnamed register and shifts the numbered ones", function()
		set_buf(doc, 13)
		vim.fn.setreg("1", "old")
		MS.delete()
		assert.same({ "# C" }, vim.fn.getreg('"', 1, true))
		assert.same({ "# C" }, vim.fn.getreg("1", 1, true))
		assert.same({ "old" }, vim.fn.getreg("2", 1, true))
	end)

	it("takes a numbered register as a register, not a count", function()
		set_buf(doc, 5)
		MS.delete({ register = "1" })
		assert.same({ "pre", "# A", "a", "## A2", "a2", "# B", "b", "", "", "# C" }, get_buf())
		assert.same({ "## A1", "a1", "" }, vim.fn.getreg("1", 1, true))
	end)

	it("turns the next setext heading ATX rather than join it to the paragraph above", function()
		set_buf({ "# A", "a", "# X", "", "B", "===", "b" }, 3)
		MS.delete({ register = "_" })
		assert.same({ "# A", "a", "# B", "b" }, get_buf())
	end)

	it("discards into the black hole", function()
		set_buf(doc, 13)
		vim.fn.setreg('"', "kept")
		MS.delete({ register = "_" })
		assert.equal("kept", vim.fn.getreg('"'))
	end)
end)

describe("textobject", function()
	local function selected(keys)
		vim.api.nvim_feedkeys(keys, "x", false)
		local first, last = vim.fn.line("v"), vim.fn.line(".")
		vim.api.nvim_feedkeys("\27", "x", false)
		return { first, last }
	end

	before_each(function()
		vim.keymap.set({ "x", "o" }, "ah", function()
			MS.select_textobject("a")
		end)
		vim.keymap.set({ "x", "o" }, "ih", function()
			MS.select_textobject("i")
		end)
	end)

	it("selects the subtree with trailing blanks, or its body without them", function()
		set_buf(doc, 5)
		assert.same({ 4, 6 }, selected("vah"))
		assert.same({ 5, 5 }, selected("vih"))
	end)

	it("grows to the parent on repeat or with a count", function()
		set_buf(doc, 5)
		assert.same({ 2, 8 }, selected("vahah"))
		assert.same({ 2, 8 }, selected("v2ah"))
		assert.same({ 3, 8 }, selected("vihih"))
	end)

	it("selects a one-line subtree or body from a fresh selection, as vim's `vap`", function()
		local lines = { "# A", "a", "## E", "## F", "f", "# B" }
		set_buf(lines, 3)
		assert.same({ 3, 3 }, selected("vah"))
		assert.same({ 1, 5 }, selected("vahah"))
		set_buf(lines, 5)
		assert.same({ 5, 5 }, selected("vih"))
	end)

	it("works with operators", function()
		set_buf(doc, 10)
		vim.api.nvim_feedkeys("dah", "x", false)
		assert.same({ "pre", "# A", "a", "## A1", "a1", "", "## A2", "a2", "# C" }, get_buf())
	end)

	it("gives mini.ai regions", function()
		set_buf(doc, 5)
		assert.same({
			{ from = { line = 4, col = 1 }, to = { line = 6, col = 1 }, vis_mode = "V" },
			{ from = { line = 2, col = 1 }, to = { line = 8, col = 2 }, vis_mode = "V" },
		}, MS.mini_ai_regions("a"))
	end)
end)
