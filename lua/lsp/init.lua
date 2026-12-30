local lsp_servers = {
	"astro",
	"bash",
	"c",
	"eslint",
	"fennel",
	"json",
	"lua",
	"markdown",
	-- "mdx",
	"nix",
	"ruff",
	-- "basedpyright",
	"python",
	"qmlls",
	"rust",
	"toml",
	"typescript",
	"css",
	"tailwindcss",
	"elixir",
	-- "vale",
}

vim.api.nvim_create_autocmd({ "BufReadPre", "BufNewFile" }, {
	once = true,
	callback = function()
		local on_attach = require("lsp.on-attach").on_attach

		vim.api.nvim_create_autocmd("LspAttach", {
			callback = function(args)
				local client = vim.lsp.get_client_by_id(args.data.client_id)
				on_attach(client, args.buf)
			end,
		})

		vim.lsp.enable(lsp_servers)
	end,
})

vim.api.nvim_create_autocmd("VimLeavePre", {
	callback = function()
		for _, client in ipairs(vim.lsp.get_clients()) do
			client:stop(true)
		end
	end,
})
