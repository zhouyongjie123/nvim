-- Java / jdtls 的语言服务器设置。
--
-- 分工：
--   * plugins/lang/java/nvim-java.lua —— 启动 jdtls（装包、bundles、DAP、JUnit runner）
--   * 本文件 —— 编辑器侧的 settings（JDK 运行时表、格式化 profile、诊断级别）
--   * plugins/lang/java/conform.lua —— 保存时格式化的调度
--
-- 为什么写在 after/lsp/ 而不是 vim.lsp.config("jdtls", ...)：
-- nvim 合并 config 的顺序是  '*'  →  rtp 下的 lsp/*.lua  →  vim.lsp.config 显式设置，
-- 越靠后优先级越高。nvim-java 在 ft=java 时也调 vim.lsp.config，谁先谁后取决于
-- 插件加载时机；写在这里能避开这个不确定性（两边都会深合并，不冲突）。

local M = {}

-- 两个 JDK 都是 asdf 装好的。写成绝对路径而不是靠 PATH：
-- jdtls 需要按 name（JavaSE-17 / JavaSE-21）解析 classpath，
-- 对应的 runtime 找不到就会报 "The project was not built since its build path is incomplete"。
local JDK17 = vim.fn.expand("~/.asdf/data/installs/java/temurin-17.0.21.1+2")
local JDK21 = vim.fn.expand("~/.asdf/data/installs/java/openjdk-21")

-- jdtls 自己也是个 Java 程序，需要 JDK 来跑。
--
-- 为什么用 21：jdtls 1.54 要求运行时 21~25，给 17 会直接起不来
-- （"Java version mismatch: JDTLS 1.54.0 requires Java 21 <= java >= 25, but found Java 17"）。
-- 这和「你的代码按 JDK17 编译」不冲突——编译目标由项目的 sourceCompatibility 决定，
-- 两个 JDK 都登记在下面的 runtimes 表里。
local jdtls_runtime = vim.fn.isdirectory(JDK21) == 1 and JDK21 or JDK17

-- Gradle 安装目录（不是 shim，buildship 要的是发行版根目录，里面要有 bin/gradle）。
-- auto-detect：先试 asdf 的具体版本，再退回环境变量。
---@return string
local function find_gradle_home()
	local candidates = {
		vim.fn.expand("~/.asdf/data/installs/gradle/8.14"),
		vim.fn.expand("~/.gradle/wrapper/dists"),
	}
	for _, dir in ipairs(candidates) do
		if vim.fn.isdirectory(dir .. "/bin") == 1 then
			return dir
		end
	end
	-- 兜底：从 PATH 上的 gradle 反推（shim 的话是 ~/.asdf/data/shims/gradle，反推不出根目录，所以放最后）
	local exe = vim.fn.exepath("gradle")
	if exe ~= "" then
		return vim.fn.fnamemodify(exe, ":h:h")
	end
	return ""
end

local GRADLE_HOME = find_gradle_home()

-- 为什么写在这里而不是插件里：
-- nvim-java 是在 FileType java 时才加载的，插件 init 里设的 cmd_env 会晚于本次
-- LSP 配置解析，实测拿到的还是 nil（jdtls 就会用系统 java = temurin-17，直接起不来）。
-- after/lsp/*.lua 在解析配置时一定会被读进来，时机可靠。
local cmd_env = {
	-- jdtls 的启动脚本和它拉起的 Gradle 都读 JAVA_HOME
	JAVA_HOME = jdtls_runtime,
	-- 让 jdtls 内部调用的 `java` 也落到这个 JDK 上
	PATH = jdtls_runtime .. "/bin:" .. vim.fn.getenv("PATH"),
	-- buildship 通过 GRADLE_HOME 找 gradle 发行版；java.import.gradle.home 是首选，
	-- 这里再给一份环境变量做双保险（有些 buildship 版本只认 env）
	GRADLE_HOME = GRADLE_HOME,
	GRADLE_USER_HOME = vim.fn.expand("~/.gradle"),
}

-- jdtls 的堆上限。
-- nvim-java 给的 JVM 参数只有 -Xms1G 没有 -Xmx，等于放任 JVM 拿到「物理内存 1/4」
-- （这台机 15G → 3.7G 上限）。而实际可用内存只剩 1.5G 左右，开 Redan 这种
-- 30+ 模块的工程很容易把机器压进 swap（swap 已经用满 4G），编辑卡顿就跟着来。
-- 通过环境变量覆盖：JVM 会用它替代默认的 MaxHeapSize，后出现的参数生效。
cmd_env.JAVA_TOOL_OPTIONS = "-Xmx2g -XX:MaxMetaspaceSize=512m"

---@param p string
---@return boolean
local function is_dir(p)
	return vim.fn.isdirectory(p) == 1
end

-- name 里的版本号必须和 jdtls 的 execution environment 对得上（JavaSE-17 / JavaSE-21），
-- 否则 import 完成、跳转都正常，但编译期诊断会整片标红。
local runtimes = {}
if is_dir(JDK17) then
	table.insert(runtimes, { name = "JavaSE-17", path = JDK17, default = true })
end
if is_dir(JDK21) then
	table.insert(runtimes, { name = "JavaSE-21", path = JDK21 })
end

M.settings = {
	java = {
		-- 编译目标由项目自己决定（Gradle/Maven 的 sourceCompatibility），
		-- jdtls 按 runtimes 表里登记的 JDK 去解析各模块的 classpath。
		configuration = {
			runtimes = runtimes,
			-- 不要后台自动跑 Gradle 同步：Redan 有 30+ 模块，
			-- 每次改动都全量 sync 会持续吃 1~2G 内存（本机可用内存只剩 2G）。
			-- interactive = 只在 build.gradle 变更后弹提示，由你决定什么时候刷新。
			updateBuildConfiguration = "interactive",
		},

		signatureHelp = { enabled = true },
		contentProvider = { preferred = "fernflower" },

		-- 补全：jdtls 自己的补全项质量比通用 LSP 好，别被别的源盖住
		completion = {
			favoriteStaticMembers = {
				"org.junit.jupiter.api.Assertions.*",
				"org.junit.Assert.*",
				"java.util.Objects.requireNonNull",
				"java.util.Objects.requireNonNullElse",
				"org.mockito.Mockito.*",
			},
			-- import 排序：项目现有代码是「第三方在前、java/javax 在后」，
			-- 和 jdtls 默认的 java -> javax -> org -> com 正好相反。
			-- 所以这里按实际顺序登记，让 <leader>Jo 整理 import 时不会大面积重排。
			--
			-- 注意：jdtls 的 importOrder 只能表达「组的先后」，不能表达「组之间插空行」
			-- （那是 IDEA 的 Organize Imports 才有的能力）。你代码里 java.* 前面那个空行，
			-- 整理 import 后会被去掉——这是 jdtls 的限制，不是配置写错。
			importOrder = { "cn", "com", "org", "java", "javax" },
			-- 方法补全后自动填参数名（IDEA 的行为）
			guessMethodArguments = true,
		},

		hover = { enabled = true },
		implementations = { enabled = true },

		-- 诊断：把「未使用的 import / 局部变量」降级成 information，
		-- 不然打开一个老文件满屏黄色波浪线
		diagnostics = {
			unusedImport = "information",
			unusedLocal = "information",
			unusedPrivate = "information",
		},

		-- 格式化：用仓库里那份「空格缩进」的 profile。
		-- JDT LS 出厂默认缩进是 Tab，不指定的话保存会把 4 空格全改成 Tab。
		format = {
			enabled = true,
			settings = {
				url = vim.fn.stdpath("config") .. "/java-format.xml",
				profile = "Neovim-4spaces",
			},
		},

		-- 保存动作交给 conform 统一调度（见 plugins/lang/java/conform.lua），
		-- 这里不挂 jdtls 自己的 save action，否则会格式化两遍
		saveActions = {},

		-- 项目导入
		--
		-- ⚠️ 这段是「打开 Redan 就卡死」的修复，别随手改回去。
		--
		-- Redan 没有 gradlew、没有 gradle/wrapper/gradle-wrapper.properties（项目约定：
		-- 直接用 asdf 装的 gradle）。而 jdtls 用的 buildship 默认 wrapper.enabled = true，
		-- 找不到 wrapper 就反复重试同步，日志里刷：
		--   "No previous Gradle project at /home/zyj/project/redan, it must be synchronized"
		-- 后果：项目永远导入不进去，而且有个任务在无限重试，把编辑器和机器一起拖住。
		--
		-- 修法：关掉 wrapper，显式指定系统 gradle 的 home。
		-- 实测修复后（先跑一次 `gradle projects` 预热缓存）：jdtls 18 秒完成索引，
		-- 引用搜索能跨文件找到 21 处，诊断 0 错误 —— 这才是正常状态。
		import = {
			gradle = {
				enabled = true,
				-- 不用 wrapper（Redan 本来就没有）
				wrapper = { enabled = false },
				-- 指向 asdf 装的 gradle 安装目录（不是 shim，buildship 要的是发行版根目录）
				home = GRADLE_HOME,
				-- 有 wrapper 的项目要用特定版本时，jdtls 会去下 distributions；
				-- 留空表示「用 home 指定的那个版本」
				version = "",
				-- 复用命令行那套 Gradle 缓存（~/.gradle 里已有 683MB 依赖），
				-- 不然 buildship 会另建缓存目录，把依赖重新下一遍
				user = { home = vim.fn.expand("~/.gradle") },
			},
			maven = { enabled = true },
		},

		-- inlay hints：只显示字面量参数名。
		-- 全开（all）会在每个方法调用后挂一串灰字，读代码时噪音很大。
		inlayHints = {
			parameterNames = { enabled = "literals" },
		},
	},
}

-- 注意：这里千万不要写 init_options.bundles。
-- nvim-java 会把 java-debug / java-test / spring-boot / lombok 的 jar 路径塞进 bundles，
-- 而 vim.lsp.config 的合并是 tbl_deep_extend("force")——空表也会把那一串 jar 覆盖掉，
-- 结果是调试、测试、Spring 支持全部失效，且没有任何报错。
M.cmd_env = cmd_env

return M
