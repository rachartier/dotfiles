--[[
-- Winbar configuration from https://github.com/MariaSolOs/dotfiles/blob/main/.config/nvim/lua/winbar.lua
-- Thanks MariaSolOs!
--]]

local M = {}

local utils = require("utils")

function M.render()
  local path = vim.fs.normalize(vim.fn.expand("%:p") --[[@as string]])

  local separator = " %#WinbarSeparator#  "

  local prefix, prefix_path = "", ""

  -- If the window gets too narrow, keep the last 3 path
  if vim.api.nvim_win_get_width(0) < 100 then
    local segments = vim.split(path, "/")
    if #segments > 3 then
      path = "%#WinBarDir#  " .. separator .. table.concat(segments, "/", #segments - 2)
    end
  else
    -- For some special folders, add a prefix instead of the full path (making
    -- sure to pick the longest prefix).
    ---@type table<string, string>
    local special_dirs = {
      DOTFILES = vim.env.HOME .. "/.config",
      HOME = vim.env.HOME,
      WORK = vim.env.HOME .. "/dev",
    }

    for dir_name, dir_path in pairs(special_dirs) do
      if vim.startswith(path, vim.fs.normalize(dir_path)) and #dir_path > #prefix_path then
        prefix, prefix_path = dir_name, dir_path
      end
    end
    if prefix ~= "" then
      path = path:gsub("^" .. prefix_path, "")
      prefix = string.format("%%#WinBarDir#󰝰 %s%s", prefix, separator)
    end
  end

  -- Remove leading slash.
  path = path:gsub("^/", "")

  return table.concat({
    prefix,
    table.concat(
      vim
        .iter(vim.split(path, "/"))
        :map(function(segment)
          if segment == vim.fn.fnamemodify(path, ":t") then
            local filetype = vim.api.nvim_get_option_value("filetype", { buf = 0 })
            local ok, mini_icons = pcall(require, "mini.icons")
            local is_not_saved = vim.api.nvim_get_option_value("modified", { buf = 0 })

            if ok then
              local icon = mini_icons.get("filetype", filetype)
              return string.format(
                "%%#WinbarFile#%s %s %s",
                icon,
                segment,
                is_not_saved and "●" or ""
              )
            else
              return string.format("%%#Winbar#%s", segment)
            end
          end
          return string.format("%%#WinbarSeparator#%s", segment)
        end)
        :totable(),
      separator
    ),
  })
end

local function set_winbar(bufnr)
  local buf = bufnr
  local win = 0

  local name = vim.api.nvim_buf_get_name(buf)
  local config = vim.api.nvim_win_get_config(win)

  if
    not config.zindex -- Not a floating window
    and vim.bo[buf].buftype == "" -- Normal buffer
    and name ~= "" -- Has a file name
    and not vim.wo[win].diff -- Not in diff mode
    and not name:lower():find("git") -- Not in git diff
  then
    vim.wo[win].winbar = "%{%v:lua.require'custom.winbar'.render()%}"
  else
    vim.wo.winbar = ""
  end
end

local function set_highlights()
  local colors = require("themes").get_colors()
  local bg = utils.darken(colors.surface, 0.65)

  vim.api.nvim_set_hl(0, "Winbar", { bg = bg, fg = colors.subtle })
  vim.api.nvim_set_hl(0, "WinbarSeparator", { fg = colors.subtle, bg = bg })
  vim.api.nvim_set_hl(0, "WinbarDir", { fg = colors.mauve, bg = bg, bold = true, italic = true })
  vim.api.nvim_set_hl(0, "WinbarFile", { fg = colors.text, bg = bg })
end

function M.setup()
  set_highlights()

  local group = vim.api.nvim_create_augroup("custom_winbar", { clear = true })
  vim.api.nvim_create_autocmd("ColorScheme", {
    group = group,
    desc = "recolor winbar",
    callback = set_highlights,
  })
  vim.api.nvim_create_autocmd("BufWinEnter", {
    group = group,
    desc = "attach winbar",
    callback = function(args)
      local bufnr = args.buf

      set_winbar(bufnr)
    end,
  })

  set_winbar(0)
end

return M
