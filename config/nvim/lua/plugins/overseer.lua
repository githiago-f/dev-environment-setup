-- overseer: run build / test / dev-server / watch tasks in the background.
-- Templates are detected from the project (make, npm scripts, go, cargo, just, tasks.json...).
-- Running / failed / finished counts show in the statusline (plugins/mini.lua).
vim.pack.add({ "https://github.com/stevearc/overseer.nvim" })

require("overseer").setup({})

-- keep the statusline task counts live: repaint once a second, only while something runs
local timer = vim.uv.new_timer()
timer:start(1000, 1000, vim.schedule_wrap(function()
	for _, task in ipairs(require("overseer").list_tasks()) do
		if task.status == "RUNNING" then
			vim.cmd.redrawstatus()
			return
		end
	end
end))
