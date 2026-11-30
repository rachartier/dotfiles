-- Rex config mirroring ~/.config/tmux: keybindings from conf/keys.conf,
-- popups, the projects picker, and session and tab names.
-- The tmux prefix ² (AZERTY) is the physical key [Backquote]; prefix
-- bindings become sequences "[Backquote]>key".

local PREFIX = "[Backquote]"
local TERMINAL = "com.superlogical.terminal"
local SHELL = "com.superlogical.terminal.shell"

-- The Windows-local server loads this same file (see %AppData%\rex\init.lua);
-- there, popups run their Linux command through WSL.
local ON_WINDOWS = package.config:sub(1, 1) == "\\"

local function prefixed(key, action, args)
  rex.bind(PREFIX .. ">" .. key, action, args)
end

-- argv running `script` in a Linux login shell, through WSL on Windows,
-- where it starts in `dir` (~ by default). On Linux the block's cwd sets it.
local function linux_shell(shell, script, dir)
  if ON_WINDOWS then
    return { "wsl.exe", "--cd", dir or "~", "-e", shell, "-lc", script }
  end
  return { shell, "-lc", script }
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

-- Equivalent of `display-popup -E`: a centered floating pane that runs
-- `command` through zsh in the focused pane's directory and closes when it
-- exits. `size` is its width and height as a fraction of the window, 0.9 by
-- default.
local function popup(name, title, command, size)
  size = size or 0.9
  local margin = (1 - size) / 2

  rex.action{
    name = name,
    title = title,
    run = function()
      local dir = current_dir()
      local _, err = rex.session.new_layer{
        bounds = { margin, margin, size, size },
        focus = true,
        layout = rex.layout.block{
          flavor = SHELL,
          options = {
            -- A login shell skips .zshrc, which is where PATH (fzf, nvim) and
            -- the fzf colors come from.
            command = linux_shell("/usr/bin/zsh", "source ~/.dotfile_profile; " .. command, dir),
            cwd = (not ON_WINDOWS) and dir or nil,
          },
        },
      }
      if err ~= nil then
        error(err, 0)
      end
    end,
  }
end

-- Equivalent of ~/.config/scripts/projects.sh: pick a git project under ~/dev
-- and switch to its session, creating it in the project directory if needed.
local function list_projects()
  local result = rex.exec(linux_shell("/usr/bin/bash", "$HOME/.config/scripts/projects.sh --list"))
  if not result.ok then
    error("projects.sh --list failed: " .. result.stderr, 0)
  end

  local items = {}
  for path, date, name in result.stdout:gmatch("([^\t\n]+)\t([^\t\n]+)\t([^\n]+)") do
    items[#items + 1] = { id = path, title = name, subtitle = date, detail = path }
  end
  return items
end

local function find_session(label)
  for _, session in ipairs(rex.call("session.list", {}).sessions) do
    if session.label == label then
      return session.session_id
    end
  end
  return nil
end

-- Without a path, asks for one in the app. projects.sh passes the path it
-- picked with fzf: `rex do projects path=...`.
rex.action{
  name = "projects",
  title = "Projects…",
  args = { path = "string?" },
  run = function(_, args)
    local path = args and args.path
    if path == nil then
      local picked, err = rex.ui.pick{ title = "Projects", items = list_projects() }
      if err ~= nil then
        error("project picker failed: " .. tostring(err), 0)
      end
      if picked == nil then
        return
      end
      path = picked
    end

    -- Same session name as projects.sh gives its tmux session.
    local label = path:match("[^/]+$"):gsub("%.", "_")
    local session_id = find_session(label)
    if session_id == nil then
      session_id = rex.call("session.create", {
        label = label,
        initial_windows = { {
          window_label = label,
          layout = rex.layout.block{
            flavor = SHELL,
            options = ON_WINDOWS
              and { command = { "wsl.exe", "--cd", path, "-e", "/usr/bin/zsh", "-l" } }
              or { cwd = path },
          },
        } },
      }).session_id
    end

    rex.client.queue("session.select", { session_id = session_id })
  end,
}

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

-- Popups. Until the app applies these bindings, the zsh widgets at the end of
-- ~/.zshrc open them. 0.5 is tmux's default popup size, which these two had.
popup("ip_popup", "Set IP", "$HOME/.config/scripts/set_ip.sh", 0.5)
popup("projects_popup", "Projects (fzf)", "$HOME/.config/scripts/projects.sh", 0.5)
local NEOGIT = [[TMUX_NEOGIT_POPUP=1 nvim -c 'lua require("neogit").open({ kind = "replace" })']]
popup("neogit_popup", "Neogit", NEOGIT)
popup("neogit_dotfiles_popup", "Neogit (dotfiles)", "GIT_DIR=$HOME/.cfg GIT_WORK_TREE=$HOME " .. NEOGIT)
popup("glab_popup", "glab-tui", "glab-tui")
popup("lazydocker_popup", "lazydocker", "lazydocker")

rex.bind("alt+i", "ip_popup")
rex.bind("alt+shift+p", "projects_popup")
rex.bind("alt+g", "neogit_popup")
rex.bind("alt+shift+g", "neogit_dotfiles_popup")
rex.bind("alt+b", "glab_popup")
rex.bind("alt+d", "lazydocker_popup")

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

-- Prefix bindings. AZERTY: < and > share [IntlBackslash], . is shift+;, + is shift+=.
prefixed("k", "close_tab_confirm")
prefixed("[IntlBackslash]", "pane.resize", { direction = "left", amount = 5 })
prefixed("shift+[IntlBackslash]", "pane.resize", { direction = "right", amount = 5 })
prefixed("-", "pane.resize", { direction = "down", amount = 5 })
prefixed("shift+=", "pane.resize", { direction = "up", amount = 5 })
prefixed("shift+;", "client.palette.toggle")
prefixed("a", "pane.focus_previous")
prefixed("space", "pane.go_to")

-- client.config.reload alone leaves the server on its old init.lua.
rex.action{
  name = "reload_config",
  title = "Reload Config (server and app)",
  run = function()
    rex.call("server.config_reload", {})
    rex.client.queue("client.config.reload")
  end,
}

prefixed("r", "reload_config")

-- Session and tab names (naming.lua). Temporary: see naming-watch.sh for
-- what replaces this block once init.lua runs rex.on handlers.
local function start_naming_watch()
  local result = rex.exec(linux_shell(
    "/usr/bin/bash",
    "setsid -f $HOME/.config/rex/naming-watch.sh >/dev/null 2>&1"
  ))
  if not result.ok then
    error("naming-watch.sh failed to start: " .. result.stderr, 0)
  end
end

start_naming_watch()
