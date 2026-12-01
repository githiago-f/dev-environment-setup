vim.g.mapleader = " "
vim.g.maplocalleader = " "

vim.keymap.set({ "n", "v" }, "<Space>", "<Nop>", {
	silent = true,
})

require("config.options")
require("config.diagnostics")

require("plugins/image-nvim")
require("plugins/mini")
require("plugins/fzf")
require("plugins/mason")
require("plugins/treesitter")
require("plugins/blink")
require("plugins/conform")
require("plugins/gitsigns")
require("plugins/neogit")
require("plugins/diffview")
require("plugins/plantuml")
require("plugins/neotest")
require("plugins/dap")
require("plugins/splits")
require("plugins/sessions")
require("plugins/overseer")

require("config.keymaps")

vim.lsp.enable({
	"basedpyright",
	"gopls",
	"ts_ls",
	"html",
	"cssls",
	"jsonls",
	"lua_ls",
	"jdtls",
	"metals",
	"zls",
})
