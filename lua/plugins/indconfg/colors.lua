
require("onedarkpro").setup({
	variant = "dark",
	transparent = false,
	italic_comments = true,
})

vim.cmd.colorscheme "onedark"

vim.api.nvim_set_hl(0, "CursorLine", { bg = "#2a2a3d" })
