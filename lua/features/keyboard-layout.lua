--- Keeps the Hyprland keyboard layout on `us` outside insert mode, so normal
--- mode keys work while typing in another layout. Entering insert mode brings
--- back the layout last used there.
---
--- Assumes `us` is the first entry of `kb_layout` in the Hyprland config.
--- Does nothing outside a Hyprland session.

if
	not vim.env.HYPRLAND_INSTANCE_SIGNATURE
	or vim.fn.executable "hyprctl" == 0
then
	return
end

-- An absolute path skips the PATH lookup, which blocks for long (direnv) PATHs.
local hyprctl = vim.fn.exepath "hyprctl"
local US_LAYOUT = 0
local insert_layout = US_LAYOUT
local inserting = false

local function set_layout(index)
	vim.system { hyprctl, "switchxkblayout", "all", tostring(index) }
end

local function leave_insert_layout()
	vim.system({ hyprctl, "devices", "-j" }, { text = true }, function(result)
		if result.code ~= 0 or inserting then
			return
		end
		for _, keyboard in ipairs(vim.json.decode(result.stdout).keyboards) do
			if keyboard.main then
				insert_layout = keyboard.active_layout_index
			end
		end
		if insert_layout ~= US_LAYOUT then
			set_layout(US_LAYOUT)
		end
	end)
end

local function is_running_macro()
	return vim.fn.reg_executing() ~= ""
end

local group = vim.api.nvim_create_augroup("KeyboardLayout", { clear = true })

vim.api.nvim_create_autocmd("InsertEnter", {
	group = group,
	callback = function()
		if is_running_macro() then
			return
		end
		inserting = true
		if insert_layout ~= US_LAYOUT then
			set_layout(insert_layout)
		end
	end,
})

vim.api.nvim_create_autocmd("InsertLeave", {
	group = group,
	callback = function()
		if is_running_macro() then
			return
		end
		inserting = false
		leave_insert_layout()
	end,
})

vim.api.nvim_create_autocmd({ "VimEnter", "FocusGained" }, {
	group = group,
	callback = function()
		if not inserting then
			set_layout(US_LAYOUT)
		end
	end,
})
