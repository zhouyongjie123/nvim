-- Java 专用键位（只在 jdtls attach 的 buffer 上生效）。
--
-- 这个文件之前从未被加载过：config/keymaps/keymaps.lua 里只 require 了
-- bufferline / nvim-tree / code-keymaps / yanky / go-run 五个，
-- 所以下面那些键以前一个都按不出来。现在由 plugins/lang/java/nvim-java.lua
-- 在 LspAttach 时调用 M.setup(client, bufnr) 挂上去。
--
-- 前缀用 <leader>J 而不是 <leader>j：<leader>j 已经被 flash 的行跳占用了。

local M = {}

M.setup = function(client, bufnr)
	if not vim.api.nvim_buf_is_valid(bufnr) then
		return
	end
	if client and client.name ~= "jdtls" then
		return
	end

	local base = { buffer = bufnr, silent = true }

	-- 每次返回新表：tbl_extend 会改第一个参数，
	-- 直接传 base 会让 desc 串到后面所有的键位上。
	---@param desc string
	local function o(desc)
		return vim.tbl_extend("force", {}, base, { desc = desc })
	end
	local map = vim.keymap.set

	-- 整理 import（等价 IDEA 的 Ctrl+Alt+O）。
	--
	-- jdtls 的 organize imports 是 client command（java.edit.organizeImports），
	-- 不是带 edit 的 CodeAction。走 code_action({only={"source.organizeImports"}})
	-- 在文件里有未解析符号时经常什么都不发生，所以这里直接发 command。
	-- nvim-java 的 java.refactor 只注册了 extract_*，没有 organize_imports，
	-- 因此只能自己 exec_cmd（顺带删掉没用到的 import 也是这个命令自带的）。
	map("n", "<leader>Jo", function()
		local c = vim.lsp.get_clients({ bufnr = bufnr, name = "jdtls" })[1]
		if not c then
			vim.notify("jdtls 未连接", vim.log.levels.WARN)
			return
		end
		c:exec_cmd({
			title = "Organize Imports",
			command = "java.edit.organizeImports",
			arguments = { vim.uri_from_bufnr(bufnr) },
		}, { bufnr = bufnr })
	end, o("Java: 整理 import"))

	-- 手动格式化整个文件（保存时也会自动跑，这个是补刀用）
	map({ "n", "x" }, "<leader>Jf", function()
		require("conform").format({ bufnr = bufnr, async = true, lsp_format = "prefer" })
	end, o("Java: 格式化"))

	-- 重构：extract xxx。nvim-java 把这些注册成 java.refactor.*
	-- 注意 range = 2，native 模式下默认作用于当前词/行，visual 模式下作用于选区
	local function refactor(name, desc)
		return function()
			local java = require("java")
			if java.refactor and java.refactor[name] then
				java.refactor[name]()
			else
				vim.notify("jdtls 还没就绪（java.refactor 未注册）", vim.log.levels.WARN)
			end
		end, o(desc)
	end

	map("n", "<leader>Jv", refactor("extract_variable", "Java: 提取变量"))
	map("x", "<leader>Jv", refactor("extract_variable", "Java: 提取变量"))
	map("n", "<leader>Jc", refactor("extract_constant", "Java: 提取常量"))
	map("x", "<leader>Jc", refactor("extract_constant", "Java: 提取常量"))
	map("n", "<leader>Jm", refactor("extract_method", "Java: 提取方法"))
	map("x", "<leader>Jm", refactor("extract_method", "Java: 提取方法"))
	map("n", "<leader>JF", refactor("extract_field", "Java: 提取字段"))
	map("x", "<leader>JF", refactor("extract_field", "Java: 提取字段"))

	-- 跑测试：nvim-java 的 java-test（背后是 vscode-java-test 那套 JUnit runner）
	map("n", "<leader>Jt", function()
		require("java").test.run_current_method()
	end, o("Java: 运行当前测试方法"))
	map("n", "<leader>JT", function()
		require("java").test.run_current_class()
	end, o("Java: 运行当前测试类"))
	map("n", "<leader>Jd", function()
		require("java").test.debug_current_method()
	end, o("Java: 调试当前测试方法"))
	map("n", "<leader>JD", function()
		require("java").test.debug_current_class()
	end, o("Java: 调试当前测试类"))

	-- 运行 / 停止主程序（nvim-java 自带 runner，带日志窗口）
	map("n", "<leader>Jr", function()
		vim.cmd("JavaRunnerRunMain")
	end, o("Java: 运行 main"))
	map("n", "<leader>Js", function()
		vim.cmd("JavaRunnerStopMain")
	end, o("Java: 停止 main"))
	map("n", "<leader>Jl", function()
		vim.cmd("JavaRunnerToggleLogs")
	end, o("Java: 运行日志"))

	-- 编译整个 workspace（等价 IDEA 的 Build Project）。
	-- 多模块 Gradle 项目改了 build.gradle 之后 jdtls 有时不重算，
	-- 手动触发一次 compile workspace 比重启 LSP 快。
	map("n", "<leader>Jb", function()
		vim.cmd("JavaBuildBuildWorkspace")
	end, o("Java: 编译工作区"))

	-- 调试主程序：nvim-java 在 jdtls attach 时会把 java 的 launch 配置塞进
	-- dap.configurations.java，这里直接挑一个跑。
	-- 断点 / 步进 / 变量窗口沿用你已有的通用键位（<leader>dp、F6~F10、<leader>Ds）；
	-- 调试输出走 dap-view 的 terminal 面板。
	map("n", "<leader>Jx", function()
		local dap = require("dap")
		local configs = dap.configurations.java or {}
		if #configs == 0 then
			vim.notify("Java 调试配置还没就绪，等 jdtls 索引完再试（:JavaDapConfig 可手动触发）", vim.log.levels.WARN)
			return
		end
		vim.ui.select(configs, {
			prompt = "选择调试配置",
			format_item = function(c)
				return c.name or "?"
			end,
		}, function(choice)
			if choice then
				dap.run(choice)
			end
		end)
	end, o("Java: 调试（选 main class）"))
end

return M
