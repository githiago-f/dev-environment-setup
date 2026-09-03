vim.pack.add({
  {
    src = "https://github.com/sindrets/diffview.nvim",
  },
  {
    src = "https://github.com/nvim-tree/nvim-web-devicons",
  },
})

require("diffview").setup({
  enhanced_diff_hl = true,
  show_help_hints = false,
  signs = {
    fold_closed = "",
    fold_open = "",
    done = "✓",
  },
  view = {
    merge_tool = {
      layout = "diff3_mixed",
    },
  },
  file_panel = {
    listing_style = "tree",
    win_config = {
      position = "left",
      width = 35,
    },
  },
})
