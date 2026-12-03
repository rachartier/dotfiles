-- Lets Rex reopen this Neovim after its server restarts: keeps a session file
-- up to date and reports `nvim -S <file>` to Rex (OSC 7577). The matching trust
-- rule is resume.trust.nvim in ~/.config/rex/init.lua.
local token = vim.env.OSC7577_TOKEN
-- Programs started from Neovim must not report with this pane's token.
vim.env.OSC7577_TOKEN = nil

-- The neogit popup is a throwaway layer: nothing to bring back.
if token == nil or vim.env.TMUX_NEOGIT_POPUP then
  return
end

local dir = vim.fn.stdpath("state") .. "/sessions"
local file = nil
local reported = false

--- Tells Rex how to start this Neovim again with its session file.
local function report()
  local argv = { "nvim", "-S", file }
  for i, arg in ipairs(argv) do
    argv[i] = vim.base64.encode(arg)
  end
  -- This process is Neovim's server; the terminal runs its parent, the TUI.
  local body = ("pid=%d:time=%d:argv=%s"):format(
    vim.uv.os_getppid(),
    os.time(),
    table.concat(argv, ",")
  )
  local mac = vim.fn.sha256(body .. ":" .. token)
  io.stderr:write("\27]7577;", body, ":mac=", mac, "\27\\")
end

--- Writes the session file, the one a resumed Neovim was started with if any.
local function save()
  -- A session being sourced fires BufEnter for every buffer it opens.
  if vim.g.SessionLoad then
    return
  end

  if file == nil then
    if vim.startswith(vim.v.this_session, dir .. "/") then
      file = vim.v.this_session
    else
      vim.fn.mkdir(dir, "p")
      file = ("%s/%s-%d.vim"):format(dir, os.date("%Y%m%d-%H%M%S"), vim.uv.os_getpid())
    end
  end

  vim.cmd.mksession({ vim.fn.fnameescape(file), bang = true })
  if not reported then
    report()
    reported = true
  end
end

local group = vim.api.nvim_create_augroup("rex_resume", { clear = true })

-- Startup sources -S just before VimEnter: an earlier save would miss its file.
vim.api.nvim_create_autocmd("VimEnter", {
  group = group,
  once = true,
  callback = function()
    save()
    vim.api.nvim_create_autocmd({ "BufEnter", "WinNew", "WinClosed", "TabNew", "TabClosed" }, {
      group = group,
      -- WinClosed and TabClosed fire before the layout changes.
      callback = function()
        vim.schedule(save)
      end,
    })
  end,
})

vim.api.nvim_create_autocmd("VimLeavePre", {
  group = group,
  callback = function()
    -- A quit on purpose leaves nothing to resume; a killed Neovim keeps its file.
    if file ~= nil and vim.v.dying == 0 then
      os.remove(file)
    end
  end,
})
