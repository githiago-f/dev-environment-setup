vim.pack.add({
	{
		src = "https://github.com/nvim-mini/mini.nvim",
		version = "stable",
	},
})

require("mini.pick").setup()
require("mini.icons").setup()
require("mini.ai").setup()
require("mini.pick").setup()
require("mini.basics").setup()
require("mini.statusline").setup()
require("mini.comment").setup()
require("mini.pairs").setup()
require("mini.surround").setup()
require("mini.files").setup()

require("mini.clue").setup({
	triggers = {
		{ mode = "n", keys = "<Leader>" },
		{ mode = "x", keys = "<Leader>" },
		{ mode = "n", keys = "<Leader>g" },
		{ mode = "x", keys = "<Leader>g" },
	},

	clues = {
		require("mini.clue").gen_clues.builtin_completion(),
		require("mini.clue").gen_clues.g(),
		require("mini.clue").gen_clues.marks(),
		require("mini.clue").gen_clues.registers(),
		require("mini.clue").gen_clues.windows(),
		require("mini.clue").gen_clues.z(),

		-- Leader groups
		{ mode = "n", keys = "<Leader>b", desc = "+Buffers" },
		{ mode = "n", keys = "<Leader>f", desc = "+Find" },
		{ mode = "n", keys = "<Leader>g", desc = "+Git" },
		{ mode = "n", keys = "<Leader>h", desc = "+Git hunk" },
		{ mode = "n", keys = "<Leader>d", desc = "+Diagnostics" },
		{ mode = "n", keys = "<Leader>p", desc = "+PlantUML" },
		{ mode = "n", keys = "<Leader>s", desc = "+Windows" },
		{ mode = "n", keys = "<Leader>t", desc = "+Terminal" },
		{ mode = { "n", "v" }, keys = "<Leader>F", desc = "Format" },
		{ mode = { "n", "v" }, keys = "<Leader>c", desc = "+Code action" },

		-- Git (Neogit / Diffview / Gitsigns)
		{ mode = "n", keys = "<Leader>gg", desc = "Neogit status" },
		{ mode = "n", keys = "<Leader>gs", desc = "Status" },
		{ mode = "n", keys = "<Leader>gc", desc = "Commit" },
		{ mode = "n", keys = "<Leader>ga", desc = "Stage all" },
		{ mode = "n", keys = "<Leader>gp", desc = "Push" },
		{ mode = "n", keys = "<Leader>gl", desc = "Pull" },
		{ mode = "n", keys = "<Leader>gf", desc = "Fetch" },
		{ mode = "n", keys = "<Leader>gw", desc = "Worktrees" },
		{ mode = "n", keys = "<Leader>gb", desc = "Blame" },
		{ mode = "n", keys = "<Leader>gh", desc = "File history (neogit)" },
		{ mode = "n", keys = "<Leader>gd", desc = "Diffview open" },
		{ mode = "n", keys = "<Leader>gD", desc = "Diffview close" },
		{ mode = "n", keys = "<Leader>gH", desc = "File history (diffview)" },

		-- Gitsigns hunks
		{ mode = { "n", "v" }, keys = "<Leader>hs", desc = "Stage hunk" },
		{ mode = { "n", "v" }, keys = "<Leader>hr", desc = "Reset hunk" },
		{ mode = "n", keys = "<Leader>hu", desc = "Undo stage hunk" },
		{ mode = "n", keys = "<Leader>hS", desc = "Stage buffer" },
		{ mode = "n", keys = "<Leader>hR", desc = "Reset buffer" },
		{ mode = "n", keys = "<Leader>hp", desc = "Preview hunk" },
		{ mode = "n", keys = "<Leader>hb", desc = "Toggle line blame" },
		{ mode = "n", keys = "<Leader>hd", desc = "Diff this" },
		{ mode = "n", keys = "<Leader>hD", desc = "Diff vs HEAD" },
		{ mode = "n", keys = "<Leader>hv", desc = "Toggle deleted lines" },
	},

	window = {
		delay = 300,
	},
})

require("mini.tabline").setup({
	show_icons = true,
	tabpage_section = "left",
})

vim.keymap.set("n", "<leader>ff", "<cmd>Pick files<cr>")
vim.keymap.set("n", "<leader>fg", "<cmd>Pick grep_live<cr>")
vim.keymap.set("n", "<leader>fb", "<cmd>Pick buffers<cr>")
vim.keymap.set("n", "<leader>fh", "<cmd>Pick help<cr>")
