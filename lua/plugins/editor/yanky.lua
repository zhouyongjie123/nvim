return {
	"gbprod/yanky.nvim",
	desc = "Better Yank/Paste",
	dependencies = { "folke/snacks.nvim" },
	lazy = false,
	opts = function()
		local yanky = require("yanky")
		-- 禁用启动时/切窗口时对系统剪贴板的自动读取（同步 wl-paste 可能阻塞导致卡死）
		yanky.init_history = function()
			require("yanky.history").sync_with_numbered_registers()
		end
		-- 注意：opts 必须返回配置表，由 lazy.nvim 调用 setup；手动 setup 会被覆盖
		return {
			system_clipboard = {
				sync_with_ring = false,
			},
			highlight = { timer = 150 },
			picker = {
				select = {
					action = nil, -- nil to use default put action
				},
			},
		}
	end,
	keys = {
		{
			"<leader>p",
			function()
				Snacks.picker.yanky()
			end,
			mode = { "n", "x" },
			desc = "Open Yank History",
		},
	},
}
