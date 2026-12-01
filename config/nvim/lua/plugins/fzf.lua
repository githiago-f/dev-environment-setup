-- fzf-lua: every picker runs on the fzf binary (live grep with rg, files with fd)
vim.pack.add({ "https://github.com/ibhagwan/fzf-lua" })

local fzf = require("fzf-lua")

fzf.setup({
	"default-title",
	winopts = {
		height = 0.9,
		width = 0.9,
		preview = { layout = "flex", flip_columns = 140, scrollbar = "float" },
	},
	keymap = {
		fzf = {
			["ctrl-q"] = "select-all+accept", -- send everything to the quickfix list
			["ctrl-d"] = "preview-page-down",
			["ctrl-u"] = "preview-page-up",
		},
	},
	files = {
		fd_opts = "--color=never --type f --hidden --follow --exclude .git",
	},
	grep = {
		-- search all file contents, hidden files included (still honours .gitignore);
		-- inside live grep, type `foo -- *.go` to filter by glob, ctrl-g toggles fuzzy/regex
		rg_opts = "--column --line-number --no-heading --color=always --smart-case --hidden --glob=!.git/ --max-columns=4096 -e",
		rg_glob = true,
		glob_separator = "%s%-%-",
	},
	lsp = { jump1 = true },
})

-- vim.ui.select (code actions, etc.) through fzf
fzf.register_ui_select()
