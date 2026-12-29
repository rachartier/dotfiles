-- Rex config mirroring ~/.config/tmux: keybindings from conf/keys.conf,
-- popups, the projects picker, and session and tab names.
-- The tmux prefix ² (AZERTY) is the physical key [Backquote]; prefix
-- bindings become sequences "[Backquote]>key".

local TERMINAL = "com.superlogical.terminal"
local SHELL = "com.superlogical.terminal.shell"

-- The Windows app takes its shortcuts from the Windows server it starts, so
-- that server loads this file too (%AppData%\rex\init.lua). There, nothing
-- may run wsl.exe through rex.exec: it flashes a console window.
local ON_WINDOWS = package.config:sub(1, 1) == "\\"

local PREFIX = "[Backquote]"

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

-- Shell block options that run `command` (nil for the login shell) in `cwd`,
-- a Linux path. A session the Windows server holds starts Windows programs,
-- so there both go through wsl.exe.
local function linux_options(ctx, command, cwd)
  if not ON_WINDOWS or ctx.server ~= nil then
    return { command = command, cwd = cwd }
  end

  local argv = { "wsl.exe", "--cd", cwd or "~" }
  if command ~= nil then
    table.insert(argv, "--exec")
    for _, arg in ipairs(command) do
      table.insert(argv, arg)
    end
  end
  return { command = argv }
end

-- Equivalent of `display-popup -E`: a centered floating pane that runs
-- `command` through zsh in the focused pane's directory and closes when it
-- exits. `size` is its width and height as a fraction of the window, 0.9 by
-- default.
local function open_popup(ctx, command, size)
  size = size or 0.9
  local margin = (1 - size) / 2
  local _, err = rex.session.new_layer{
    bounds = { margin, margin, size, size },
    focus = true,
    layout = rex.layout.block{
      flavor = SHELL,
      -- A login shell skips .zshrc, which is where PATH (fzf, nvim) and
      -- the fzf colors come from.
      options = linux_options(
        ctx,
        { "/usr/bin/zsh", "-lc", "source ~/.dotfile_profile; " .. command },
        current_dir()
      ),
    },
  }
  if err ~= nil then
    error(err, 0)
  end
end

local function popup(name, title, command, size)
  rex.action{
    name = name,
    title = title,
    run = function(ctx)
      open_popup(ctx, command, size)
    end,
  }
end

-- The app runs every action on its own server. When the focused session is
-- on another host, ctx.server names it; every host loads this same file.
local function session_host(ctx)
  return ctx.server and rex.server(ctx.server) or rex
end

-- Runs one of this file's actions on the focused session's host, so it reads
-- that host's files.
-- The file's own server takes rex.invoke: Lua here can't call back into it.
local function invoke_on_host(ctx, name)
  if ctx.server == nil then
    local result, err = rex.invoke(name)
    if err ~= nil then
      error(err, 0)
    end
    return result
  end

  local reply, err = rex.server(ctx.server).call("client.action", { action = name })
  if err ~= nil then
    error(ctx.server .. ": " .. tostring(err), 0)
  end
  return reply.result
end

-- Equivalent of ~/.config/scripts/projects.sh: pick a git project under ~/dev
-- and switch to its session. Reads the list projects.sh caches, so Windows
-- doesn't have to run wsl.exe (which flashes a console window).
-- On Windows, the WSL home is in the \\wsl.localhost path this file loads from.
local function home_file(path)
  if ON_WINDOWS then
    local home = debug.getinfo(1, "S").source:match("^@?(.*)\\%.config\\rex\\init%.lua$")
    return home .. "\\" .. path:gsub("/", "\\")
  end
  return os.getenv("HOME") .. "/" .. path
end

local PROJECTS_CACHE = home_file(".cache/dev-projects.tsv")

