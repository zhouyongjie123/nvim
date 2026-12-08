-- Java 语言支持入口（jdtls）。
--
-- 分工：
--   * nvim-java（本文件的插件）—— 装包 + 启动 jdtls：
--       - 下载 jdtls / java-debug / java-test / lombok 到 stdpath("data")/nvim-java/packages
--       - 把这些 jar 塞进 init_options.bundles
--       - 注册 DAP adapter（java）、JUnit runner、Spring Boot 命令
--   * after/lsp/jdtls.lua —— 编辑器侧 settings + 启动用的 JAVA_HOME/PATH
--   * plugins/lang/java/conform.lua —— 保存时格式化走 LSP
--   * config/keymaps/java-code-keymaps.lua —— Java buffer 专属键位
--
-- 关于 JDK 版本（这是最容易踩的坑）：
--   jdtls 本身是个 Java 程序，需要 JDK 21+ 才能跑；
--   你的代码仍按各模块的 sourceCompatibility 编译（Redan 是 17，clients 是 11）。
--   两者互不影响 —— 就像 VS Code 的 Java 插件也是用 JDK21 跑、编译目标 17。

-- spring-boot-tools 是 227MB 的包（application.yml 补全、@ConfigurationProperties 跳转）。
-- nvim-java 的 install 是同步的：本地没包就会在打开第一个 java 文件时卡住编辑器下载，
-- 而这台机器可用内存只剩 2G，不适合再塞常驻的 Spring LS。
-- 这里做成「装好就启用」：预下载完成前自动跳过，不影响启动；
-- 以后想用，把包解压到 packages/spring-boot-tools/1.55.1/ 就会自动生效。
---@return boolean
local function spring_boot_tools_ready()
	local dir = vim.fn.stdpath("data") .. "/nvim-java/packages/spring-boot-tools/1.55.1"
	return vim.fn.isdirectory(dir .. "/extension") == 1
end

