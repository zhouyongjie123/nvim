return {
	"folke/edgy.nvim",
	event = "VeryLazy",
	init = function()
		-- 打开/关闭侧边栏时不让主编辑区 split 跳动
		vim.opt.splitkeep = "screen"
	end,
	keys = {
		{ "<leader>ue", function() require("edgy").toggle() end, desc = "Edgy Toggle" },
		{ "<leader>uE", function() require("edgy").select() end, desc = "Edgy Select Window" },
	},
	opts = {
		animate = { enabled = false },
		exit_when_last = false,
		close_when_all_hidden = true,
		-- 让各面板保留自己的 signcolumn（图标列），edgy 默认会置为 no
		wo = {
			signcolumn = "auto",
		},
		options = {
			left = { size = 40 },
			right = { size = 30 },
			bottom = { size = 10 },
		},
		left = {
			{ title = "Files", ft = "NvimTree" },
		},
		right = {
			{ title = "Symbols", ft = "aerial" },
			{
				title = "Trouble",
				ft = "trouble",
				-- 保留 trouble 自己的 winbar（预览开关等）
				wo = { winbar = false },
				-- 只接管普通 split，忽略浮动窗口
				filter = function(_, win)
					return vim.api.nvim_win_get_config(win).relative == ""
				end,
			},
		},
		bottom = {
			{ title = "Neotest Summary", ft = "neotest-summary" },
			{ title = "Neotest Output", ft = "neotest-output-panel", size = { height = 15 } },
			{
				title = "DAP View",
				ft = "dap-view",
				-- 保留 dap-view 自己的 winbar（scopes/repl/watches 等页签）
				wo = { winbar = false },
				size = { height = 0.25 },
			},
		},
	},
}
