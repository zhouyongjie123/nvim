-- Java 的格式化：交给 jdtls（Eclipse formatter）。
--
-- 为什么不复用全局 conform 的 format_on_save：全局配置里 languages 只列了 go/python 这些，
-- 但 "*" 会兜底 trim_whitespace。conform 解析 formatter 时是按
--   [匹配的 filetype] 然后 ["*"]
-- 两轮都收集，java 没有自己的条目就会只拿到 trim_whitespace，
-- 而 lsp_fallback 在「已经有 CLI formatter」时不会触发 —— 表现就是保存后什么都没变。
-- 所以这里给 java 单独一条，formatters 为空 + lsp_format = "prefer"，
-- 明确表示「java 的格式化只走 LSP」。
return {
	{
		"stevearc/conform.nvim",
		optional = true,
		opts = {
			formatters_by_ft = {
				java = { lsp_format = "prefer" },
			},
		},
	},
}
