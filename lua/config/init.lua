require("config.keymaps.keymaps")
require("config.options")
require("config.highlights")
require("config.rainbow")

-- 启动时如果出现真正的错误，只提示、不阻塞（原来的 getchar 等待按键会表现为"卡死"）
vim.api.nvim_create_autocmd("VimEnter", {
	once = true,
	callback = function()
		local msgs = vim.fn.execute("messages")
		if msgs:find("Error detected while processing") or msgs:find("E%d+:") then
			vim.notify("启动过程中出现错误，请执行 :messages 查看", vim.log.levels.WARN)
		end
	end,
})