return {
	"nvim-java/nvim-java",
	dependencies = {
		"MunifTanjim/nui.nvim",
		"mfussenegger/nvim-dap",
		{
			"JavaHello/spring-boot.nvim",
			commit = "218c0c26c14d99feca778e4d13f5ec3e8b1b60f0",
		},
	},

	-- ft=java 才加载：不打开 java 文件时不占内存，也不去碰下载逻辑
	ft = "java",

	config = function()
		-- Gradle 缓存预热。
		--
		-- 实测：Redan（47 个模块）用命令行跑一次 `gradle projects` 只要 12 秒，
		-- 但如果 jdtls 在冷缓存下自己触发同步，要跑好几分钟（配置阶段 + daemon 冷启动）。
		-- 预热一次之后，jdtls 的 tooling API 同步直接命中缓存，18 秒就能完成索引。
		--
		-- 这里是后台静默执行，不阻塞打开文件；失败也不打扰（比如单文件模式没有 gradle）。
		---@param root string
		local function prewarm_gradle(root)
			local gradle = vim.fn.expand("~/.asdf/data/installs/gradle/8.14/bin/gradle")
			if vim.fn.executable(gradle) ~= 1 then
				return
			end
			-- 只在真正的 Gradle 项目里预热
			local is_gradle = vim.fn.filereadable(root .. "/settings.gradle.kts") == 1
				or vim.fn.filereadable(root .. "/settings.gradle") == 1
			if not is_gradle then
				return
			end

			-- marker 记录「上次预热成功的时间点」，用于避免重复跑。
			-- 注意只在 gradle 成功退出时才写：失败不写，下次打开还能再试一次。
			local marker = vim.fn.stdpath("cache") .. "/jdtls-prewarm-" .. vim.fn.fnamemodify(root, ":t")
			local build_file = root .. "/settings.gradle.kts"
			local mtime = vim.fn.getftime(build_file)
			local marker_mtime = vim.fn.filereadable(marker) == 1 and vim.fn.getftime(marker) or -1
			-- settings 文件比 marker 新 → 配置可能变了，重新预热
			if marker_mtime > mtime and marker_mtime > 0 then
				return
			end

			-- 同一个项目在本次会话里只跑一次（autocmd 每个 java buffer 都会触发）
			_G.java_prewarm_inflight = _G.java_prewarm_inflight or {}
			if _G.java_prewarm_inflight[root] then
				return
			end
			_G.java_prewarm_inflight[root] = true

			vim.system({
				gradle,
				"--console=plain",
				"-q",
				"projects",
			}, {
				cwd = root,
				env = {
					JAVA_HOME = vim.fn.expand("~/.asdf/data/installs/java/temurin-17.0.21.1+2"),
					GRADLE_USER_HOME = vim.fn.expand("~/.gradle"),
				},
			}, function(obj)
				-- ⚠️ 这个回调运行在 fast event 上下文（libuv 的 on_exit），
				-- 不能直接调 vim.fn.* / vim.api.nvim_* 这类 API，否则报
				--   E5560: Vimscript function "writefile" must not be called in a fast event context
				-- 凡是碰 Neovim API 的动作都要包在 vim.schedule 里切回主循环。
				vim.schedule(function()
					_G.java_prewarm_inflight[root] = nil
					-- 只有成功才写 marker，失败留待下次重试
					if obj.code == 0 then
						vim.fn.writefile({ os.date("%Y-%m-%d %H:%M:%S") }, marker)
					end
				end)
			end)
		end

		require("java").setup({
			-- 不要去 Oracle 下 200MB 的 JDK25：本机已有 openjdk-21。
			-- auto_install=false 时 nvim-java 不注入 JAVA_HOME，
			-- 启动用的 JAVA_HOME/PATH 由 after/lsp/jdtls.lua 的 cmd_env 提供
			-- （写在插件 init 里会太晚，拿到的 cmd_env 是 nil，jdtls 会用系统 java 起不来）。
			jdk = {
				auto_install = false,
			},

			-- lombok：@Data / @Slf4j / @Builder 要有 javaagent 才能被 jdtls 识别，
			-- 否则 getter/setter/logger 全报「找不到符号」
			lombok = { enable = true },

			spring_boot_tools = { enable = spring_boot_tools_ready() },
		})

		-- 把 jdtls 真正挂到 filetype=java 上。
		-- nvim-java 只做 vim.lsp.config('jdtls', ...)，enable 需要自己调。
		vim.lsp.enable("jdtls")

		-- 预热 Gradle 缓存：找到项目根后后台跑一次，让之后的 jdtls 同步命中缓存。
		-- 放在 LspAttach 之前触发（FileType 时就能定根），不阻塞编辑器。
		vim.api.nvim_create_autocmd("FileType", {
			group = vim.api.nvim_create_augroup("java_gradle_prewarm", { clear = true }),
			pattern = "java",
			callback = function(ev)
				local name = vim.api.nvim_buf_get_name(ev.buf)
				if name == "" then
					return
				end
				local root = vim.fs.root(name, { "settings.gradle.kts", "settings.gradle", "pom.xml" })
				if root then
					prewarm_gradle(root)
				end
			end,
		})
		-- 当前 buffer 已经是 java 时（插件被 ft 触发加载），FileType 不再触发，手动补一次
		if vim.bo.filetype == "java" then
			local name = vim.api.nvim_buf_get_name(0)
			local root = name ~= "" and vim.fs.root(name, { "settings.gradle.kts", "settings.gradle", "pom.xml" })
			if root then
				prewarm_gradle(root)
			end
		end

		-- Java buffer 专属键位（整理 import、extract 重构、跑测试、调试 main）
		vim.api.nvim_create_autocmd("LspAttach", {
			group = vim.api.nvim_create_augroup("java_lsp_keymaps", { clear = true }),
			callback = function(ev)
				local client = vim.lsp.get_client_by_id(ev.data.client_id)
				if client and client.name == "jdtls" then
					require("config.keymaps.java-code-keymaps").setup(client, ev.buf)
				end
			end,
		})

		-- 导入进度的可见反馈。
		--
		-- jdtls 首次打开一个 Gradle 项目要跑一次 Gradle 同步（Redan 这种 30+ 模块的
		-- 工程需要 5~10 分钟）。如果不提示，表现就是「按 <leader>Jo 没反应、保存不格式化」，
		-- 很容易被误判成配置坏了。
		--
		-- 判定「就绪」不能看 server_capabilities.documentFormattingProvider —— jdtls 的
		-- 这些能力是动态注册的，那个字段永远是 nil。改看 workspace symbol 能不能查出东西，
		-- 这才是「项目索引真的可用」的标志。
		vim.api.nvim_create_autocmd("LspAttach", {
			group = vim.api.nvim_create_augroup("java_import_progress", { clear = true }),
			callback = function(ev)
				local client = vim.lsp.get_client_by_id(ev.data.client_id)
				if not client or client.name ~= "jdtls" then
					return
				end
				-- 只对 Gradle/Maven 项目提示；单文件模式没有导入过程，不用打扰
				local root = client.config.root_dir or ""
				local is_project = vim.fn.filereadable(root .. "/settings.gradle.kts") == 1
					or vim.fn.filereadable(root .. "/settings.gradle") == 1
					or vim.fn.filereadable(root .. "/pom.xml") == 1
				if not is_project then
					return
				end

				vim.notify("jdtls 正在导入项目，首次可能要几分钟（完成前整理 import / 格式化会没反应）", vim.log.levels.INFO)

				local timer = assert(vim.uv.new_timer())
				local tries = 0
				timer:start(
					5000,
					5000,
					vim.schedule_wrap(function()
						tries = tries + 1
						-- 超时保护：8 分钟还没好就停，别无限轮询
						if tries > 96 then
							timer:stop()
							timer:close()
							return
						end
						if not client:is_stopped() then
							local ok, res = pcall(function()
								return client:request_sync("workspace/symbol", { query = "" }, 3000, ev.buf)
							end)
							-- 能返回非空结果 = 索引已就绪
							if ok and res and res.result and #vim.tbl_keys(res.result) > 0 then
								timer:stop()
								timer:close()
								vim.notify("jdtls 索引完成，Java 功能全部可用", vim.log.levels.INFO)
							end
						else
							timer:stop()
							timer:close()
						end
					end)
				)
			end,
		})
	end,
}
