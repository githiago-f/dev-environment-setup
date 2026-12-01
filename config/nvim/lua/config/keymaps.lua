local map = vim.keymap.set

map({ "n", "v" }, "<Space>", "<Nop>", { silent = true })

-- Buffers
map("n", "<leader>bn", "<cmd>bnext<CR>", { desc = "Next buffer" })
map("n", "<leader>bp", "<cmd>bprevious<CR>", { desc = "Previous buffer" })
map("n", "<leader>bd", "<cmd>bdelete<CR>", { desc = "Delete buffer" })
map("n", "<leader>qq", "<cmd>qa<CR>", { desc = "Quit all" })
map("n", "<leader>q", "<cmd>q<CR>", { desc = "Quit" })
map("n", "<leader>wq", "<cmd>wq<CR>", { desc = "Write & quit" })
map("n", "<leader>ww", "<cmd>w<CR>", { desc = "Write" })

-- Windows
map("n", "<leader>sv", "<C-w>v", { desc = "Vertical split" })
map("n", "<leader>sh", "<C-w>s", { desc = "Horizontal split" })
map("n", "<leader>se", "<C-w>=", { desc = "Equalize splits" })
map("n", "<leader>sx", "<cmd>close<CR>", { desc = "Close window" })
-- nvim splits and tmux panes alike (smart-splits); Ctrl-Alt-hjkl resizes
local function ss() return require("smart-splits") end
map({ "n", "t" }, "<C-h>", function() ss().move_cursor_left() end, { desc = "Window/pane left" })
map({ "n", "t" }, "<C-j>", function() ss().move_cursor_down() end, { desc = "Window/pane down" })
map({ "n", "t" }, "<C-k>", function() ss().move_cursor_up() end, { desc = "Window/pane up" })
map({ "n", "t" }, "<C-l>", function() ss().move_cursor_right() end, { desc = "Window/pane right" })
map("n", "<C-M-h>", function() ss().resize_left() end, { desc = "Resize left" })
map("n", "<C-M-j>", function() ss().resize_down() end, { desc = "Resize down" })
map("n", "<C-M-k>", function() ss().resize_up() end, { desc = "Resize up" })
map("n", "<C-M-l>", function() ss().resize_right() end, { desc = "Resize right" })

-- Explorer
local function toggle_files()
  if not MiniFiles.close() then
    MiniFiles.open()
  end
end

map("n", "-", toggle_files, { desc = "Toggle Explorer" })
map("n", "<leader>e", toggle_files, { desc = "Explorer" })
map("n", "<leader>E", function()
  MiniFiles.open(vim.api.nvim_buf_get_name(0))
end, { desc = "Explorer at current file" })

-- Find / grep (fzf-lua) ------------------------------------------------------
local fzf = require("fzf-lua")

map("n", "<leader>ff", fzf.files, { desc = "Files" })
map("n", "<leader>fg", fzf.live_grep, { desc = "Live grep (all files)" })
map("n", "<leader>fG", function()
  fzf.live_grep({ rg_opts = "--column --line-number --no-heading --color=always --smart-case --hidden --no-ignore -e" })
end, { desc = "Live grep (incl. ignored files)" })
map("n", "<leader>fw", fzf.grep_cword, { desc = "Grep word under cursor" })
map("n", "<leader>fW", fzf.grep_cWORD, { desc = "Grep WORD under cursor" })
map("x", "<leader>fg", fzf.grep_visual, { desc = "Grep selection" })
map("x", "<leader>fw", fzf.grep_visual, { desc = "Grep selection" })
map("x", "<leader>*", fzf.grep_visual, { desc = "Grep selection" })
map("n", "<leader>*", fzf.grep_cword, { desc = "Grep word under cursor" })
map("n", "<leader>f/", fzf.blines, { desc = "Lines in buffer" })
map("n", "<leader>f?", fzf.lines, { desc = "Lines in open buffers" })
map("n", "<leader>f.", function()
  fzf.files({ cwd = vim.fn.expand("%:p:h") })
end, { desc = "Files next to current file" })
map("n", "<leader>fb", fzf.buffers, { desc = "Buffers" })
map("n", "<leader>fo", fzf.oldfiles, { desc = "Recent files" })
map("n", "<leader>fr", fzf.resume, { desc = "Resume last picker" })
map("n", "<leader>fh", fzf.helptags, { desc = "Help" })
map("n", "<leader>fk", fzf.keymaps, { desc = "Keymaps" })
map("n", "<leader>fc", fzf.commands, { desc = "Commands" })
map("n", "<leader>f:", fzf.command_history, { desc = "Command history" })
map("n", "<leader>fq", fzf.quickfix, { desc = "Quickfix" })
map("n", "<leader>fd", fzf.diagnostics_workspace, { desc = "Diagnostics (workspace)" })
map("n", "<leader>fs", fzf.lsp_document_symbols, { desc = "Symbols (buffer)" })
map("n", "<leader>fS", fzf.lsp_live_workspace_symbols, { desc = "Symbols (workspace)" })
map("n", "<leader>fm", fzf.marks, { desc = "Marks" })
map("n", '<leader>f"', fzf.registers, { desc = "Registers" })
map("n", "<leader>fC", fzf.git_commits, { desc = "Git commits" })
map("n", "<leader>fB", fzf.git_branches, { desc = "Git branches" })

