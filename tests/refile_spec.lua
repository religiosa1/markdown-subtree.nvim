-- Expectations follow emacs -Q org-refile, with `*` headlines written as `#`.
local Config = require("markdown-subtree.config")
local Ops = require("markdown-subtree.ops")
local Refile = require("markdown-subtree.refile")

local function set_buf(lines, row)
	vim.api.nvim_buf_set_lines(0, 0, -1, false, lines)
	vim.api.nvim_win_set_cursor(0, { row, 0 })
end
local function get_buf(buf)
	return vim.api.nvim_buf_get_lines(buf or 0, 0, -1, false)
end
local function labels(targets)
	return vim.tbl_map(function(target)
		return target.label
	end, targets)
end
local function target(targets, label)
	for _, t in ipairs(targets) do
		if t.label == label then
			return t
		end
	end
	error("no target " .. label)
end
-- refiles the subtree under the cursor to the target labelled `label`
local function refile(label, scope)
	local src = assert(Ops.current())
	return Refile.apply(src, target(Refile.targets(src, scope or "buffer"), label), vim.api.nvim_get_current_win())
end

local doc = { "pre", "# A", "a", "## A1", "a1", "", "## A2", "a2", "# B", "b", "", "", "# C" }

describe("refile within the buffer", function()
	before_each(function()
		Config.setup()
		vim.cmd("enew!")
	end)

	it("lists outline paths, without the subtree itself", function()
		set_buf(doc, 2)
		assert.same(
			{ "[No Name] (top level)", "[No Name]/B", "[No Name]/C" },
			labels(Refile.targets(assert(Ops.current()), "buffer"))
		)
		set_buf(doc, 4)
		assert.same(
			{ "[No Name] (top level)", "[No Name]/A", "[No Name]/A/A2", "[No Name]/B", "[No Name]/C" },
			labels(Refile.targets(assert(Ops.current()), "buffer"))
		)
	end)

	it("appends as the last child, below", function()
		set_buf(doc, 4)
		assert.is_nil(refile("[No Name]/C"))
		assert.same({ "pre", "# A", "a", "## A2", "a2", "# B", "b", "", "", "# C", "## A1", "a1", "" }, get_buf())
		assert.equal(4, vim.api.nvim_win_get_cursor(0)[1])
	end)

	it("appends after the existing children, above", function()
		set_buf(doc, 9)
		assert.is_nil(refile("[No Name]/A"))
		assert.same({ "pre", "# A", "a", "## A1", "a1", "", "## A2", "a2", "## B", "b", "", "", "# C" }, get_buf())
	end)

	it("keeps blank lines the target ends with", function()
		set_buf({ "# A", "a", "", "", "# B", "# X", "x" }, 6)
		refile("[No Name]/A")
		assert.same({ "# A", "a", "", "", "## X", "x", "# B" }, get_buf())
	end)

	it("moves to the end of the file at level 1", function()
		set_buf({ "# A", "## X", "### c", "# B" }, 2)
		refile("[No Name] (top level)")
		assert.same({ "# A", "# B", "# X", "## c" }, get_buf())
	end)

	it("turns setext headings ATX rather than join them to the paragraph above", function()
		set_buf({ "# A", "a", "", "B", "===", "b", "# C", "c" }, 4)
		refile("[No Name] (top level)")
		assert.same({ "# A", "a", "", "# C", "c", "# B", "b" }, get_buf())
		set_buf({ "# A", "a", "# Y", "", "B", "===", "b" }, 3)
		refile("[No Name] (top level)")
		assert.same({ "# A", "a", "# B", "b", "# Y", "" }, get_buf())
		assert.equal(3, vim.api.nvim_win_get_cursor(0)[1])
	end)

	it("refuses levels past 6", function()
		set_buf({ "###### deep", "# X", "## c" }, 2)
		assert.equal("Cannot demote past level 6", refile("[No Name]/deep"))
	end)
end)

describe("refile across files", function()
	local dir
	before_each(function()
		Config.setup()
		dir = vim.fn.tempname()
		vim.fn.mkdir(dir .. "/.git", "p")
		vim.fn.mkdir(dir .. "/sub", "p")
		vim.fn.mkdir(dir .. "/.hidden", "p")
		vim.fn.writefile({ "# T", "t", "```", "# fake", "```" }, dir .. "/sub/target.md")
		vim.fn.writefile({ "# H" }, dir .. "/.hidden/no.md")
		vim.fn.writefile({ "# A", "a", "# B", "b" }, dir .. "/src.md")
		vim.cmd("silent! %bwipeout!")
		vim.cmd.edit(dir .. "/src.md")
	end)

	it("lists the project's files, the source first", function()
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		assert.same(
			{ "src.md (top level)", "src.md/B", "sub/target.md (top level)", "sub/target.md/T" },
			labels(Refile.targets(assert(Ops.current()), "dir"))
		)
	end)

	it("reads an unloaded file from disk, not a loaded buffer whose name extends its path", function()
		local mdx_buf = vim.fn.bufadd(dir .. "/sub/target.mdx")
		vim.fn.bufload(mdx_buf)
		vim.api.nvim_buf_set_lines(mdx_buf, 0, -1, false, { "# other" })
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		assert.same(
			{ "src.md (top level)", "src.md/B", "sub/target.md (top level)", "sub/target.md/T" },
			labels(Refile.targets(assert(Ops.current()), "dir"))
		)
	end)

	it("leaves both buffers modified by default, like org", function()
		vim.api.nvim_win_set_cursor(0, { 3, 0 })
		assert.is_nil(refile("sub/target.md/T", "dir"))
		assert.same({ "# A", "a" }, get_buf())
		local target_buf = vim.fn.bufnr(dir .. "/sub/target.md")
		assert.same({ "# T", "t", "```", "# fake", "```", "## B", "b" }, get_buf(target_buf))
		assert.is_true(vim.bo[target_buf].modified)
		assert.is_true(vim.bo[target_buf].buflisted)
		assert.same({ "# T", "t", "```", "# fake", "```" }, vim.fn.readfile(dir .. "/sub/target.md"))
	end)

	it("writes both files with refile.write", function()
		Config.setup({ refile = { write = true } })
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		refile("sub/target.md (top level)", "dir")
		assert.same({ "# B", "b" }, vim.fn.readfile(dir .. "/src.md"))
		assert.same({ "# T", "t", "```", "# fake", "```", "# A", "a" }, vim.fn.readfile(dir .. "/sub/target.md"))
	end)

	it("fills an empty file", function()
		vim.fn.writefile({}, dir .. "/empty.md")
		vim.api.nvim_win_set_cursor(0, { 1, 0 })
		refile("empty.md (top level)", "dir")
		assert.same({ "# A", "a" }, get_buf(vim.fn.bufnr(dir .. "/empty.md")))
	end)
end)
