-- neotest: run tests from the editor; results show as signs in the gutter next to each
-- test (passed / failed / running / skipped), failures also as diagnostics on the line.
vim.pack.add({
	"https://github.com/nvim-neotest/nvim-nio",
	"https://github.com/nvim-lua/plenary.nvim",
	"https://github.com/antoinemadec/FixCursorHold.nvim",
	{ src = "https://github.com/nvim-neotest/neotest", version = vim.version.range("5") },
	-- adapters
	"https://github.com/fredrikaverpil/neotest-golang",
	"https://github.com/nvim-neotest/neotest-jest",
	"https://github.com/marilari88/neotest-vitest",
	"https://github.com/nvim-neotest/neotest-python",
	"https://github.com/lawrence-laz/neotest-zig",
	"https://github.com/stevanmilic/neotest-scala",
	"https://github.com/mfussenegger/nvim-dap", -- neotest-java dependency
	"https://github.com/mfussenegger/nvim-jdtls", -- neotest-java dependency
	"https://github.com/rcasia/neotest-java",
})

-- an adapter that fails to load (missing tool, API change) must not break the editor
local function adapter(name, opts)
	local ok, mod = pcall(require, name)
	if not ok then
		vim.notify("neotest: adapter " .. name .. " not loaded: " .. tostring(mod), vim.log.levels.WARN)
		return nil
	end
	if opts ~= nil and type(mod) == "table" and getmetatable(mod) and getmetatable(mod).__call then
		return mod(opts)
	end
	return mod
end

local adapters = {}
for _, a in ipairs({
	{ "neotest-golang", { runner = vim.fn.executable("gotestsum") == 1 and "gotestsum" or "go" } },
	{ "neotest-jest" },
	{ "neotest-vitest" },
	{ "neotest-python" },
	{ "neotest-zig" },
	{ "neotest-scala" },
	{ "neotest-java" },
}) do
	local loaded = adapter(a[1], a[2])
	if loaded then table.insert(adapters, loaded) end
end

require("neotest").setup({
	adapters = adapters,
	status = { enabled = true, signs = true, virtual_text = false },
	icons = {
		passed = "",
		failed = "",
		running = "",
		skipped = "",
		unknown = "",
		watching = "",
	},
	diagnostic = { enabled = true, severity = vim.diagnostic.severity.ERROR },
	output = { open_on_run = false },
	quickfix = { enabled = true, open = false },
	floating = { border = "rounded" },
	summary = { animated = true },
})
