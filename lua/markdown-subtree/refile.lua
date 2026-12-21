-- org-refile: move the subtree under another heading, or to the top level of a file.
local Config = require("markdown-subtree.config")
local Headings = require("markdown-subtree.headings")
local Model = require("markdown-subtree.model")
local Ops = require("markdown-subtree.ops")

local M = {}

---@class RefileTarget
---@field buf? integer target buffer, if it's the source one
---@field path? string target file, for any other
---@field heading? Heading nil: the file's top level
---@field label string

local function is_markdown(name)
	return name:match("%.md$") or name:match("%.markdown$")
end

-- markdown files under root, hidden directories and node_modules skipped
local function markdown_files(root)
	local files = {}
	local skip = function(dir)
		local base = vim.fs.basename(dir)
		return not base:match("^%.") and base ~= "node_modules"
	end
	for name, entry_type in vim.fs.dir(root, { depth = math.huge, skip = skip }) do
		if entry_type == "file" and is_markdown(name) then
			table.insert(files, vim.fs.joinpath(root, name))
		end
	end
	table.sort(files)
	return files
end

local function buf_path(buf)
	local name = vim.api.nvim_buf_get_name(buf)
	return name ~= "" and vim.fs.normalize(vim.fn.fnamemodify(name, ":p")) or nil
end

-- bufnr() would take the path as a pattern and accept partial matches (`a.md` in `a.mdx`)
local function loaded_buf(path)
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.api.nvim_buf_is_loaded(buf) and buf_path(buf) == path then
			return buf
		end
	end
end

-- headings of a file, from its buffer if loaded, as that may hold unsaved changes
local function file_headings(path)
	local buf = loaded_buf(path)
	if buf then
		return Headings.from_buffer(buf)
	end
	local ok, lines = pcall(vim.fn.readfile, path)
	return ok and Headings.from_lines(lines) or nil
end

---@param subtree Subtree
---@param index integer
local function contains(subtree, index)
	return index >= subtree.index and index < subtree.stop
end

---@param targets RefileTarget[]
---@param base RefileTarget fields shared by the file's targets
---@param headings Heading[]
---@param exclude? Subtree source subtree: can't refile into itself
local function add_file_targets(targets, base, headings, exclude)
	local file_label = base.label
	table.insert(targets, vim.tbl_extend("force", base, { label = file_label .. " (top level)" }))
	local outline = {}
	for i, heading in ipairs(headings) do
		while #outline > 0 and outline[#outline].level >= heading.level do
			table.remove(outline)
		end
		table.insert(outline, heading)
		if not (exclude and contains(exclude, i)) then
			local titles = vim.tbl_map(function(h)
				return h.text
			end, outline)
			table.insert(
				targets,
				vim.tbl_extend("force", base, {
					heading = heading,
					label = file_label .. "/" .. table.concat(titles, "/"),
				})
			)
		end
	end
end

---Refile targets: the source buffer first, then (scope "dir") the other markdown files
---of its project.
---@param src Subtree
---@param scope "buffer"|"dir"
---@return RefileTarget[]
function M.targets(src, scope)
	local src_path = buf_path(src.buf)
	local root = src_path and (vim.fs.root(src_path, Config.options.refile.root_markers) or vim.fs.dirname(src_path))
		or vim.fs.normalize(vim.fn.getcwd())
	local function label(path)
		return path and (vim.fs.relpath(root, path) or vim.fn.fnamemodify(path, ":~")) or "[No Name]"
	end

	local targets = {}
	add_file_targets(targets, { buf = src.buf, label = label(src_path) }, src.headings, src)
	if scope == "dir" then
		for _, path in ipairs(markdown_files(root)) do
			local headings = path ~= src_path and file_headings(path)
			if headings then
				add_file_targets(targets, { path = path, label = label(path) }, headings)
			end
		end
	end
	return targets
end

local function find_heading(headings, wanted)
	for i, heading in ipairs(headings) do
		if heading.first == wanted.first and heading.level == wanted.level and heading.text == wanted.text then
			return i
		end
	end