-- LSP
map("n", "gd", fzf.lsp_definitions, { desc = "Go to definition" })
map("n", "gr", fzf.lsp_references, { desc = "References" })
map("n", "K", vim.lsp.buf.hover, { desc = "Hover" })
map("n", "gi", fzf.lsp_implementations, { desc = "Implementation" })
map("n", "gy", fzf.lsp_typedefs, { desc = "Type definition" })
map("n", "<leader>li", fzf.lsp_incoming_calls, { desc = "Incoming calls" })
map("n", "<leader>lo", fzf.lsp_outgoing_calls, { desc = "Outgoing calls" })
map("n", "<leader>lf", fzf.lsp_finder, { desc = "All LSP locations" })
map("n", "<leader>rn", vim.lsp.buf.rename, { desc = "Rename" })
map({ "n", "v" }, "<leader>ca", vim.lsp.buf.code_action, { desc = "Code action" })

-- Git (Neogit / Diffview / Gitsigns)
map("n", "<leader>gg", "<cmd>Neogit<CR>", { desc = "Neogit status" })
map("n", "<leader>gs", "<cmd>Neogit<CR>", { desc = "Status" })
map("n", "<leader>gc", "<cmd>Neogit commit<CR>", { desc = "Commit" })
map("n", "<leader>ga", function()
  vim.fn.system("git add -A")
  local sb = require("neogit.buffers.status")
  local inst = sb.instance()
  if inst then
    vim.schedule(function()
      inst:dispatch_refresh()
    end)
  else
    vim.cmd("Neogit")
  end
end, { desc = "Stage all" })
map("n", "<leader>gp", "<cmd>Neogit push<CR>", { desc = "Push" })
map("n", "<leader>gl", "<cmd>Neogit pull<CR>", { desc = "Pull" })
map("n", "<leader>gf", "<cmd>Neogit fetch<CR>", { desc = "Fetch" })
map("n", "<leader>gw", "<cmd>Neogit worktree<CR>", { desc = "Worktrees" })
map("n", "<leader>gb", "<cmd>Gitsigns blame<CR>", { desc = "Blame (gitsigns)" })
map("n", "<leader>gh", "<cmd>NeogitLogCurrent<CR>", { desc = "File history (neogit)" })

-- Diffview
map("n", "<leader>gd", "<cmd>DiffviewOpen<CR>", { desc = "Diffview" })
map("n", "<leader>gD", "<cmd>DiffviewClose<CR>", { desc = "Diffview close" })
map("n", "<leader>gH", "<cmd>DiffviewFileHistory %<CR>", { desc = "File history (diffview)" })

-- Gitsigns hunks
local function gitsigns()
  return require("gitsigns")
end

map("n", "]h", function()
  if vim.wo.diff then
    return "]c"
  end
  vim.schedule(function()
    gitsigns().next_hunk()
  end)
  return "<Ignore>"
end, { desc = "Next hunk" })

map("n", "[h", function()
  if vim.wo.diff then
    return "[c"
  end
  vim.schedule(function()
    gitsigns().prev_hunk()
  end)
  return "<Ignore>"
end, { desc = "Previous hunk" })

