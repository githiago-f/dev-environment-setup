-- Debugging: nvim-dap + dap-ui + inline variable values.
-- Adapters are installed by Mason (plugins/mason.lua): delve, debugpy, js-debug-adapter,
-- java-debug-adapter + java-test (loaded into jdtls, see lsp/jdtls.lua), codelldb.
vim.pack.add({
	"https://github.com/nvim-neotest/nvim-nio",
	"https://github.com/mfussenegger/nvim-dap",
	"https://github.com/rcarriga/nvim-dap-ui",
	"https://github.com/theHamsta/nvim-dap-virtual-text",
	"https://github.com/leoluz/nvim-dap-go",
	"https://github.com/mfussenegger/nvim-dap-python",
	"https://github.com/mfussenegger/nvim-jdtls",
})

local dap = require("dap")
local dapui = require("dapui")
local mason = vim.fn.stdpath("data") .. "/mason"

-- gutter signs
for name, sign in pairs({
	DapBreakpoint = { "●", "DiagnosticError" },
	DapBreakpointCondition = { "◆", "DiagnosticWarn" },
	DapLogPoint = { "◉", "DiagnosticInfo" },
	DapBreakpointRejected = { "○", "DiagnosticHint" },
	DapStopped = { "▶", "DiagnosticOk" },
}) do
	vim.fn.sign_define(name, { text = sign[1], texthl = sign[2], linehl = name == "DapStopped" and "Visual" or "", numhl = "" })
end

dapui.setup({ floating = { border = "rounded" } })
require("nvim-dap-virtual-text").setup({ commented = true })

-- open the UI when a session starts, close it when the program ends
dap.listeners.after.event_initialized.dapui = function() dapui.open() end
dap.listeners.before.event_terminated.dapui = function() dapui.close() end
dap.listeners.before.event_exited.dapui = function() dapui.close() end

-- Go (delve): debug package / file / test under cursor
require("dap-go").setup({ delve = { path = mason .. "/bin/dlv" } })

-- Python (debugpy from Mason's own venv; the debuggee uses the project's python / venv)
require("dap-python").setup(mason .. "/packages/debugpy/venv/bin/python")
require("dap-python").test_runner = "pytest"

-- JavaScript / TypeScript (vscode-js-debug)
for _, adapter in ipairs({ "pwa-node", "node" }) do
	dap.adapters[adapter] = {
		type = "server",
		host = "localhost",
		port = "${port}",
		executable = { command = mason .. "/bin/js-debug-adapter", args = { "${port}" } },
	}
end
for _, ft in ipairs({ "javascript", "typescript", "javascriptreact", "typescriptreact" }) do
	dap.configurations[ft] = {
		{ type = "pwa-node", request = "launch", name = "Launch current file", program = "${file}", cwd = "${workspaceFolder}", sourceMaps = true },
		{ type = "pwa-node", request = "attach", name = "Attach to process (--inspect)", processId = require("dap.utils").pick_process, cwd = "${workspaceFolder}", sourceMaps = true },
		{
			type = "pwa-node", request = "launch", name = "Run npm script",
			runtimeExecutable = "npm",
			runtimeArgs = function() return { "run", vim.fn.input("npm run ") } end,
			cwd = "${workspaceFolder}", console = "integratedTerminal",
		},
	}
end

-- Zig / C / C++ / Rust (codelldb)
dap.adapters.codelldb = {
	type = "server",
	port = "${port}",
	executable = { command = mason .. "/bin/codelldb", args = { "--port", "${port}" } },
}
local function pick_binary()
	local default = vim.fn.getcwd() .. "/zig-out/bin/"
	return vim.fn.input("Program: ", default, "file")
end
for _, ft in ipairs({ "zig", "c", "cpp", "rust" }) do
	dap.configurations[ft] = {
		{ type = "codelldb", request = "launch", name = "Launch binary", program = pick_binary, cwd = "${workspaceFolder}", stopOnEntry = false },
	}
end

-- Java: jdtls (started by vim.lsp) runs the java-debug bundle; nvim-jdtls wires it to dap
vim.api.nvim_create_autocmd("LspAttach", {
	group = vim.api.nvim_create_augroup("JdtlsDap", { clear = true }),
	callback = function(args)
		local client = vim.lsp.get_client_by_id(args.data.client_id)
		if not client or client.name ~= "jdtls" then return end
		local ok, jdtls = pcall(require, "jdtls")
		if not ok then return end
		jdtls.setup_dap({ hotcodereplace = "auto" })
		-- main classes become "Launch" configurations once the project is imported
		pcall(function() require("jdtls.dap").setup_dap_main_class_configs() end)
	end,
})
