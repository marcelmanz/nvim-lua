-- libuv tries every $PATH entry in turn when spawning a bare command, which
-- blocks the UI for hundreds of ms under large Nix devshell PATHs.
local resolved_commands = {}
local resolved_for_path

local function find_executable(command, path)
	for dir in path:gmatch "[^:]+" do
		local candidate = dir .. "/" .. command
		local stat = vim.uv.fs_stat(candidate)
		if
			stat
			and stat.type ~= "directory"
			and vim.uv.fs_access(candidate, "X")
		then
			return candidate
		end
	end
	return false
end

local function resolve(command)
	if type(command) ~= "string" or command:find("/", 1, true) then
		return command
	end
	local path = vim.uv.os_getenv "PATH" or ""
	if resolved_for_path ~= path then
		resolved_commands = {}
		resolved_for_path = path
	end
	if resolved_commands[command] == nil then
		resolved_commands[command] = find_executable(command, path)
	end
	return resolved_commands[command] or command
end

local function overrides_path(env)
	for _, entry in ipairs(env or {}) do
		if vim.startswith(entry, "PATH=") then
			return entry:sub(6) ~= vim.uv.os_getenv "PATH"
		end
	end
	return false
end

local original_spawn = vim.uv.spawn
vim.uv.spawn = function(command, options, on_exit)
	if not (options and overrides_path(options.env)) then
		command = resolve(command)
	end
	return original_spawn(command, options, on_exit)
end

for _, name in ipairs { "jobstart", "system", "systemlist" } do
	local original = vim.fn[name]
	vim.fn[name] = function(command, ...)
		local options = ...
		local env = type(options) == "table" and options.env
		if
			type(command) == "table"
			and command[1]
			and not (env and env.PATH)
		then
			command = vim.list_extend({ resolve(command[1]) }, command, 2)
		end
		return original(command, ...)
	end
end