rex.action{
  name = "project_list",
  title = "List Projects (data)",
  run = function()
    local file = assert(io.open(PROJECTS_CACHE), "no project list: run projects.sh once")
    local items = {}
    for path, date, name in file:read("*a"):gmatch("([^\t\n]+)\t([^\t\n]+)\t([^\n]+)") do
      items[#items + 1] = { id = path, title = name, subtitle = date, icon = "folder" }
    end
    file:close()
    return items
  end,
}

-- projects.sh passes the path it picked with fzf: `rex do projects path=...`.
rex.action{
  name = "projects",
  title = "Projects…",
  args = { path = "string?" },
  run = function(ctx, args)
    local path = args and args.path
      or rex.ui.pick{ title = "Projects", items = invoke_on_host(ctx, "project_list") }
    if path == nil then
      return
    end

    -- The path comes from the focused session's host, so the session goes there.
    local host = session_host(ctx)

    -- Same session name as projects.sh gives its tmux session.
    local label = path:match("[^/]+$"):gsub("%.", "_")
    for _, session in ipairs(host.call("session.list", {}).sessions) do
      if session.label == label then
        rex.client.queue("session.select", { session_id = session.session_id })
        return
      end
    end

    local session_id = host.call("session.create", {
      label = label,
      initial_windows = { {
        window_label = label,
        layout = rex.layout.block{
          flavor = SHELL,
          options = linux_options(ctx, nil, path),
        },
      } },
    }).session_id
    rex.client.queue("session.select", { session_id = session_id })
  end,
}

-- Prefix: ²² types a literal ² (send-prefix).
rex.action{
  name = "send_prefix",
  title = "Type ²",
  run = function()
    rex.block.call(TERMINAL, "write", { data = "²" })
  end,
}
prefixed(PREFIX, "send_prefix")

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
rex.bind("shift+up", "session.previous")
rex.bind("shift+down", "session.next")

-- Popups. 0.5 is tmux's default popup size, which these two had.
-- Set IP: pick a preset, or type an IP straight into the picker. The change
-- runs in a popup, because it needs sudo.
local SET_IP = "$HOME/.config/scripts/set_ip.sh"
local IP_PRESETS = home_file(".config/scripts/ip-presets.tsv")

rex.action{
  name = "ip_preset_list",
  title = "List IP Presets (data)",
  run = function()
    -- Presets are per host and stay out of the dotfiles; a host without the
    -- file has none.
    local items = {}
    local file = io.open(IP_PRESETS)
    if file ~= nil then
      for name, ip in file:read("*a"):gmatch("(%S+) +(%S+)") do
        items[#items + 1] = { id = ip, title = ip, subtitle = name, icon = "globe" }
      end
      file:close()
    end
    return items
  end,
}

-- The IP goes into a shell command, so only a dotted quad gets through.
local function valid_ip(text)
  local octets = { text:match("^(%d+)%.(%d+)%.(%d+)%.(%d+)$") }
  if #octets ~= 4 then
    return false
  end
  for _, octet in ipairs(octets) do
    if tonumber(octet) > 255 then
      return false
    end
  end
  return true
end

rex.action{
  name = "ip_popup",
  title = "Set IP",
  run = function(ctx)
    local answer = rex.ui.pick{
      title = "Set IP",
      placeholder = "Pick a preset or type an IP",
      items = invoke_on_host(ctx, "ip_preset_list"),
      allow_other = true,
    }
    if answer == nil then
      return
    end

    -- With allow_other, typed text comes back as a table, not a plain ID.
    if type(answer) == "table" then
      answer = answer.text or (answer.ids and answer.ids[1]) or answer.id
    end
    local ip = tostring(answer):match("^%s*(.-)%s*$")
    if not valid_ip(ip) then
      error("not an IP: " .. ip, 0)
    end
    open_popup(ctx, SET_IP .. " " .. ip, 0.5)
  end,
}
local NEOGIT = [[TMUX_NEOGIT_POPUP=1 nvim -c 'lua require("neogit").open({ kind = "replace" })']]
popup("neogit_popup", "Neogit", NEOGIT)
popup("neogit_dotfiles_popup", "Neogit (dotfiles)", "GIT_DIR=$HOME/.cfg GIT_WORK_TREE=$HOME " .. NEOGIT)
popup("glab_popup", "glab-tui", "glab-tui")
popup("lazydocker_popup", "lazydocker", "lazydocker")

-- Floating layer for fzf-rex (CTRL+T, CTRL+R, ALT+C in zsh): matches tmux's
-- FZF_TMUX_OPTS (-p80%,60%). Runs the wrapper script directly instead of a
-- login zsh so fzf's widget environment isn't overwritten by .dotfile_profile.
rex.action{
  name = "fzf_popup",
  title = "fzf Popup",
  args = { script = "string" },
  run = function(ctx, args)
    local w, h = 0.8, 0.6
    local _, err = rex.session.new_layer{
      bounds = { (1 - w) / 2, (1 - h) / 2, w, h },
      focus = true,
      layout = rex.layout.block{
        flavor = SHELL,
        options = linux_options(ctx, { "/bin/bash", args.script }, nil),
      },
    }
    if err ~= nil then
      error(err, 0)
    end
  end,
}

-- Where a tiled block sits, as [x, y, w, h] fractions of its window.
local function block_rect(node, block_id)
  if node.block_id == block_id then
    return node.rect
  end
  if node.split then
    return block_rect(node.split.before, block_id) or block_rect(node.split.after, block_id)
  end
  return nil
end

local function must(result, err)
  if err ~= nil then
    error(err, 0)
  end
  return result
end

-- Default Windows app padding (pane_padding_x = 10, pane_padding_y = 6).
local PANE_PADDING_X_PX = 10
local PANE_PADDING_Y_PX = 6

-- tmux-fingers: fingers.pl shows the focused pane with hints, in a floating
-- layer laid exactly over it.
rex.action{
  name = "fingers",
  title = "Fingers",
  run = function(ctx)
    local host = session_host(ctx)
    local view = must(host.call("session.view", { session_id = ctx.session_id }))
    local window_id, rect
    for _, window in ipairs(view.windows) do
      local tiled = window.layers[1]
      rect = tiled.layout and block_rect(tiled.layout, ctx.block_id)
      if rect then
        window_id = window.window_id
        -- A zoomed pane fills the window; the layout keeps its unzoomed rect.
        if window.tiled_zoomed_block_id == ctx.block_id then
          rect = { 0, 0, 1, 1 }
        end
        break
      end
    end
    if rect == nil then
      error("fingers: the focused pane isn't tiled", 0)
    end

    local size = must(host.call("block.method", {
      session_id = ctx.session_id,
      block_id = ctx.block_id,
      method = "size",
    }))
    local capture = must(host.call("block.method", {
      session_id = ctx.session_id,
      block_id = ctx.block_id,
      method = "format",
      args = { area = { from = { tag = "active", x = 0, y = 0 } } },
    }))
    local rel_path = ".cache/rex-fingers-" .. ctx.block_id:gsub("[^%w_-]", "_")
    local screen_path = home_file(rel_path)
    local file, open_err = io.open(screen_path, "wb")
    if file == nil then
      error("fingers: cannot write screen capture: " .. tostring(open_err), 0)
    end
    file:write(capture.content or "")
    file:close()

    -- A pane's text starts PANE_PADDING_{X,Y}_PX in from its top-left corner;
    -- a layer's starts at its corner. Inset the layer by that much, as a
    -- fraction of the window, so its grid lies on the pane's.
    local inset_x = PANE_PADDING_X_PX * rect[3] / (size.columns * size.cell_width_px + 2 * PANE_PADDING_X_PX)
    local inset_y = PANE_PADDING_Y_PX * rect[4] / (size.rows * size.cell_height_px + 2 * PANE_PADDING_Y_PX)
    local _, layer_err = host.call("session.new_layer", {
      session_id = ctx.session_id,
      window_id = window_id,
      bounds = {
        rect[1] + inset_x,
        rect[2] + inset_y,
        rect[3] - inset_x,
        rect[4] - inset_y,
      },
      focus = true,
      layout = rex.layout.block{
        flavor = SHELL,
        options = linux_options(ctx, {
          "/bin/sh", "-c", 'exec "$HOME/.config/rex/fingers.pl" "$0" "$1" "$2" "$HOME/$3"',
          ctx.block_id, tostring(size.rows), tostring(size.columns), rel_path,
        }),
      },
    })
    if layer_err ~= nil then
      os.remove(screen_path)
      error(layer_err, 0)
    end
  end,
}

-- Equivalent of ~/.config/scripts/fzf_ssh_host.sh: pick a Host from
-- ~/.ssh/config and open it in a new tab.
local SSH_CONFIG = home_file(".ssh/config")

rex.action{
  name = "ssh_host_list",
  title = "List SSH Hosts (data)",
  run = function()
    local items = {}
    local file = io.open(SSH_CONFIG)
    if file == nil then
      return items
    end
    for line in file:lines() do
      local names = line:match("^%s*[Hh][Oo][Ss][Tt]%s+(.+)$")
      for name in (names or ""):gmatch("%S+") do
        if not name:find("[*?!]") then
          items[#items + 1] = { id = name, title = name, icon = "server" }
        end
      end
    end
    file:close()
    return items
  end,
}

rex.action{
  name = "ssh",
  title = "SSH…",
  args = { host = "string?" },
  run = function(ctx, args)
    local host = args and args.host
      or rex.ui.pick{
        title = "SSH",
        placeholder = "Filter hosts",
        items = invoke_on_host(ctx, "ssh_host_list"),
      }
    if host == nil then
      return
    end
    -- Without `--`, which the ssh resume rule wouldn't match, a host starting
    -- with "-" would be read as an option.
    if host:sub(1, 1) == "-" then
      error("not a host: " .. host, 0)
    end

    -- The block label keeps naming.lua from renaming the tab after a folder.
    local label = "ssh " .. host
    local _, err = session_host(ctx).call("session.new_window", {
      session_id = ctx.session_id,
      window_label = label,
      layout = rex.layout.block{
        flavor = SHELL,
        label = label,
        options = { command = { "ssh", host } },
      },
    })
    if err ~= nil then
      error(err, 0)
    end
  end,
}

rex.bind("alt+shift+f", "fingers")
rex.bind("alt+shift+s", "ssh")
rex.bind("alt+i", "ip_popup")
rex.bind("alt+shift+p", "projects")
rex.bind("alt+g", "neogit_popup")
rex.bind("alt+shift+g", "neogit_dotfiles_popup")
rex.bind("alt+b", "glab_popup")
rex.bind("alt+d", "lazydocker_popup")

-- Programs a server restart brings back (tmux-resurrect). Neovim reports its
-- session file itself (~/.config/nvim/plugin/utils/rex-resume.lua); -S runs
-- that file, so only files in its sessions folder are trusted.
rex.set("resume.trust.nvim", {
  command = { "nvim", "-S", rex.match.under("~/.local/state/nvim/sessions") },
})
-- ssh never reports: Rex finds it in the pane and runs it again.
rex.set("resume.trust.ssh", { command = { "ssh", rex.match.any }, detect = true })

-- Prefix bindings.
prefixed("c", "client.tab.new")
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
  local result = rex.exec({
    "/usr/bin/bash",
    "-lc",
    "setsid -f $HOME/.config/rex/naming-watch.sh >/dev/null 2>&1",
  })
  if not result.ok then
    error("naming-watch.sh failed to start: " .. result.stderr, 0)
  end
end

-- On Windows this would flash a console; the WSL server's watcher already
-- covers the Windows server too.
if not ON_WINDOWS then
  rex.after(0, start_naming_watch)
end

-- rexview (~/dev/rex-view): Windows windows and web pages in Rex blocks, as
-- rex block new local.rexview.pick, local.rexview.window '{"exe":"X.exe"}' or
-- local.rexview.web '{"page":"https://…"}'.
if not ON_WINDOWS then
  rex.plugin({
    name = "rexview",
    command = {
      os.getenv("HOME") .. "/dev/rex-view/target/x86_64-unknown-linux-gnu/release/rexview",
      "plugin",
    },
  })
end
