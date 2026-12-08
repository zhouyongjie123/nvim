vim.g.maplocalleader = " "
vim.g.mapleader = " "
vim.opt.termguicolors = true
local lazypath = vim.fn.stdpath("data") .. "/lazy/lazy.nvim"
if not (vim.uv or vim.loop).fs_stat(lazypath) then
	local lazyrepo = "https://github.com/folke/lazy.nvim.git"
	local out = vim.fn.system({ "git", "clone", "--filter=blob:none", "--branch=stable", lazyrepo, lazypath })
	if vim.v.shell_error ~= 0 then
		vim.api.nvim_echo({
			{ "Failed to clone lazy.nvim:\n", "ErrorMsg" },
			{ out, "WarningMsg" },
			{ "\nPress any key to exit..." },
		}, true, {})
		vim.fn.getchar()
		os.exit(1)
	end
end

vim.opt.rtp:prepend(lazypath)

-- 必须在 lazy.setup 之前，把 Neovim 的完整 LSP 能力表种到 '*' 上。
--
-- 为什么需要这一步：
-- blink.cmp 的 plugin/blink-cmp.lua 会执行
--   local user_caps = vim.lsp.config['*'].capabilities
--   vim.lsp.config('*', { capabilities = require('blink.cmp').get_lsp_capabilities(user_caps) })
-- 当 user_caps 为 nil 时，get_lsp_capabilities 只返回 blink 自己补的那几项
-- （实测只剩 textDocument.completion）。而这个残缺表又会在下一次重复执行时被当成
-- user_caps 再传进去，结果 '*' 上最终只剩 completion 一项。
--
-- 后果很隐蔽：LSP 协议规定 client 不声明支持的能力，server 就不会注册。
-- 于是 jdtls 看起来「能用补全」，但格式化、代码操作（整理 import）、hover、
-- 重命名、跳转定义全部缺失 —— 且 nvim 不报任何错，只是按键没反应。
--
-- 预先写入完整默认值，blink 就会在这个基础上做增量补充而不是覆盖。
if vim.lsp and vim.lsp.config then
	local caps = vim.lsp.protocol.make_client_capabilities()
	vim.lsp.config("*", { capabilities = caps })
end

local lazyvim = require("lazyvim")
lazyvim.setup({})
require("lazy").setup({
	spec = {
		--{ import = "overseer" },
		{ import = "plugins" },
		{ import = "plugins.lang.lua" },
		{ import = "plugins.lang.go" },
		{ import = "plugins.lang.java" },
		--{ import = "plugins.lang.python" },
		--{ import = "plugins.lang.dart" },
		--{ import = "plugins.lang.http" },
		{ import = "plugins.dap" },
		{ import = "plugins.ui" },
		{ import = "plugins.lsp-common" },
		-- { import = "plugins.lsp-common.nvim-treesitter" },
		{ import = "plugins.editor" },
		{ import = "plugins.editor.snip.luasnip" },
	},
	defaults = {
		lazy = false,
		version = false,
	},
	install = {
		colorscheme = { "tokyonight", "habamax" },
	},
	checker = { enabled = false },
	ui = {
		border = "rounded",
	},
})
require("config.init")
