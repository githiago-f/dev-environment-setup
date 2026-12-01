-- nvim-treesitter `main` branch (the maintained rewrite for nvim 0.12+/nightly):
-- it only installs parsers; highlighting/indent are enabled per filetype below.
-- Needs the `tree-sitter` CLI (tree-sitter-cli in requirements.txt) to build parsers.
vim.pack.add({
  { src = "https://github.com/nvim-treesitter/nvim-treesitter", version = "main" },
})

local ts = require("nvim-treesitter")

local ensure = {
  "go", "gomod", "gosum", "gowork",
  "python",
  "javascript", "typescript", "tsx",
  "html", "css", "json", "yaml", "toml",
  "lua", "zig", "java", "scala", "bash",
  "markdown", "markdown_inline", "vim", "vimdoc",
}
ts.install(ensure)

local available = {}
for _, lang in ipairs(ts.get_available()) do available[lang] = true end

local function enable(buf, lang)
  if not pcall(vim.treesitter.start, buf, lang) then return end
  vim.bo[buf].indentexpr = "v:lua.require'nvim-treesitter'.indentexpr()"
end

vim.api.nvim_create_autocmd("FileType", {
  group = vim.api.nvim_create_augroup("TreesitterSetup", { clear = true }),
  callback = function(args)
    local lang = vim.treesitter.language.get_lang(args.match) or args.match
    if vim.treesitter.language.add(lang) then
      enable(args.buf, lang)
    elseif available[lang] then
      -- auto-install: build the missing parser, then turn it on for this buffer
      ts.install(lang):await(function()
        if vim.api.nvim_buf_is_valid(args.buf) then enable(args.buf, lang) end
      end)
    end
  end,
})