map({ "n", "v" }, "<leader>hs", function()
  if vim.fn.mode() ~= "n" then
    gitsigns().stage_hunk({ vim.fn.line("'<"), vim.fn.line("'>") })
  else
    gitsigns().stage_hunk()
  end
end, { desc = "Stage hunk" })

map({ "n", "v" }, "<leader>hr", function()
  if vim.fn.mode() ~= "n" then
    gitsigns().reset_hunk({ vim.fn.line("'<"), vim.fn.line("'>") })
  else
    gitsigns().reset_hunk()
  end
end, { desc = "Reset hunk" })

map("n", "<leader>hu", gitsigns().undo_stage_hunk, { desc = "Undo stage hunk" })
map("n", "<leader>hS", gitsigns().stage_buffer, { desc = "Stage buffer" })
map("n", "<leader>hR", gitsigns().reset_buffer, { desc = "Reset buffer" })
map("n", "<leader>hp", gitsigns().preview_hunk, { desc = "Preview hunk" })
map("n", "<leader>hb", function()
  gitsigns().toggle_current_line_blame()
end, { desc = "Toggle line blame" })
map("n", "<leader>hd", gitsigns().diffthis, { desc = "Diff this" })
map("n", "<leader>hD", function()
  gitsigns().diffthis("HEAD")
end, { desc = "Diff vs HEAD" })
map("n", "<leader>hv", function()
  gitsigns().toggle_deleted()
end, { desc = "Toggle deleted lines" })

-- Formatting
map({ "n", "v" }, "<leader>F", function()
  require("conform").format({ lsp_format = "fallback" })
end, { desc = "Format" })

-- Diagnostics
map("n", "]d", vim.diagnostic.goto_next, { desc = "Next diagnostic" })
map("n", "[d", vim.diagnostic.goto_prev, { desc = "Previous diagnostic" })
map("n", "<leader>df", vim.diagnostic.open_float, { desc = "Float diagnostic" })

-- Terminal
map("n", "<leader>tt", "<cmd>term<CR>", { desc = "Terminal" })
map("t", "<Esc>", "<C-\\><C-n>", { desc = "Exit terminal mode" })

-- Tests (neotest) — results appear as signs in the gutter ---------------------
local function nt() return require("neotest") end
map("n", "<leader>Tn", function() nt().run.run() end, { desc = "Run nearest test" })
map("n", "<leader>Tf", function() nt().run.run(vim.fn.expand("%")) end, { desc = "Run file" })
map("n", "<leader>Ta", function() nt().run.run(vim.uv.cwd()) end, { desc = "Run all (project)" })
map("n", "<leader>Tl", function() nt().run.run_last() end, { desc = "Run last" })
map("n", "<leader>Tx", function() nt().run.stop() end, { desc = "Stop" })
map("n", "<leader>Tw", function() nt().watch.toggle(vim.fn.expand("%")) end, { desc = "Watch file" })
map("n", "<leader>Ts", function() nt().summary.toggle() end, { desc = "Summary tree" })
map("n", "<leader>To", function() nt().output.open({ enter = true, auto_close = true }) end, { desc = "Output of nearest" })
map("n", "<leader>TO", function() nt().output_panel.toggle() end, { desc = "Output panel" })
map("n", "]t", function() nt().jump.next({ status = "failed" }) end, { desc = "Next failed test" })
map("n", "[t", function() nt().jump.prev({ status = "failed" }) end, { desc = "Previous failed test" })

map("n", "<leader>Td", function() nt().run.run({ strategy = "dap" }) end, { desc = "Debug nearest test" })

