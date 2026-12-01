-- smart-splits: Ctrl-hjkl moves between nvim splits AND tmux panes, Ctrl-Alt-hjkl resizes.
-- It tells tmux when the pane runs nvim (@pane-is-vim, see scripts/setup_tmux.sh).
vim.pack.add({ "https://github.com/mrjones2014/smart-splits.nvim" })

require("smart-splits").setup({
	at_edge = "stop", -- at the outer edge of tmux, do nothing instead of wrapping around
	default_amount = 3,
})
