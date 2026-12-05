return {
	url = "https://git.marcel.cool/prq.git",
	name = "prq",
	lazy = false,
	opts = {},
	config = function(plugin, opts)
		vim.opt.rtp:append(plugin.dir .. "/contrib/nvim")
		require("prq").setup(opts)
	end,
}