-- Debug (nvim-dap) — breakpoints and the current line show in the gutter -------
local function dap() return require("dap") end
map("n", "<F5>", function() dap().continue() end, { desc = "Debug: start / continue" })
map("n", "<F10>", function() dap().step_over() end, { desc = "Debug: step over" })
map("n", "<F11>", function() dap().step_into() end, { desc = "Debug: step into" })
map("n", "<S-F11>", function() dap().step_out() end, { desc = "Debug: step out" })
map("n", "<leader>Dc", function() dap().continue() end, { desc = "Start / continue" })
map("n", "<leader>Db", function() dap().toggle_breakpoint() end, { desc = "Toggle breakpoint" })
map("n", "<leader>DB", function()
  dap().set_breakpoint(vim.fn.input("Condition: "))
end, { desc = "Conditional breakpoint" })
map("n", "<leader>Dp", function()
  dap().set_breakpoint(nil, nil, vim.fn.input("Log message ({expr} interpolated): "))
end, { desc = "Log point" })
map("n", "<leader>DC", function() dap().run_to_cursor() end, { desc = "Run to cursor" })
map("n", "<leader>Do", function() dap().step_over() end, { desc = "Step over" })
map("n", "<leader>Di", function() dap().step_into() end, { desc = "Step into" })
map("n", "<leader>DO", function() dap().step_out() end, { desc = "Step out" })
map("n", "<leader>Dl", function() dap().run_last() end, { desc = "Run last" })
map("n", "<leader>Dr", function() dap().repl.toggle() end, { desc = "REPL" })
map("n", "<leader>Dt", function() dap().terminate() end, { desc = "Terminate" })
map("n", "<leader>Du", function() require("dapui").toggle() end, { desc = "Toggle UI" })
map({ "n", "x" }, "<leader>De", function() require("dapui").eval() end, { desc = "Evaluate expression" })
map("n", "<leader>DX", function() dap().clear_breakpoints() end, { desc = "Clear breakpoints" })
map("n", "<leader>Df", function() require("fzf-lua").dap_breakpoints() end, { desc = "List breakpoints" })

-- Tasks (overseer) — background build / run / watch, counts in the statusline -----
map("n", "<leader>or", "<cmd>OverseerRun<CR>", { desc = "Run task (detected templates)" })
map("n", "<leader>os", "<cmd>OverseerShell<CR>", { desc = "Run shell command as task" })
map("n", "<leader>ot", "<cmd>OverseerToggle<CR>", { desc = "Task list" })
map("n", "<leader>oa", "<cmd>OverseerTaskAction<CR>", { desc = "Task action (restart, stop, watch...)" })
map("n", "<leader>ol", function()
  local overseer = require("overseer")
  local last
  for _, task in ipairs(overseer.list_tasks()) do
    if not last or task.id > last.id then last = task end
  end
  if last then
    overseer.run_action(last, "restart")
  else
    vim.notify("No task has run yet")
  end
end, { desc = "Restart last task" })

-- Cheat sheet: every nvim + tmux key in the browser (my-scripts/keys)
map("n", "<leader>?", function()
  vim.fn.jobstart({ "keys" }, { detach = true })
  vim.notify("Opening the key cheat sheet in the browser…")
end, { desc = "Keybindings cheat sheet (browser)" })

-- Scripts (my-scripts from the setup repo) -----------------------------------
local function float_term(cmd)
  local buf = vim.api.nvim_create_buf(false, true)
  local w = math.floor(vim.o.columns * 0.85)
  local h = math.floor(vim.o.lines * 0.8)
  vim.api.nvim_open_win(buf, true, {
    relative = "editor", width = w, height = h,
    row = math.floor((vim.o.lines - h) / 2), col = math.floor((vim.o.columns - w) / 2),
    border = "rounded", title = " " .. cmd .. " ", title_pos = "center",
  })
  vim.fn.jobstart(cmd, { term = true, cwd = vim.uv.cwd() })
  vim.cmd.startinsert()
end

-- op: same project / worktree / ~/.config list as the shell `op`, then :tcd into it
map("n", "<leader>xo", function()
  fzf.fzf_exec("op --list", {
    prompt = "project> ",
    preview = "git -C {} log --oneline --decorate -12 2>/dev/null || ls -la {}",
    actions = {
      ["default"] = function(sel)
        if not sel or not sel[1] then return end
        vim.cmd.tcd(vim.fn.fnameescape(sel[1]))
        vim.notify("cwd: " .. sel[1])
        fzf.files()
      end,
    },
  })
end, { desc = "Open project / worktree (op)" })
map("n", "<leader>xp", function() float_term("pm") end, { desc = "Run package.json script (pm)" })
map("n", "<leader>xc", function() float_term("cht") end, { desc = "Cheat sheet (cht)" })
map("n", "<leader>xm", function() float_term("frk") end, { desc = "Maven phase (frk)" })
map("n", "<leader>xg", function() float_term("lazygit") end, { desc = "lazygit" })