end

local function write(buf)
	if vim.api.nvim_buf_get_name(buf) ~= "" then
		vim.api.nvim_buf_call(buf, function()
			vim.cmd("silent update")
		end)
	end
end

---Moves subtree `src` to `target`: as its last child, or to the end of the file.
---@param src Subtree
---@param target RefileTarget
---@param win? integer window whose cursor stays where the subtree was
---@return string? err
function M.apply(src, target, win)
	local buf = target.buf
	if not buf then
		buf = vim.fn.bufadd(target.path)
		vim.fn.bufload(buf)
		vim.bo[buf].buflisted = true
	end
	local same = buf == src.buf
	local line_count = vim.api.nvim_buf_line_count(buf)

	local level, insert_at = 0, line_count + 1
	if target.heading then
		local headings, err = Headings.from_buffer(buf)
		if not headings then
			return err
		end
		local index = find_heading(headings, target.heading)
		if not index then
			return "Refile target not found"
		end
		if same and contains(src, index) then
			return "Cannot refile to position inside the tree or region"
		end
		level = headings[index].level
		insert_at = Model.last_line(headings, index, line_count) + 1
	end

	local lines = vim.api.nvim_buf_get_lines(src.buf, src.first - 1, src.last, false)
	local relative = Model.relative(src.headings, src.index, src.stop - 1, src.first)
	local moved, err = Model.shift(lines, relative, level + 1 - src.headings[src.index].level)
	if not moved then
		return err
	end

	local empty = line_count == 1 and vim.api.nvim_buf_get_lines(buf, 0, 1, false)[1] == ""
	if empty then
		insert_at = 1
		vim.api.nvim_buf_set_lines(buf, 0, 1, false, moved)
	else
		vim.api.nvim_buf_set_lines(buf, insert_at - 1, insert_at - 1, false, moved)
	end
	-- inserting above the subtree shifts it down
	local offset = (same and insert_at <= src.first) and #moved or 0
	vim.api.nvim_buf_set_lines(src.buf, src.first - 1 + offset, src.last + offset, false, {})

	local moved_first = insert_at
	if same and insert_at > src.last then
		-- removing the subtree above shifted the inserted lines up
		moved_first = insert_at - (src.last - src.first + 1)
	end
	local target_junctions = { moved_first, moved_first + #moved }
	local gap = src.first + offset
	if same then
		gap = Ops.detach_setext(buf, vim.list_extend(target_junctions, { gap }), gap)
	else
		Ops.detach_setext(buf, target_junctions, 0)
		gap = Ops.detach_setext(src.buf, { gap }, gap)
	end

	if win and vim.api.nvim_win_is_valid(win) and vim.api.nvim_win_get_buf(win) == src.buf then
		vim.api.nvim_win_set_cursor(win, { math.min(gap, vim.api.nvim_buf_line_count(src.buf)), 0 })
	end
	if not same and Config.options.refile.write then
		write(buf)
		write(src.buf)
	end
end

---Picks a target and refiles the subtree under the cursor there.
---@param scope "buffer"|"dir"
---@param notify fun(msg: string, level?: integer)
---@return string? err
function M.refile(scope, notify)
	local src, err = Ops.current()
	if not src then
		return err
	end
	local win = vim.api.nvim_get_current_win()
	local tick = vim.b[src.buf].changedtick
	vim.ui.select(M.targets(src, scope), {
		prompt = "Refile to",
		kind = "markdown-subtree.refile",
		format_item = function(target)
			return target.label
		end,
	}, function(target)
		if not target then
			return
		end
		if vim.b[src.buf].changedtick ~= tick then
			return notify("Buffer changed while picking the target, refile again")
		end
		local apply_err = M.apply(src, target, win)
		if apply_err then
			return notify(apply_err)
		end
		notify("Refiled to " .. target.label, vim.log.levels.INFO)
	end)
end

return M
