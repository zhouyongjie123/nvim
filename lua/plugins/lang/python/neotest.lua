return {
	"nvim-neotest/neotest",
	dependencies = {
		"nvim-neotest/nvim-nio",
		"nvim-lua/plenary.nvim",
		"nvim-treesitter/nvim-treesitter",
		"nvim-neotest/neotest-python",
	},
	opts = {
		adapters = {
			["neotest-python"] = {
				runner = "pytest",
				python = "python3",
			},
		},
		status = { virtual_text = true },
		output = { open_on_run = true },
		quickfix = { enabled = true },
	},
	config = function(_, opts)
		local neotest = require("neotest")
		neotest.setup(opts)
	end,
}
