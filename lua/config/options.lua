-- utf8
vim.g.encoding = "UTF-8"
vim.o.fileencoding = "utf-8"
-- jkhl 移动时光标周围保留8行
vim.o.scrolloff = 20
vim.o.sidescrolloff = 20
-- 禁用相对行号
vim.wo.number = true
vim.wo.relativenumber = false
-- 高亮所在行
vim.wo.cursorline = true
-- 显示左侧图标指示列
vim.wo.signcolumn = "yes"
-- 右侧参考线，超过表示代码太长了，考虑换行
-- vim.wo.colorcolumn = "80"
-- 缩进2个空格等于一个Tab
vim.o.tabstop = 4
vim.bo.tabstop = 4
vim.o.softtabstop = 4
vim.o.shiftround = true
-- >> << 时移动长度
vim.o.shiftwidth = 4
vim.bo.shiftwidth = 4
-- 空格替代tab
vim.o.expandtab = true
vim.bo.expandtab = true
-- 新行对齐当前行
vim.o.autoindent = true
vim.bo.autoindent = true
vim.o.smartindent = true
-- 搜索大小写不敏感，除非包含大写
vim.o.ignorecase = true
vim.o.smartcase = true
-- 搜索不要高亮
vim.o.hlsearch = false
-- 边输入边搜索
vim.o.incsearch = true
-- 命令行高为2，提供足够的显示空间
vim.o.cmdheight = 2
-- 当文件被外部程序修改时，自动加载
vim.o.autoread = true
vim.bo.autoread = true
-- 禁止折行
vim.wo.wrap = false
-- 光标在行首尾时<Left><Right>可以跳到下一行
vim.o.whichwrap = "<,>,[,]"
-- 允许隐藏被修改过的buffer
vim.o.hidden = true
-- 鼠标支持
vim.o.mouse = "a"
-- 禁止创建备份文件
vim.o.backup = false
vim.o.writebackup = false
vim.o.swapfile = false
-- smaller updatetime
vim.o.updatetime = 300
-- 设置 timeoutlen 为等待键盘快捷键连击时间500毫秒，可根据需要设置
vim.o.timeoutlen = 500
-- split window 从下边和右边出现
vim.o.splitbelow = true
vim.o.splitright = true
-- 自动补全不自动选中
vim.g.completeopt = "menu,menuone,noselect,noinsert"
-- 样式
vim.o.background = "dark"
-- 不可见字符不显示
vim.o.list = false
-- 只把空格显示为一个点
vim.o.listchars = "space:·"
-- 补全增强
vim.o.wildmenu = true
-- Dont' pass messages to |ins-completin menu|
vim.o.shortmess = vim.o.shortmess .. "c"
-- 补全最多显示10行
vim.o.pumheight = 10
-- 永远显示 tabline
vim.o.showtabline = 2
-- 使用增强状态栏插件后不再需要 vim 的模式提示
vim.o.showmode = false
vim.opt.clipboard = "unnamedplus" -- 使用系统剪贴板 "+"（Ctrl+C 复制的内容）

