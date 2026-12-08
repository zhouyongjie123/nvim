-- Java 项目的构建 / 运行键位（Gradle / Maven）。
--
-- 复用 go-run-keymaps 里的运行面板（M.run）：底部固定窗口、跑完日志留着、
-- 重跑前先清掉上一次。那套逻辑和语言无关，只是文件名带 go，所以这里直接 require 复用，
-- 不再复制一份 60 行的窗口管理代码。
local M = {}

local RunPanel = require("config.keymaps.go-run-keymaps")

-- 构建命令必须在「项目根」执行：
--   * Gradle 多模块项目（Redan）：根是 settings.gradle.kts 那一层，子模块里跑 gradle 会新建一个单模块工程
--   * Maven 多模块：根是顶层 pom.xml（有 <modules> 的那层）
--   * 单模块：就是 pom.xml / build.gradle 所在目录
-- 从当前文件往上找，找不到再退回 cwd。
---@return string
local function project_root()
	local name = vim.api.nvim_buf_get_name(0)
	local start = name ~= "" and name or vim.fn.getcwd()

	-- Gradle 优先：settings 文件是「整个构建」的唯一标志，比 build.gradle 更准
	local settings = vim.fs.find({ "settings.gradle.kts", "settings.gradle" }, {
		upward = true,
		limit = 1,
		path = start,
	})[1]
	if settings then
		return vim.fs.dirname(settings)
	end

	-- Maven：顶层 pom 的特征是带 <modules>，但向上查找时第一个 pom.xml 就是模块最近的根，
	-- 对「在子模块里按快捷键」这个场景反而更符合直觉（编译当前模块而不是全量）
	local pom = vim.fs.find({ "pom.xml" }, { upward = true, limit = 1, path = start })[1]
	if pom then
		return vim.fs.dirname(pom)
	end

	local build = vim.fs.find({ "build.gradle.kts", "build.gradle" }, {
		upward = true,
		limit = 1,
		path = start,
	})[1]
	if build then
		return vim.fs.dirname(build)
	end

	return vim.fn.getcwd()
end

---@return "gradle"|"maven"
local function build_system()
	local root = project_root()
	for _, f in ipairs({ "settings.gradle.kts", "settings.gradle", "build.gradle.kts", "build.gradle" }) do
		if vim.fn.filereadable(root .. "/" .. f) == 1 then
			return "gradle"
		end
	end
	return "maven"
end

-- Redan 这类工程没有 gradlew（见项目约定），直接用 asdf 装的 gradle。
-- 有 wrapper 的项目优先用 wrapper：wrapper 锁定版本，比机器上的全局版本可靠。
---@return string
local function gradle_cmd()
	local root = project_root()
	if vim.fn.executable(root .. "/gradlew") == 1 then
		return "./gradlew"
	end
	return "gradle"
end

local function mvn_cmd()
	local root = project_root()
	if vim.fn.executable(root .. "/mvnw") == 1 then
		return "./mvnw"
	end
	return "mvn"
end

---@param args string
---@param label string
local function gradle(args, label)
	RunPanel.run(gradle_cmd() .. " " .. args, label or ("Gradle: " .. args), project_root())
end

---@param args string
---@param label string
local function maven(args, label)
	RunPanel.run(mvn_cmd() .. " " .. args, label or ("Maven: " .. args), project_root())
end

M.setup = function(map, opt)
	opt = opt or { noremap = true, silent = true }

	-- 每次返回新表：tbl_extend 会改第一个参数，直接传 opt 会让 desc 串到后续键位
	---@param desc string
	local function o(desc)
		return vim.tbl_extend("force", {}, opt, { desc = desc })
	end

	-- 编译：Gradle 用 compileJava（只编译不改 jar）；Maven 用 compile
	map("n", "<leader>rjc", function()
		if build_system() == "gradle" then
			gradle("compileJava --console=plain", "Gradle: compileJava")
		else
			maven("-q compile", "Maven: compile")
		end
	end, o("Java 构建: 编译"))

	-- 测试：只想跑当前测试类时用 <leader>Jt（nvim-java 的单测 runner）
	map("n", "<leader>rjt", function()
		if build_system() == "gradle" then
			gradle("test --console=plain", "Gradle: test")
		else
			maven("test", "Maven: test")
		end
	end, o("Java 构建: 跑测试"))

	-- 打包
	map("n", "<leader>rjb", function()
		if build_system() == "gradle" then
			gradle("build -x test --console=plain", "Gradle: build (skip tests)")
		else
			maven("-q package -DskipTests", "Maven: package (skip tests)")
		end
	end, o("Java 构建: 打包(跳过测试)"))

	-- 依赖解析：多模块项目 import 报红时，先看这一步能不能过
	map("n", "<leader>rjd", function()
		if build_system() == "gradle" then
			gradle("dependencies --console=plain", "Gradle: dependencies")
		else
			maven("dependency:tree", "Maven: dependency:tree")
		end
	end, o("Java 构建: 依赖树"))

	-- 跑 Spring Boot（这是你现有 run 配置里的默认 java 命令，保持一致）
	map("n", "<leader>rjr", function()
		if build_system() == "gradle" then
			gradle("bootRun --console=plain", "Gradle: bootRun")
		else
			maven("spring-boot:run", "Maven: spring-boot:run")
		end
	end, o("Java 构建: 运行 Spring Boot"))

	-- 列出可执行任务 / 生命周期，忘记任务名的时候用
	map("n", "<leader>rjh", function()
		if build_system() == "gradle" then
			gradle("tasks --all --console=plain", "Gradle: tasks --all")
		else
			maven("help:describe -Ddetail=false", "Maven: help:describe")
		end
	end, o("Java 构建: 列出任务"))
end

M.project_root = project_root

return M
