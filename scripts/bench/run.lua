-- Usage: nvim -l scripts/bench/run.lua [runs] | profile [file]
local bench_dir = vim.fs.dirname(vim.fs.abspath(arg[0]))
local repo_root = vim.fs.dirname(vim.fs.dirname(bench_dir))
local probe_path = bench_dir .. "/probe.lua"
local history_path = repo_root .. "/.bench/history.tsv"
local work_dir = vim.fn.tempname()
vim.fn.mkdir(work_dir, "p")

local function write_file(path, content)
	local file = assert(io.open(path, "w"))
	file:write(content)
	file:close()
end

local function read_file(path)
	local file = io.open(path, "r")
	if not file then
		return nil
	end
	local content = file:read "*a"
	file:close()
	return content
end

local function make_large_lua_file()
	local path = work_dir .. "/large.lua"
	local lines = {}
	for index = 1, 5000 do
		lines[#lines + 1] = ("local function fn_%d(value)"):format(index)
		lines[#lines + 1] = ("\treturn { id = %d, value = value }"):format(
			index
		)
		lines[#lines + 1] = "end"
		lines[#lines + 1] = ""
	end
	write_file(path, table.concat(lines, "\n"))
	return path
end

-- Real oldfiles matter (the start screen reads them), but runs must not
-- write to the user's ShaDa.
local function copy_shada()
	local shada_path = work_dir .. "/bench.shada"
	local source = vim.fn.stdpath "state" .. "/shada/main.shada"
	if vim.uv.fs_stat(source) then
		vim.uv.fs_copyfile(source, shada_path)
	end
	return shada_path
end

local shada_path = copy_shada()

local function run_nvim(args, env)
	local run_id = vim.fn.tempname():match "[^/]+$"
	local out_path = ("%s/%s.json"):format(work_dir, run_id)
	local startuptime_path = ("%s/%s.log"):format(work_dir, run_id)
	local command = {
		"nvim",
		"--headless",
		"-i",
		shada_path,
		"--startuptime",
		startuptime_path,
		"--cmd",
		"luafile " .. probe_path,
	}
	vim.list_extend(command, args)

	local spawned_ms = vim.uv.hrtime() / 1e6
	local process = vim.system(command, {
		cwd = repo_root,
		env = vim.tbl_extend("force", { NVIM_BENCH_OUT = out_path }, env or {}),
		text = true,
	}):wait(20000)

	local raw = read_file(out_path)
	if process.code ~= 0 or not raw then
		error(
			("nvim %s failed (code %s): %s"):format(
				table.concat(args, " "),
				tostring(process.code),
				process.stderr or ""
			)
		)
	end

	local result = vim.json.decode(raw)
	result.ready_ms = result.ready_hrtime_ms - spawned_ms
	local startuptime_log = read_file(startuptime_path) or ""
	for started in
		startuptime_log:gmatch "(%d+%.%d+)%s+%d+%.%d+: %-%-%- NVIM STARTED"
	do
		result.started_ms = tonumber(started)
	end
	result.startuptime_log = startuptime_log
	return result
end

local function median(values)
	local sorted = vim.deepcopy(values)
	table.sort(sorted)
	local middle = math.floor(#sorted / 2) + 1
	if #sorted % 2 == 0 then
		return (sorted[middle - 1] + sorted[middle]) / 2
	end
	return sorted[middle]
end

local function read_previous_run()
	local content = read_file(history_path)
	if not content then
		return nil
	end
	local last_line
	for line in content:gmatch "[^\n]+" do
		last_line = line
	end
	if not last_line then
		return nil
	end
	local previous = { metrics = {} }
	for field in last_line:gmatch "[^\t]+" do
		local key, value = field:match "^(.-)=(.*)$"
		if key then
			previous.metrics[key] = tonumber(value)
		elseif not previous.date then
			previous.date = field
		elseif not previous.revision then
			previous.revision = field
		end
	end
	return previous
end

local function git_revision()
	local revision = vim.system(
		{ "git", "rev-parse", "--short", "HEAD" },
		{ cwd = repo_root, text = true }
	):wait()
	local status = vim.system(
		{ "git", "status", "--porcelain" },
		{ cwd = repo_root, text = true }
	):wait()
	local dirty = (status.stdout or "") ~= "" and "-dirty" or ""
	return vim.trim(revision.stdout or "unknown") .. dirty
end

local function benchmark(runs)
	local scenarios = {
		{ name = "empty", args = {} },
		{ name = "lua_file", args = { repo_root .. "/init.lua" } },
		{ name = "markdown_file", args = { repo_root .. "/README.md" } },
		{
			name = "large_file",
			args = { make_large_lua_file() },
			env = { NVIM_BENCH_EDIT = "1" },
		},
	}
	local metric_specs = {
		{ key = "ready_ms", label = "ready", unit = "ms" },
		{ key = "started_ms", label = "started", unit = "ms" },
		{ key = "spawns", label = "spawns", unit = "" },
		{ key = "spawn_blocking_ms", label = "spawn blocking", unit = "ms" },
		{ key = "plugins_loaded", label = "plugins loaded", unit = "" },
		{ key = "first_insert_ms", label = "first insert", unit = "ms" },
		{ key = "typing_us_per_key", label = "typing", unit = "us/key" },
	}

	local previous = read_previous_run()
	local medians = {}
	local nvim_version = vim.version()
	print(
		("nvim %d.%d.%d, %d runs per scenario, lower is better"):format(
			nvim_version.major,
			nvim_version.minor,
			nvim_version.patch,
			runs
		)
	)
	if previous then
		print(
			("delta against %s (%s)"):format(
				previous.revision or "?",
				previous.date or "?"
			)
		)
	end

	for _, scenario in ipairs(scenarios) do
		local samples = {}
		local plugins_total
		run_nvim(scenario.args, scenario.env)
		for _ = 1, runs do
			local result = run_nvim(scenario.args, scenario.env)
			if result.error then
				error(scenario.name .. ": " .. result.error)
			end
			plugins_total = result.plugins_total
			for _, spec in ipairs(metric_specs) do
				if result[spec.key] then
					samples[spec.key] = samples[spec.key] or {}
					table.insert(samples[spec.key], result[spec.key])
				end
			end
		end

		print(
			("\n%s (%d plugins installed)"):format(scenario.name, plugins_total)
		)
		for _, spec in ipairs(metric_specs) do
			local values = samples[spec.key]
			if values then
				local metric_key = scenario.name .. "." .. spec.key
				local value = median(values)
				medians[metric_key] = value
				local line = ("  %-16s %8.1f %-6s (min %.1f, max %.1f)"):format(
					spec.label,
					value,
					spec.unit,
					math.min(unpack(values)),
					math.max(unpack(values))
				)
				local previous_value = previous and previous.metrics[metric_key]
				if previous_value then
					line = line .. ("  %+.1f"):format(value - previous_value)
				end
				print(line)
			end
		end
	end

	local fields = {
		os.date "%Y-%m-%dT%H:%M:%S",
		git_revision(),
		("nvim=%d.%d.%d"):format(
			nvim_version.major,
			nvim_version.minor,
			nvim_version.patch
		),
	}
	local metric_keys = vim.tbl_keys(medians)
	table.sort(metric_keys)
	for _, key in ipairs(metric_keys) do
		table.insert(fields, ("%s=%.2f"):format(key, medians[key]))
	end
	vim.fn.mkdir(vim.fs.dirname(history_path), "p")
	local history = assert(io.open(history_path, "a"))
	history:write(table.concat(fields, "\t") .. "\n")
	history:close()
	print("\nsaved to " .. vim.fn.fnamemodify(history_path, ":~:."))
end

local function profile(file)
	local result = run_nvim(file and { file } or {})
	local entries = {}
	for line in result.startuptime_log:gmatch "[^\n]+" do
		local clock, first, second, label =
			line:match "^(%d+%.%d+)%s+(%d+%.%d+)%s+(%d+%.%d+):%s+(.*)$"
		if clock then
			table.insert(entries, { self_ms = tonumber(second), label = label })
		else
			clock, first, label = line:match "^(%d+%.%d+)%s+(%d+%.%d+):%s+(.*)$"
			if clock then
				table.insert(
					entries,
					{ self_ms = tonumber(first), label = label }
				)
			end
		end
	end
	table.sort(entries, function(a, b)
		return a.self_ms > b.self_ms
	end)

	print(
		("ready %.1f ms, started %.1f ms, %d spawns (%.1f ms blocking), %d/%d plugins loaded"):format(
			result.ready_ms,
			result.started_ms or -1,
			result.spawns,
			result.spawn_blocking_ms,
			result.plugins_loaded,
			result.plugins_total
		)
	)
	print "\nslowest startup steps (self time):"
	for index = 1, math.min(25, #entries) do
		print(
			("  %7.2f ms  %s"):format(
				entries[index].self_ms,
				entries[index].label
			)
		)
	end
end

local ok, err = pcall(function()
	if arg[1] == "profile" then
		profile(arg[2])
	else
		benchmark(tonumber(arg[1]) or 10)
	end
end)
vim.fn.delete(work_dir, "rf")
if not ok then
	io.stderr:write(tostring(err) .. "\n")
	os.exit(1)
end
