local M = {}

M.setup = function(map, opt)
	local default_opts = { desc = "Yanky mapping" }
	local map_opts = vim.tbl_deep_extend("force", default_opts, opt or {})
	-- 原样粘贴，不自动调整缩进（自动缩进粘贴用 ]p / [p）
	map({ "n", "x" }, "p", "<Plug>(YankyPutAfter)", map_opts)
	map({ "n", "x" }, "P", "<Plug>(YankyPutBefore)", map_opts)
	map({ "n", "x" }, "gp", "<Plug>(YankyGPutAfter)", map_opts)
	map({ "n", "x" }, "gP", "<Plug>(YankyGPutBefore)", map_opts)
end

return M
