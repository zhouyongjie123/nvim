-- 侧边图标条：最外侧一条窄浮窗，竖排图标，鼠标点击展开/收起对应面板（常驻，IDEA 风格）
local M = {}

---@class StripeButton
---@field icon string
---@field ft string   面板窗口的 filetype（用于判断是否已打开）
---@field toggle fun()

local edges = {
	left = {
		{
			icon = "\u{e5ff}",
			ft = "NvimTree",
			toggle = function()
				local api = require("nvim-tree.api")
				if api.tree.is_visible() then
					api.tree.close()
				else
					api.tree.open()
				end
			end,
		},
	},
	right = {
		{
			icon = "\u{f01bc}",
			ft = "aerial",
			toggle = function()
				require("aerial").toggle({ focus = true })
			end,
		},
		{
			icon = "\u{f057}",
			ft = "trouble",
			toggle = function()
				vim.cmd("Trouble diagnostics toggle")
			end,
		},
	},
}

local WIDTH = 4

---@class StripeState
---@field win integer
---@field buf integer
---@field config table
local state = {}

local icon_ns = vim.api.nvim_create_namespace("sidebar_stripe_icon")
local hover_ns = vim.api.nvim_create_namespace("sidebar_stripe_hover")

local function ft_has_win(ft)
	for _, win in ipairs(vim.api.nvim_list_wins()) do
		if vim.bo[vim.api.nvim_win_get_buf(win)].filetype == ft then
			return true
		end
	end
	return false
end

local function render(edge)
	local s = state[edge]
	local buf = s.buf
	local btns = edges[edge]
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, {})
	vim.api.nvim_buf_clear_namespace(buf, icon_ns, 0, -1)
	for i, b in ipairs(btns) do
		local line = b.icon .. string.rep(" ", math.max(0, WIDTH - vim.fn.strwidth(b.icon)))
		vim.api.nvim_buf_set_lines(buf, i - 1, i - 1, false, { line })
		local hl = ft_has_win(b.ft) and "StripeActive" or "StripeIcon"
		vim.api.nvim_buf_set_extmark(buf, icon_ns, i - 1, 0, {
			hl_group = hl,
			end_col = WIDTH,
			hl_eol = true,
		})
	end
end

local function set_hover(edge, row)
	local s = state[edge]
	vim.api.nvim_buf_clear_namespace(s.buf, hover_ns, 0, -1)
	if row and row >= 1 and row <= #edges[edge] then
		vim.api.nvim_buf_set_extmark(s.buf, hover_ns, row - 1, 0, {
			hl_group = "StripeHover",
			end_col = WIDTH,
			hl_eol = true,
			priority = 10,
		})
	end
end

local function click(edge)
	local row = vim.fn.getmousepos().winrow
	local btn = edges[edge][row]
	if btn then
		btn.toggle()
	end
end

local function reposition(edge)
	local s = state[edge]
	if not vim.api.nvim_win_is_valid(s.win) then
		return
	end
	s.config.height = vim.o.lines
	s.config.col = edge == "left" and 0 or (vim.o.columns - WIDTH)
	vim.api.nvim_win_set_config(s.win, s.config)
end

local function create(edge)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.bo[buf].buftype = "nofile"
	vim.bo[buf].bufhidden = "hide"
	vim.bo[buf].filetype = "edgy-stripe"
	vim.b[buf].edgy_disable = true

	local cfg = {
		relative = "editor",
		width = WIDTH,
		height = vim.o.lines,
		row = 0,
		col = edge == "left" and 0 or (vim.o.columns - WIDTH),
		focusable = false,
		style = "minimal",
		zindex = 250,
		mouse = true,
	}

	local win = vim.api.nvim_open_win(buf, false, cfg)

	state[edge] = { win = win, buf = buf, config = cfg }
	render(edge)

	vim.keymap.set("n", "<LeftMouse>", function()
		click(edge)
	end, { buffer = buf, silent = true })

	vim.keymap.set("n", "<MouseMove>", function()
		set_hover(edge, vim.fn.getmousepos().winrow)
	end, { buffer = buf, silent = true })
end

function M.setup()
	vim.api.nvim_set_hl(0, "StripeIcon", { fg = "#7f849c", bg = "NONE", default = true })
	vim.api.nvim_set_hl(0, "StripeHover", { fg = "#cdd6f4", bg = "#313244", default = true })
	vim.api.nvim_set_hl(0, "StripeActive", { fg = "#89b4fa", bg = "#313244", default = true })

	for _, edge in ipairs({ "left", "right" }) do
		create(edge)
	end

	vim.o.mousemoveevent = true
	local group = vim.api.nvim_create_augroup("sidebar_stripe", { clear = true })
	vim.api.nvim_create_autocmd({ "WinEnter", "WinClosed", "BufWinEnter" }, {
		group = group,
		callback = function()
			vim.schedule(function()
				for edge in pairs(state) do
					render(edge)
				end
			end)
		end,
	})
	vim.api.nvim_create_autocmd("VimResized", {
		group = group,
		callback = function()
			for edge in pairs(state) do
				reposition(edge)
			end
		end,
	})
end

return M
