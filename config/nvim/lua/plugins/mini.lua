-- mini.nvim, tracking main (completion is blink.cmp, see plugins/blink.lua)
vim.pack.add({ "https://github.com/nvim-mini/mini.nvim" })

require("mini.icons").setup()
MiniIcons.mock_nvim_web_devicons()
-- also gives UI toggles under `\`: \w wrap, \n numbers, \s spell, \h hlsearch, \d diagnostics...
require("mini.basics").setup({
	options = { extra_ui = true },
	mappings = { windows = true, move_with_alt = true },
})
require("mini.extra").setup()
require("mini.notify").setup()
vim.notify = MiniNotify.make_notify()
-- statusline: the default sections plus background tasks (overseer) and debug state (dap)
local function tasks_section()
	local ok, overseer = pcall(require, "overseer")
	if not ok then return "" end
	local counts = { RUNNING = 0, FAILURE = 0, SUCCESS = 0 }
	for _, task in ipairs(overseer.list_tasks()) do
		if counts[task.status] then counts[task.status] = counts[task.status] + 1 end
	end
	local parts = {}
	if counts.RUNNING > 0 then table.insert(parts, "▶ " .. counts.RUNNING) end
	if counts.FAILURE > 0 then table.insert(parts, "✗ " .. counts.FAILURE) end
	if counts.SUCCESS > 0 then table.insert(parts, "✓ " .. counts.SUCCESS) end
	return table.concat(parts, " ")
end
local function dap_section()
	local ok, dap = pcall(require, "dap")
	if not ok or not dap.session() then return "" end
	return " " .. dap.status()
end
require("mini.statusline").setup({
	content = {
		active = function()
			local sl = MiniStatusline
			local mode, mode_hl = sl.section_mode({ trunc_width = 120 })
			return sl.combine_groups({
				{ hl = mode_hl, strings = { mode } },
				{ hl = "MiniStatuslineDevinfo", strings = {
					sl.section_git({ trunc_width = 40 }),
					sl.section_diff({ trunc_width = 75 }),
					sl.section_diagnostics({ trunc_width = 75 }),
					sl.section_lsp({ trunc_width = 75 }),
				} },
				"%<",
				{ hl = "MiniStatuslineFilename", strings = { sl.section_filename({ trunc_width = 140 }) } },
				"%=",
				{ hl = "MiniStatuslineDevinfo", strings = { dap_section(), tasks_section() } },
				{ hl = "MiniStatuslineFileinfo", strings = { sl.section_fileinfo({ trunc_width = 120 }) } },
				{ hl = mode_hl, strings = { sl.section_searchcount({ trunc_width = 75 }), sl.section_location({ trunc_width = 75 }) } },
			})
		end,
	},
})
require("mini.tabline").setup({ show_icons = true, tabpage_section = "left" })

-- editing
require("mini.ai").setup({
	n_lines = 500,
	custom_textobjects = {
		-- builtin: af/if call, aa/ia argument, aq/iq quote, ab/ib bracket, at/it tag
		g = MiniExtra.gen_ai_spec.buffer(), -- ag/ig whole buffer
		d = MiniExtra.gen_ai_spec.number(), -- ad/id number
	},
})
require("mini.comment").setup()
require("mini.pairs").setup()
require("mini.surround").setup()
require("mini.move").setup() -- <M-hjkl> moves lines (normal) and selections (visual)
require("mini.splitjoin").setup() -- gS toggles one-line <-> multi-line arguments
require("mini.bracketed").setup() -- ]b ]c ]d ]q ]x ... next/prev of everything
require("mini.jump").setup() -- f/F/t/T repeat across lines with the same key
-- <Leader>j: label every word on screen and jump to it (not <CR>: keeps quickfix <CR>)
require("mini.jump2d").setup({ view = { dim = true }, mappings = { start_jumping = "" } })
vim.keymap.set({ "n", "x", "o" }, "<Leader>j", function()
	MiniJump2d.start(MiniJump2d.builtin_opts.word_start)
end, { desc = "Jump to word" })

-- visuals
require("mini.cursorword").setup()
require("mini.indentscope").setup({ symbol = "│" })
require("mini.trailspace").setup()
local hipatterns = require("mini.hipatterns")
hipatterns.setup({
	highlighters = {
		fixme = { pattern = "%f[%w]()FIXME()%f[%W]", group = "MiniHipatternsFixme" },
		hack = { pattern = "%f[%w]()HACK()%f[%W]", group = "MiniHipatternsHack" },
		todo = { pattern = "%f[%w]()TODO()%f[%W]", group = "MiniHipatternsTodo" },
		note = { pattern = "%f[%w]()NOTE()%f[%W]", group = "MiniHipatternsNote" },
		hex_color = hipatterns.gen_highlighter.hex_color(),
	},
})

-- files: `-` / <leader>e; inside: l/<CR> open, h up, g. toggle dotfiles, = save edits
require("mini.files").setup({
	windows = { preview = true, width_preview = 60 },
	options = { use_as_default_explorer = true },
})
vim.api.nvim_create_autocmd("User", {
	pattern = "MiniFilesBufferCreate",
	callback = function(args)
		local show_dotfiles = true
		vim.keymap.set("n", "g.", function()
			show_dotfiles = not show_dotfiles
			MiniFiles.refresh({
				content = {
					filter = show_dotfiles and function() return true end
						or function(fs) return not vim.startswith(fs.name, ".") end,
				},
			})
		end, { buffer = args.data.buf_id, desc = "Toggle dotfiles" })
		vim.keymap.set("n", "<CR>", function() MiniFiles.go_in({ close_on_file = true }) end,
			{ buffer = args.data.buf_id, desc = "Open" })
	end,
})

-- which-key style popup for every prefix
local miniclue = require("mini.clue")
miniclue.setup({
	triggers = {
		{ mode = "n", keys = "<Leader>" },
		{ mode = "x", keys = "<Leader>" },
		{ mode = "n", keys = "[" },
		{ mode = "n", keys = "]" },
		{ mode = "i", keys = "<C-x>" },
		{ mode = "n", keys = "g" },
		{ mode = "x", keys = "g" },
		{ mode = "n", keys = "'" },
		{ mode = "n", keys = "`" },
		{ mode = "x", keys = "'" },
		{ mode = "x", keys = "`" },
		{ mode = "n", keys = '"' },
		{ mode = "x", keys = '"' },
		{ mode = "i", keys = "<C-r>" },
		{ mode = "c", keys = "<C-r>" },
		{ mode = "n", keys = "<C-w>" },
		{ mode = "n", keys = "z" },
		{ mode = "x", keys = "z" },
		{ mode = "n", keys = "s" }, -- mini.surround
		{ mode = "x", keys = "s" },
		{ mode = "n", keys = "\\" }, -- mini.basics toggles
	},

	clues = {
		miniclue.gen_clues.square_brackets(),
		miniclue.gen_clues.builtin_completion(),
		miniclue.gen_clues.g(),
		miniclue.gen_clues.marks(),
		miniclue.gen_clues.registers(),
		miniclue.gen_clues.windows({ submode_resize = true, submode_move = true }),
		miniclue.gen_clues.z(),

		-- Leader groups (descriptions of the maps themselves come from their `desc`)
		{ mode = "n", keys = "<Leader>b", desc = "+Buffers" },
		{ mode = { "n", "x" }, keys = "<Leader>f", desc = "+Find / grep" },
		{ mode = "n", keys = "<Leader>g", desc = "+Git" },
		{ mode = { "n", "x" }, keys = "<Leader>h", desc = "+Git hunk" },
		{ mode = "n", keys = "<Leader>d", desc = "+Diagnostics" },
		{ mode = "n", keys = "<Leader>l", desc = "+LSP" },
		{ mode = "n", keys = "<Leader>p", desc = "+PlantUML" },
		{ mode = "n", keys = "<Leader>s", desc = "+Windows" },
		{ mode = "n", keys = "<Leader>t", desc = "+Terminal" },
		{ mode = "n", keys = "<Leader>T", desc = "+Tests" },
		{ mode = { "n", "x" }, keys = "<Leader>D", desc = "+Debug" },
		{ mode = "n", keys = "<Leader>x", desc = "+Scripts" },
		{ mode = "n", keys = "<Leader>o", desc = "+Tasks" },
		{ mode = "n", keys = "<Leader>S", desc = "+Sessions" },
		{ mode = { "n", "x" }, keys = "<Leader>c", desc = "+Code" },
	},

	window = { delay = 200, config = { width = "auto" } },
})
