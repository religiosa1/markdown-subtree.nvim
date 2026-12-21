#!/usr/bin/env -S nvim -l
vim.env.LAZY_STDPATH = ".tests"
load(vim.fn.system("curl -s https://raw.githubusercontent.com/folke/lazy.nvim/main/bootstrap.lua"))()

-- lazy.minit adds the cwd as a plugin, so `require("markdown-subtree.*")` resolves.
-- The markdown parser ships with Neovim, no nvim-treesitter needed.
require("lazy.minit").busted({
	-- In CI the async hererocks build gets killed when `nvim -l` exits mid-compile;
	-- the workflow installs the system luarocks instead.
	rocks = { hererocks = vim.env.CI == nil },
})
