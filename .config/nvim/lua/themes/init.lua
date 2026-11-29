local M = {}

local names = {
  "system",
  "default",
  "nano",
  "rosepine",
  "selenized-dark",
  "selenized-black",
  "selenized-light",
  "selenized-white",
}

M.current = "system"

-- Colors read from the terminal; they replace the "system" theme while set.
M.terminal_colors = nil

function M.get_colors()
  if M.current == "system" and M.terminal_colors then
    return M.terminal_colors
  end
  return require("themes." .. M.current .. ".theme")
end

function M.get_base16_palette()
  return require("themes.palette").to_base16(M.get_colors())
end

function M.switch_theme(name)
  if not vim.list_contains(names, name) then
    error("Theme not found: " .. name)
  end
  M.current = name
  M.apply()
end

--- Apply the current theme and let ColorScheme listeners pick up its colors.
function M.apply()
  require("plugins.utils.mini.base16").setup()
  vim.api.nvim_exec_autocmds("ColorScheme", { pattern = M.current })
end

--- Use colors read from the terminal for the "system" theme.
---@param colors table<string, string>
function M.set_terminal_colors(colors)
  M.terminal_colors = colors
  if M.current == "system" then
    M.apply()
  end
end

function M.available()
  return names
end

return M
