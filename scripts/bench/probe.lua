-- Loaded with --cmd by scripts/bench/run.lua; writes its timings as JSON to $NVIM_BENCH_OUT.
local result = {
	spawns = 0,
	spawn_blocking_ms = 0,
}

local function elapsed_ms(start)
	return (vim.uv.hrtime() - start) / 1e6
end

local function track_blocking(counts_as_spawn, fn, ...)
	local start = vim.uv.hrtime()
	local value, extra = fn(...)
	if counts_as_spawn then
		result.spawns = result.spawns + 1
	end
	result.spawn_blocking_ms = result.spawn_blocking_ms + elapsed_ms(start)
	return value, extra
end

local original_spawn = vim.uv.spawn
vim.uv.spawn = function(...)
	return track_blocking(true, original_spawn, ...)
end

for _, name in ipairs { "system", "systemlist" } do
	local original = vim.fn[name]
	vim.fn[name] = function(...)
		return track_blocking(true, original, ...)
	end
end

local original_system = vim.system
vim.system = function(...)
	local process = original_system(...)
	local original_wait = process.wait
	process.wait = function(self, ...)
		return track_blocking(false, original_wait, self, ...)
	end
	return process
end

local function run_editing_probes()
	local start = vim.uv.hrtime()
	vim.api.nvim_feedkeys(vim.keycode "Ofoo<Esc>", "xt", false)
	result.first_insert_ms = elapsed_ms(start)

	local typed = string.rep("local value = 42 ", 20)
	start = vim.uv.hrtime()
	vim.api.nvim_feedkeys(vim.keycode("o" .. typed .. "<Esc>"), "xt", false)
	result.typing_us_per_key = elapsed_ms(start) * 1000 / #typed
end

local function finish()
	result.ready_hrtime_ms = vim.uv.hrtime() / 1e6
	local stats = require("lazy").stats()
	result.plugins_loaded = stats.loaded
	result.plugins_total = stats.count

	if vim.env.NVIM_BENCH_EDIT == "1" then
		local ok, err = pcall(run_editing_probes)
		if not ok then
			result.error = tostring(err)
		end
	end

	local file = assert(io.open(vim.env.NVIM_BENCH_OUT, "w"))
	file:write(vim.json.encode(result))
	file:close()

	-- Skip session saving and LSP shutdown so runs leave no state behind.
	vim.api.nvim_clear_autocmds { event = "VimLeavePre" }
	vim.cmd "qa!"
end

vim.api.nvim_create_autocmd("VimEnter", {
	once = true,
	callback = function()
		vim.schedule(function()
			-- Headless never fires UIEnter, which lazy.nvim waits on for VeryLazy.
			vim.api.nvim_exec_autocmds("UIEnter", { modeline = false })
			vim.schedule(function()
				vim.schedule(finish)
			end)
		end)
	end,
})
