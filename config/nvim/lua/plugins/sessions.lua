-- Per-directory sessions (mini.sessions), kept in stdpath("state")/sessions, not in the repo.
-- `nvim` with no file arguments reopens the last session of the current directory; leaving
-- nvim saves it. With tmux-resurrect restarting nvim in each pane, a reboot brings back
-- the same files and splits. Disable for one start with: NVIM_NO_SESSION=1 nvim
local MiniSessions = require("mini.sessions")
local dir = vim.fn.stdpath("state") .. "/sessions"
vim.fn.mkdir(dir, "p")

vim.opt.sessionoptions = { "buffers", "curdir", "folds", "tabpages", "winsize" }
MiniSessions.setup({ autoread = false, autowrite = false, directory = dir, file = "", verbose = { read = false, write = false } })

local M = {}

function M.name(cwd)
	return ((cwd or vim.fn.getcwd()):gsub("[/\\:]", "%%")) .. ".vim"
end

-- windows that must not end up in a session (they come back as empty buffers)
local function close_tool_windows()
	pcall(function() require("dapui").close() end)
	pcall(function() require("neotest").summary.close() end)
	pcall(function() require("neotest").output_panel.close() end)
	pcall(function() MiniFiles.close() end)
	for _, win in ipairs(vim.api.nvim_list_wins()) do
		local buf = vim.api.nvim_win_get_buf(win)
		local cfg = vim.api.nvim_win_get_config(win)
		if cfg.relative ~= "" or vim.bo[buf].buftype ~= "" then
			pcall(vim.api.nvim_win_close, win, true)
		end
	end
end

local function has_real_buffers()
	for _, buf in ipairs(vim.api.nvim_list_bufs()) do
		if vim.bo[buf].buflisted and vim.bo[buf].buftype == "" and vim.api.nvim_buf_get_name(buf) ~= "" then
			return true
		end
	end
	return false
end

function M.save()
	close_tool_windows()
	if has_real_buffers() then
		MiniSessions.write(M.name(), { force = true })
	end
end

local group = vim.api.nvim_create_augroup("DirSessions", { clear = true })

vim.api.nvim_create_autocmd("VimEnter", {
	group = group,
	nested = true, -- so restored buffers get their FileType / LSP / treesitter
	callback = function()
		if vim.fn.argc() > 0 or vim.env.NVIM_NO_SESSION or vim.g.started_with_stdin then return end
		if vim.fn.filereadable(dir .. "/" .. M.name()) == 1 then
			pcall(MiniSessions.read, M.name(), { force = true })
		end
	end,
})
vim.api.nvim_create_autocmd("StdinReadPre", { group = group, callback = function() vim.g.started_with_stdin = true end })
vim.api.nvim_create_autocmd("VimLeavePre", {
	group = group,
	callback = function()
		-- only for sessions this module manages: no-arg starts in a directory
		if vim.fn.argc() == 0 and not vim.env.NVIM_NO_SESSION and not vim.g.started_with_stdin then
			M.save()
		end
	end,
})

vim.keymap.set("n", "<leader>Ss", function() MiniSessions.select("read") end, { desc = "Pick a session" })
vim.keymap.set("n", "<leader>Sw", M.save, { desc = "Save session for this directory" })
vim.keymap.set("n", "<leader>Sd", function()
	pcall(MiniSessions.delete, M.name(), { force = true })
	vim.notify("Session for " .. vim.fn.getcwd() .. " deleted")
end, { desc = "Delete this directory's session" })

return M
