-- Follows the host terminal's theme: reads its 16-color palette over OSC 4 and
-- reads it again whenever the terminal reports a theme change (DEC mode 2031).
local M = {}

local QUERY_TIMEOUT_MS = 1000

local palette = {}
local fg, bg
local querying = false

--- Convert an X11 `rgb:R/G/B` color spec, 1 to 4 hex digits per channel, to `#rrggbb`.
---@param spec string
---@return string?
local function parse_rgb(spec)
  local r, g, b = spec:match("^rgba?:(%x+)/(%x+)/(%x+)")
  if not r then
    return nil
  end
  local function channel(hex)
    return math.floor(tonumber(hex, 16) / (16 ^ #hex - 1) * 255 + 0.5)
  end
  return string.format("#%02x%02x%02x", channel(r), channel(g), channel(b))
end

--- Map an ANSI palette onto the theme color roles.
---@param ansi table<integer, string> colors 0 to 15 as `#rrggbb`
---@param foreground string? default text color, if the terminal reported it
---@param background string? default background color, if the terminal reported it
---@return table<string, string>
function M.from_palette(ansi, foreground, background)
  local U = require("utils")
  local base = background or ansi[0]
  local text = foreground or ansi[7]

  return {
    base = base,
    mantle = U.blend(base, "#000000", 0.85),
    surface = U.blend(text, base, 0.15),
    muted = U.blend(text, base, 0.45),
    subtle = U.blend(text, base, 0.65),
    text = text,
    subtext = U.blend(text, base, 0.85),
    highlight = ansi[12],
    red = ansi[1],
    peach = U.blend(ansi[1], ansi[3], 0.5),
    yellow = ansi[3],
    green = ansi[2],
    teal = ansi[6],
    blue = ansi[4],
    mauve = ansi[5],
    flamingo = ansi[13],
  }
end

local function request()
  if querying then
    return
  end
  querying = true
  palette, fg, bg = {}, nil, nil

  -- The terminal answers OSC 10/11 only for themes that set fg/bg, so the
  -- reply to the last OSC 4 query is what marks the end of the answers.
  local query = "\27]10;?\27\\\27]11;?\27\\"
  for i = 0, 15 do
    query = query .. string.format("\27]4;%d;?\27\\", i)
  end
  vim.api.nvim_ui_send(query)

  vim.defer_fn(function()
    querying = false
  end, QUERY_TIMEOUT_MS)
end

local function on_response(sequence)
  local index, spec = sequence:match("^\27%]4;(%d+);(.*)$")
  if index then
    index = tonumber(index)
    palette[index] = parse_rgb(spec)
    if index == 15 and querying then
      querying = false
      if vim.tbl_count(palette) == 16 then
        require("themes").set_terminal_colors(M.from_palette(palette, fg, bg))
      end
    end
    return
  end

  local kind, color = sequence:match("^\27%](1[01]);(.*)$")
  if kind == "10" then
    fg = parse_rgb(color)
  elseif kind == "11" then
    bg = parse_rgb(color)
  elseif sequence == "\27[0n" then
    -- Nvim answers a theme-change notification with OSC 11 then a DSR
    -- request; its reply is our cue that the palette changed.
    request()
  end
end

function M.setup()
  if vim.env.TERM_PROGRAM ~= "rex" then
    return
  end

  local group = vim.api.nvim_create_augroup("themes_terminal", { clear = true })
  vim.api.nvim_create_autocmd("TermResponse", {
    group = group,
    desc = "track the terminal palette",
    callback = function(ev)
      on_response(ev.data.sequence)
    end,
  })
  vim.api.nvim_create_autocmd({ "VimLeavePre", "VimSuspend" }, {
    group = group,
    desc = "stop theme-change notifications",
    callback = function()
      vim.api.nvim_ui_send("\27[?2031l")
    end,
  })
  vim.api.nvim_create_autocmd("VimResume", {
    group = group,
    desc = "resume theme-change notifications",
    callback = function()
      vim.api.nvim_ui_send("\27[?2031h")
      request()
    end,
  })

  vim.api.nvim_ui_send("\27[?2031h")
  request()
end

return M