-- 异步缓存系统剪贴板：
-- 本机 wl-paste 单次读取需要数秒（系统剪贴板桥接慢），若在 p 时同步读取会明显卡顿。
-- 这里用 wl-paste --watch 在后台持续把剪贴板内容写入缓存文件，p 时直接读缓存，瞬时完成。
if vim.fn.executable("wl-paste") == 1 and vim.fn.executable("wl-copy") == 1 then
	local cache_dir = vim.fn.stdpath("cache") .. "/clipboard"
	vim.fn.mkdir(cache_dir, "p")
	local files = { ["+"] = cache_dir .. "/plus", ["*"] = cache_dir .. "/primary" }
	local jobs = {}

	local function read_cache(reg)
		local f = io.open(files[reg], "rb")
		if not f then
			return nil
		end
		local data = f:read("*a")
		f:close()
		if not data or data == "" then
			return nil
		end
		return vim.split((data:gsub("\n$", "")), "\n", { plain = true })
	end

	local function write_cache(reg, data)
		local f = io.open(files[reg], "wb")
		if f then
			f:write(data)
			f:close()
		end
	end

	local function reg_args(reg)
		return reg == "*" and { "--primary" } or {}
	end

	-- 异步读取一次当前内容，填充缓存（同一寄存器同时只允许一个读取任务）
	local refreshing = {}
	local function refresh(reg)
		if refreshing[reg] then
			return
		end
		refreshing[reg] = true
		local cmd = { "wl-paste", "--no-newline" }
		vim.list_extend(cmd, reg_args(reg))
		local ok, job = pcall(vim.system, cmd, {}, function(res)
			refreshing[reg] = nil
			if res.code == 0 and res.stdout and res.stdout ~= "" then
				write_cache(reg, res.stdout)
			end
		end)
		if not ok then
			refreshing[reg] = nil
		elseif job then
			table.insert(jobs, job)
		end
	end

	-- 后台监听剪贴板变化，有变化就把内容写入缓存
	local watching = true
	local function watch(reg)
		local file = files[reg]
		local script = string.format('cat > "%s.tmp" && mv "%s.tmp" "%s"', file, file, file)
		local cmd = { "wl-paste", "--watch", "sh", "-c", script }
		vim.list_extend(cmd, reg_args(reg))
		local function start()
			if not watching then
				return
			end
			local ok, job = pcall(vim.system, cmd, {}, function()
				-- 剪贴板里是图片等非文本内容时 wl-paste 会退出，稍后重启监听
				vim.defer_fn(start, 1000)
			end)
			if ok and job then
				table.insert(jobs, job)
			end
		end
		start()
	end

	local copy, paste = {}, {}
	for _, reg in ipairs({ "+", "*" }) do
		copy[reg] = function(lines, regtype)
			local text = table.concat(lines, "\n")
			if regtype == "V" then
				text = text .. "\n"
			end
			write_cache(reg, text)
			local cmd = { "wl-copy", "--type", "text/plain" }
			vim.list_extend(cmd, reg_args(reg))
			-- 异步写入，避免 wl-copy 阻塞
			local ok, job = pcall(vim.system, cmd, { stdin = text, text = true })
			if ok and job then
				table.insert(jobs, job)
				vim.defer_fn(function()
					pcall(function()
						job:kill(9)
					end)
				end, 2000)
			end
		end
		paste[reg] = function()
			local cached = read_cache(reg)
			if cached then
				return cached
			end
			-- 缓存还没就绪时，做一次带超时的同步读取（最多 1.5s），避免长时间卡住
			local cmd = { "wl-paste", "--no-newline" }
			vim.list_extend(cmd, reg_args(reg))
			local ok, job = pcall(vim.system, cmd, {})
			if ok and job then
				local res = job:wait(1500)
				if not res then
					pcall(function()
						job:kill(9)
					end)
					return {}
				end
				if res.code == 0 and res.stdout and res.stdout ~= "" then
					write_cache(reg, res.stdout)
					return vim.split(res.stdout, "\n", { plain = true })
				end
			end
			return {}
		end
	end
	vim.g.clipboard = { name = "wl-cache", copy = copy, paste = paste, cache_enabled = 0 }

	refresh("+")
	refresh("*")
	watch("+")
	watch("*")

	vim.api.nvim_create_autocmd("FocusGained", {
		callback = function()
			refresh("+")
			refresh("*")
		end,
	})
	vim.api.nvim_create_autocmd("VimLeavePre", {
		callback = function()
			watching = false
			for _, job in ipairs(jobs) do
				pcall(function()
					job:kill(9)
				end)
			end
		end,
	})
end

-- 全局诊断配置（推荐配置）
vim.diagnostic.config({
	underline = true,
	update_in_insert = false,
	virtual_text = {
		spacing = 4, -- 虚拟文本与代码的间距
		source = "if_many", -- 仅当多个诊断来源时显示来源
		prefix = "●", -- 诊断前缀（可用图标替代）
	},
	signs = {
		text = {
			[vim.diagnostic.severity.ERROR] = " ",
			[vim.diagnostic.severity.WARN] = " ",
			[vim.diagnostic.severity.HINT] = " ",
			[vim.diagnostic.severity.INFO] = " ",
		},
	},
	severity_sort = true,
	float = {
		border = "rounded", -- 浮窗圆角边框
		source = "always", -- 始终显示诊断来源（如 eslint、lua_ls）
		header = "", -- 隐藏浮窗头部
		prefix = "", -- 隐藏浮窗前缀
	},
})
