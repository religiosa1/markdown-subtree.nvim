local Model = require("markdown-subtree.model")

local function h(first, level, opts)
	opts = opts or {}
	return { first = first, last = opts.last or first, level = level, setext = opts.setext or false, text = "" }
end

-- # A / ## A1 / ## A2 / # B, on lines 1, 3, 5, 7 of 8
local doc = { h(1, 1), h(3, 2), h(5, 2), h(7, 1) }

describe("subtree ranges", function()
	it("finds the heading owning a line", function()
		assert.is_nil(Model.at({ h(2, 1) }, 1))
		assert.equal(1, Model.at(doc, 2))
		assert.equal(3, Model.at(doc, 6))
		assert.equal(4, Model.at(doc, 8))
	end)

	it("runs up to the next heading of the same or a higher level", function()
		assert.equal(6, Model.last_line(doc, 1, 8))
		assert.equal(4, Model.last_line(doc, 2, 8))
		assert.equal(6, Model.last_line(doc, 3, 8))
		assert.equal(8, Model.last_line(doc, 4, 8))
	end)

	it("nests skipped levels", function()
		local skipped = { h(1, 1), h(2, 3), h(3, 2), h(4, 1) }
		assert.equal(4, Model.end_index(skipped, 1))
		assert.equal(3, Model.end_index(skipped, 2))
	end)
end)

describe("siblings", function()
	it("only within the parent", function()
		assert.is_nil(Model.prev_sibling(doc, 1))
		assert.equal(1, Model.prev_sibling(doc, 4))
		assert.equal(4, Model.next_sibling(doc, 1))
		assert.equal(2, Model.prev_sibling(doc, 3))
		assert.is_nil(Model.next_sibling(doc, 3))
		assert.is_nil(Model.prev_sibling(doc, 2))
	end)

	it("aren't found across a skipped level, as in org", function()
		local skipped = { h(1, 1), h(2, 3), h(3, 2) }
		assert.is_nil(Model.prev_sibling(skipped, 3))
		assert.is_nil(Model.next_sibling(skipped, 2))
	end)
end)

it("lists ancestors innermost first", function()
	local nested = { h(1, 1), h(2, 2), h(3, 3), h(4, 2), h(5, 4) }
	assert.same({ 5, 4, 1 }, Model.ancestors(nested, 5))
	assert.same({ 1 }, Model.ancestors(nested, 1))
end)

describe("rewrite", function()
	it("changes the marker of an ATX heading, keeping indent and closing hashes", function()
		assert.same({ "### A #" }, Model.rewrite({ "## A #" }, h(1, 2), 3))
		assert.same({ "  # A" }, Model.rewrite({ "  ## A" }, h(1, 2), 1))
		assert.same({ "##" }, Model.rewrite({ "#" }, h(1, 1), 2))
	end)

	it("turns setext headings into ATX", function()
		local setext = h(1, 1, { last = 3, setext = true })
		assert.same({ "## Line one line two" }, Model.rewrite({ "Line one", "  line two", "====" }, setext, 2))
	end)

	it("escapes the trailing hashes of setext text, which ATX would drop", function()
		local setext = h(1, 1, { last = 2, setext = true })
		assert.same({ "## Learn C \\##" }, Model.rewrite({ "Learn C ##", "====" }, setext, 2))
		assert.same({ "## C#" }, Model.rewrite({ "C#", "====" }, setext, 2))
	end)
end)

describe("shift", function()
	local lines = { "# A", "text", "Sub", "---", "### deep" }
	local heads = { h(1, 1), h(3, 2, { last = 4, setext = true }), h(5, 3) }

	it("moves every heading, converting setext", function()
		assert.same({ "## A", "text", "### Sub", "#### deep" }, Model.shift(lines, heads, 1))
	end)

	it("leaves the block untouched with no shift", function()
		assert.same(lines, Model.shift(lines, heads, 0))
	end)

	it("refuses levels outside 1..6", function()
		assert.same({ nil, "Cannot promote to level 0" }, { Model.shift(lines, heads, -1) })
		assert.same({ nil, "Cannot demote past level 6" }, { Model.shift(lines, heads, 4) })
	end)
end)
