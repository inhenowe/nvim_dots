-- =====================================================================
-- nvim-jdtls — LSP dedicado para Java / Spring Boot
-- Gestiona jdtls de forma independiente a lspconfig
-- =====================================================================

local function get_jdtls()
	-- Ruta donde Mason instala jdtls
	local mason_registry = require("mason-registry")
	local ok, pkg = pcall(function()
		return mason_registry.get_package("jdtls")
	end)
	if not ok or not pkg:is_installed() then
		vim.notify(
			"[java] jdtls no está instalado. Ejecuta :MasonInstall jdtls",
			vim.log.levels.WARN
		)
		return nil
	end
	return pkg:get_install_path()
end

local function get_lombok_path(jdtls_path)
	-- Busca lombok dentro de la instalación de Mason si existe
	local lombok = jdtls_path .. "/lombok.jar"
	if vim.fn.filereadable(lombok) == 1 then
		return lombok
	end
	return nil
end

local function setup_jdtls()
	local jdtls_path = get_jdtls()
	if not jdtls_path then return end

	local jdtls = require("jdtls")

	-- ──────────────────────────────────────────────────────────────────
	-- Rutas del binario y plugins de jdtls
	-- ──────────────────────────────────────────────────────────────────
	local launcher = vim.fn.glob(jdtls_path .. "/plugins/org.eclipse.equinox.launcher_*.jar")
	local config_dir = jdtls_path .. "/config_linux"

	-- Workspace aislado por proyecto (evita conflictos entre proyectos)
	local project_name = vim.fn.fnamemodify(vim.fn.getcwd(), ":p:h:t")
	local workspace_dir = vim.fn.stdpath("data") .. "/jdtls-workspaces/" .. project_name

	-- ──────────────────────────────────────────────────────────────────
	-- Argumentos de la JVM
	-- ──────────────────────────────────────────────────────────────────
	local jvm_args = {
		"-Declipse.application=org.eclipse.jdt.ls.core.id1",
		"-Dosgi.bundles.defaultStartLevel=4",
		"-Declipse.product=org.eclipse.jdt.ls.core.product",
		"-Dlog.level=ALL",
		"-noverify",
		"-Xmx1G",
		"--add-modules=ALL-SYSTEM",
		"--add-opens", "java.base/java.util=ALL-UNNAMED",
		"--add-opens", "java.base/java.lang=ALL-UNNAMED",
	}

	-- Lombok: si existe el jar, lo añade como agente Java
	local lombok_path = get_lombok_path(jdtls_path)
	if lombok_path then
		table.insert(jvm_args, "-javaagent:" .. lombok_path)
		table.insert(jvm_args, "-Xbootclasspath/a:" .. lombok_path)
	end

	-- ──────────────────────────────────────────────────────────────────
	-- Capabilities (heredadas del setup de cmp-nvim-lsp)
	-- ──────────────────────────────────────────────────────────────────
	local ok_cmp, cmp_nvim_lsp = pcall(require, "cmp_nvim_lsp")
	local capabilities = ok_cmp
		and cmp_nvim_lsp.default_capabilities()
		or vim.lsp.protocol.make_client_capabilities()

	-- ──────────────────────────────────────────────────────────────────
	-- Config principal de jdtls
	-- ──────────────────────────────────────────────────────────────────
	-- Construir cmd por separado (table.unpack no funciona inline en LuaJIT)
	local cmd = { "java" }
	vim.list_extend(cmd, jvm_args)
	vim.list_extend(cmd, { "-jar", launcher, "-configuration", config_dir, "-data", workspace_dir })

	local config = {
		cmd = cmd,

		-- Detección del root: funciona con Maven y Gradle
		root_dir = require("jdtls.setup").find_root({
			"pom.xml",
			"build.gradle",
			"build.gradle.kts",
			"settings.gradle",
			"settings.gradle.kts",
			".git",
		}),

		capabilities = capabilities,

		-- ──────────────────────────────────────────────────────────────
		-- Settings de jdtls (intelisense, imports, Spring Boot, etc.)
		-- ──────────────────────────────────────────────────────────────
		settings = {
			java = {
				-- Imports: organizar automáticamente y excluir paquetes de test
				imports = {
					gradle = { enabled = true },
					maven = { enabled = true },
				},
				-- Completado de código
				completion = {
					enabled = true,
					importOrder = {
						"java",
						"javax",
						"jakarta",
						"org",
						"com",
					},
					favoriteStaticMembers = {
						"org.junit.Assert.*",
						"org.junit.Assume.*",
						"org.junit.jupiter.api.Assertions.*",
						"org.mockito.Mockito.*",
						"org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*",
						"org.springframework.test.web.servlet.result.MockMvcResultMatchers.*",
					},
					filteredTypes = {
						"com.sun.*",
						"io.micrometer.shaded.*",
						"java.awt.*",
						"jdk.*",
						"sun.*",
					},
				},
				-- Formato de código
				format = {
					enabled = true,
					settings = {
						url = "https://raw.githubusercontent.com/google/styleguide/gh-pages/eclipse-java-google-style.xml",
						profile = "GoogleStyle",
					},
				},
				-- Validaciones y diagnósticos
				saveActions = {
					organizeImports = true,  -- imports automáticos al guardar
				},
				eclipse = {
					downloadSources = true,
				},
				maven = {
					downloadSources = true,
					updateSnapshots = true,
				},
				-- Referencias de implementaciones y anotaciones de Spring
				inlayHints = {
					parameterNames = { enabled = "all" },
				},
				signatureHelp = { enabled = true },
				extendedClientCapabilities = jdtls.extendedClientCapabilities,
				sources = {
					organizeImports = {
						starThreshold = 9999,
						staticStarThreshold = 9999,
					},
				},
				codeGeneration = {
					toString = {
						template = "${object.className}{${member.name()}=${member.value}, ${otherMembers}}",
					},
					useBlocks = true,
				},
			},
		},

		-- ──────────────────────────────────────────────────────────────
		-- Keymaps y acciones específicas de Java
		-- ──────────────────────────────────────────────────────────────
		on_attach = function(client, bufnr)
			-- Keymaps base (igual que el resto de LSPs)
			local opts = { buffer = bufnr, silent = true }
			vim.keymap.set("n", "gd",        vim.lsp.buf.definition,   vim.tbl_extend("force", opts, { desc = "Ir a definición" }))
			vim.keymap.set("n", "gr",        vim.lsp.buf.references,    vim.tbl_extend("force", opts, { desc = "Referencias" }))
			vim.keymap.set("n", "K",         vim.lsp.buf.hover,         vim.tbl_extend("force", opts, { desc = "Hover" }))
			vim.keymap.set("n", "<leader>rn", vim.lsp.buf.rename,       vim.tbl_extend("force", opts, { desc = "Renombrar" }))
			vim.keymap.set("n", "<leader>ca", vim.lsp.buf.code_action,  vim.tbl_extend("force", opts, { desc = "Code actions" }))
			vim.keymap.set("n", "[d", function() vim.diagnostic.jump({ count = -1 }) end, vim.tbl_extend("force", opts, { desc = "Diagnóstico anterior" }))
			vim.keymap.set("n", "]d", function() vim.diagnostic.jump({ count =  1 }) end, vim.tbl_extend("force", opts, { desc = "Diagnóstico siguiente" }))

			-- Keymaps específicos de Java
			vim.keymap.set("n", "<leader>ji", jdtls.organize_imports,         vim.tbl_extend("force", opts, { desc = "Java: organizar imports" }))
			vim.keymap.set("n", "<leader>jv", jdtls.extract_variable,         vim.tbl_extend("force", opts, { desc = "Java: extraer variable" }))
			vim.keymap.set("v", "<leader>jv", function() jdtls.extract_variable(true) end, vim.tbl_extend("force", opts, { desc = "Java: extraer variable (sel.)" }))
			vim.keymap.set("n", "<leader>jc", jdtls.extract_constant,         vim.tbl_extend("force", opts, { desc = "Java: extraer constante" }))
			vim.keymap.set("v", "<leader>jm", function() jdtls.extract_method(true) end,   vim.tbl_extend("force", opts, { desc = "Java: extraer método" }))
			vim.keymap.set("n", "<leader>jt", jdtls.test_nearest_method,      vim.tbl_extend("force", opts, { desc = "Java: test método cercano" }))
			vim.keymap.set("n", "<leader>jT", jdtls.test_class,               vim.tbl_extend("force", opts, { desc = "Java: test clase completa" }))

			vim.notify("[java] jdtls conectado → " .. project_name, vim.log.levels.INFO)
		end,
	}

	-- Arranca (o reinicia) jdtls para este buffer
	jdtls.start_or_attach(config)
end

-- ─────────────────────────────────────────────────────────────────────
-- Autocommand: lanza jdtls solo en buffers Java
-- ─────────────────────────────────────────────────────────────────────
vim.api.nvim_create_autocmd("FileType", {
	pattern = "java",
	callback = setup_jdtls,
	desc = "Iniciar nvim-jdtls para archivos Java",
})
