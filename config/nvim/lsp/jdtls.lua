-- java-debug + java-test (installed by Mason) are loaded into jdtls as bundles, so
-- debugging (plugins/dap.lua) and test debugging work through the language server.
local share = vim.fn.stdpath("data") .. "/mason/share"

local bundles = {}
local debug_jar = share .. "/java-debug-adapter/com.microsoft.java.debug.plugin.jar"
if vim.uv.fs_stat(debug_jar) then
	table.insert(bundles, debug_jar)
end
for _, jar in ipairs(vim.fn.glob(share .. "/java-test/*.jar", true, true)) do
	local name = vim.fs.basename(jar)
	-- these two are runtime jars, not jdtls plugins
	if name ~= "com.microsoft.java.test.runner-jar-with-dependencies.jar" and name ~= "jacocoagent.jar" then
		table.insert(bundles, jar)
	end
end

return {
	cmd = { "jdtls" },
	root_markers = { "pom.xml", "build.gradle", "mvnw", "gradlew", ".git" },
	filetypes = { "java", "scala" },
	settings = {},
	init_options = { bundles = bundles },
}
