local M = {}

function M.check()
	vim.health.start("markdown-subtree")

	if vim.fn.has("nvim-0.11.0") == 1 then
		vim.health.ok("Neovim version is compatible")
	else
		vim.health.error("Neovim 0.11.0+ is required", { "Upgrade Neovim" })
	end

	local ok, res = pcall(vim.treesitter.language.add, "markdown")
	if ok and res then
		vim.health.ok("markdown treesitter parser installed")
	else
		vim.health.error("markdown treesitter parser missing", { "It ships with Neovim; check your runtimepath" })
	end
end

return M
