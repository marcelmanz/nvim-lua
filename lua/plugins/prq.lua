return {
	url = "https://git.marcel.cool/prq.git",
	name = "prq",
	lazy = false,
	config = function(plugin)
		dofile(plugin.dir .. "/contrib/nvim/plugin/prq.lua")
	end,
}
