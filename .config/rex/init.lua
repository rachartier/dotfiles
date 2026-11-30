-- Rex keybindings mirroring ~/.config/tmux/conf/keys.conf.
-- tmux prefix ² (AZERTY) is the physical key [Backquote]; prefix bindings
-- become sequences "[Backquote]>key".

local PREFIX = "[Backquote]"
local TERMINAL = "com.superlogical.terminal"
local SHELL = "com.superlogical.terminal.shell"

-- The Windows-local server loads this same file (see %AppData%\rex\init.lua);
-- there, popups run their Linux command through WSL.
local ON_WINDOWS = package.config:sub(1, 1) == "\\"

local function prefixed(key, action, args)
  rex.bind(PREFIX .. ">" .. key, action, args)
end

-- Directory the focused terminal last reported, or nil.
-- Rex returns a file:// URL when the shell uses OSC 7.
local function current_dir()
  local ok, result = pcall(rex.block.call, TERMINAL, "pwd", {})
  if not ok or result == nil or result.pwd == nil then
    return nil
  end

  return (result.pwd:gsub("^file://[^/]*", ""))
end

-- Equivalent of `display-popup -E -w 90% -h 90%`: a floating pane that
-- runs `command` through zsh and closes when it exits.
local function popup(name, title, command, env)
  local prefix = env and (env .. " ") or ""

  rex.action{
    name = name,
    title = title,
    run = function()
      local _, err = rex.session.new_layer{
        bounds = { 0.05, 0.05, 0.9, 0.9 },
        focus = true,
        layout = rex.layout.block{
          flavor = SHELL,
          options = {
            command = ON_WINDOWS
              and { "wsl.exe", "-e", "/usr/bin/zsh", "-lc", "cd ~ && " .. prefix .. command }
              or { "/usr/bin/zsh", "-lc", prefix .. command },
            cwd = (not ON_WINDOWS) and current_dir() or nil,
          },
        },
      }
      if err ~= nil then
        error(err, 0)
      end
    end,
  }
end

-- Prefix: ²² sends a literal ² (send-prefix).
prefixed(PREFIX, "pane.send_key", { key = PREFIX })

-- Tabs (tmux windows).
rex.bind("shift+left", "client.tab.previous")
rex.bind("shift+right", "client.tab.next")

-- Panes.
rex.bind("alt+shift+v", "pane.split", { direction = "down" })
rex.bind("alt+shift+h", "pane.split", { direction = "right" })
rex.bind("alt+f", "pane.zoom")
rex.bind("alt+shift+x", "pane.close")

-- Pane focus (vim-tmux-navigator Alt mappings; Ctrl-hjkl stay with the terminal).
for key, direction in pairs({
  h = "left", j = "down", k = "up", l = "right",
  left = "left", down = "down", up = "up", right = "right",
}) do
  rex.bind("alt+" .. key, "pane.focus." .. direction)
end

-- Sessions: native switcher instead of the tmux fzf script.
rex.bind("alt+s", "session.switch")

-- Popups.
popup("ip_popup", "Set IP", "$HOME/.config/scripts/set_ip.sh")
popup(
  "neogit_popup",
  "Neogit",
  [[nvim -c 'lua require("neogit").open({ kind = "replace" })']]
)
popup(
  "neogit_dotfiles_popup",
  "Neogit (dotfiles)",
  [[nvim -c 'lua require("neogit").open({ kind = "replace" })']],
  "GIT_DIR=$HOME/.cfg GIT_WORK_TREE=$HOME"
)
popup("glab_popup", "glab-tui", "glab-tui")
popup("lazydocker_popup", "lazydocker", "lazydocker")

rex.bind("alt+i", "ip_popup")
rex.bind("alt+g", "neogit_popup")
rex.bind("alt+shift+g", "neogit_dotfiles_popup")
rex.bind("alt+b", "glab_popup")
rex.bind("alt+d", "lazydocker_popup")

-- Prefix bindings. AZERTY: < and > share [IntlBackslash], . is shift+;, + is shift+=.
rex.action{
  name = "close_tab_confirm",
  title = "Close Tab (confirm)",
  run = function()
    local answer = rex.ui.pick{
      title = "Close this tab?",
      items = {
        { id = "yes", title = "Close tab" },
        { id = "no", title = "Cancel" },
      },
    }
    if answer == "yes" then
      rex.client.queue("client.tab.close")
    end
  end,
}

prefixed("k", "close_tab_confirm")
prefixed("[IntlBackslash]", "pane.resize", { direction = "left", amount = 5 })
prefixed("shift+[IntlBackslash]", "pane.resize", { direction = "right", amount = 5 })
prefixed("-", "pane.resize", { direction = "down", amount = 5 })
prefixed("shift+=", "pane.resize", { direction = "up", amount = 5 })
prefixed("shift+;", "client.palette.toggle")
prefixed("a", "pane.focus_previous")
prefixed("space", "pane.go_to")
prefixed("r", "client.config.reload")
