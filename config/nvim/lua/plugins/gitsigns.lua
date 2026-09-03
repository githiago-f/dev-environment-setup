vim.pack.add({
  {
    src = "https://github.com/lewis6991/gitsigns.nvim",
  },
})

require("gitsigns").setup({
  signs = {
    add = { text = "┃" },
    change = { text = "┃" },
    delete = { text = "▁" },
    topdelete = { text = "▔" },
    changedelete = { text = "~" },
    untracked = { text = "┆" },
  },
  signs_staged = {
    add = { text = "┃" },
    change = { text = "┃" },
    delete = { text = "▁" },
    topdelete = { text = "▔" },
    changedelete = { text = "~" },
  },
  signcolumn = true,
  numhl = false,
  linehl = false,
  word_diff = false,
  watch_gitdir = {
    enable = true,
    interval = 1000,
    follow_files = true,
  },
  auto_attach = true,
  attach_to_untracked = true,
  current_line_blame = true,
  current_line_blame_opts = {
    virt_text = true,
    virt_text_pos = "eol",
    delay = 500,
    ignore_whitespace = false,
  },
  current_line_blame_formatter = "<author>, <author_time:%Y-%m-%d> \u{2022} <summary>",
  max_file_length = 40000,
  update_debounce = 200,
  diff_opts = {
    internal = true,
    algorithm = "histogram",
    linematch = 60,
  },
  preview_config = {
    border = "rounded",
    relative = "cursor",
    row = 0,
    col = 1,
  },
})
