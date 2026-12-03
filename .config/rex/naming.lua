-- Names Rex sessions and tabs the way the tmux config does. naming-watch.sh
-- keeps it running with `rex do --all` until init.lua can load it with
-- dofile, which needs a Rex that runs rex.on in init.lua.
--   * A session with a server-chosen label (quiet-meadow) takes the name of
--     the folder it starts in, or "Main Session" in the home folder.
--   * A tab shows the folder of its focused pane or, when agent-label.sh
--     marked that pane as running claude or copilot, the agent's task.

local MAIN_SESSION = "Main Session"
local RANDOM_LABEL = "^%l+%-%l+$"
local AGENTS = { claude = true, copilot = true }

local pwds = {}
local titles = {}
local checked_sessions = {}

-- The API sends an empty list as null (a session with no window, an empty layer).
local function list(value)
  return value or {}
end

local function path_of(url)
  return (url:gsub("^file://[^/]*", ""))
end

local function is_home(path)
  return path:match("^/home/[^/]+/?$")
    or path:match("^/root/?$")
    or path:match("^/Users/[^/]+/?$")
    or path:match("^/?%a:[/\\]Users[/\\][^/\\]+[/\\]?$")
end

-- Folder name for a tab: "~" at home, like the tmux status bar.
local function folder_name(path)
  if is_home(path) then
    return "~"
  end
  return path:match("([^/\\]+)[/\\]?$") or path
end

-- Same session name projects.sh gives its tmux session.
local function session_name(path)
  if is_home(path) then
    return MAIN_SESSION
  end
  return (folder_name(path):gsub("%.", "_"))
end

-- Agents put spinner glyphs (U+2000 to U+2FFF) before the task and their own
-- name after it.
local function agent_task(title)
  local task = title
  repeat
    local before = task
    task = task:gsub("^%s+", ""):gsub("^\226[\128-\191][\128-\191]", "")
  until task == before
  task = task:gsub("%s*%-%s*GitHub Copilot$", "")
  if task == "GitHub Copilot" or task == "Claude Code" then
    return ""
  end
  return task
end

-- A block can close between the event and this call; the next event retries.
local function block_call(session_id, block_id, method)
  local ok, result = pcall(rex.call, "block.method", {
    session_id = session_id,
    block_id = block_id,
    method = method,
  })
  if ok then
    return result
  end
  return nil
end

local function block_pwd(session_id, block_id)
  if pwds[block_id] == nil then
    local result = block_call(session_id, block_id, "pwd")
    pwds[block_id] = result and result.pwd and path_of(result.pwd)
  end
  return pwds[block_id]
end

local function tab_label(session_id, block)
  local path = block_pwd(session_id, block.block_id)
  local folder = path and folder_name(path)
  -- init.lua's ssh action labels its block "ssh <host>".
  if block.label and block.label:match("^ssh ") then
    return block.label
  end
  if not AGENTS[block.label] then
    return folder
  end

  if titles[block.block_id] == nil then
    local result = block_call(session_id, block.block_id, "title")
    titles[block.block_id] = result and result.title or ""
  end
  local task = agent_task(titles[block.block_id])
  if task ~= "" then
    return task
  end
  return folder
end

local function focused_block(window)
  for _, layer in ipairs(list(window.layers)) do
    for _, block in ipairs(list(layer.blocks)) do
      if block.block_id == window.focused_block_id then
        return block
      end
    end
  end
  return nil
end

local function unique_label(label, sessions)
  local taken = {}
  for _, session in ipairs(sessions) do
    taken[session.label] = true
  end
  local candidate, n = label, 1
  while taken[candidate] do
    n = n + 1
    candidate = label .. " " .. n
  end
  return candidate
end

-- Waits for the active pane to report its folder before naming the session.
local function name_session(session_id, view)
  if checked_sessions[session_id] then
    return
  end

  local sessions = list(rex.call("session.list", {}).sessions)
  local label
  for _, session in ipairs(sessions) do
    if session.session_id == session_id then
      label = session.label
    end
  end
  if label == nil or not label:match(RANDOM_LABEL) then
    checked_sessions[session_id] = true
    return
  end

  for _, window in ipairs(list(view.windows)) do
    if window.window_id == view.active_window_id then
      local block = focused_block(window)
      local path = block and block_pwd(session_id, block.block_id)
      if path then
        checked_sessions[session_id] = true
        rex.call("session.set_label", {
          session_id = session_id,
          label = unique_label(session_name(path), sessions),
        })
      end
    end
  end
end

local function refresh(session_id)
  local view = rex.call("session.view", { session_id = session_id })
  -- Events can still arrive for a session that was just destroyed.
  if view == nil then
    return
  end
  for _, window in ipairs(list(view.windows)) do
    local block = focused_block(window)
    local label = block and tab_label(session_id, block)
    if label and label ~= "" and label ~= window.label then
      rex.call("session.set_window_label", {
        session_id = session_id,
        window_id = window.window_id,
        label = label,
      })
    end
  end
  name_session(session_id, view)
end

rex.on("block_event", function(_, ev)
  if ev.name == "pwd_changed" then
    pwds[ev.block_id] = path_of(ev.pwd)
  elseif ev.name == "title_changed" then
    -- Spinner frames change the title many times a second; only the task matters.
    local old = titles[ev.block_id]
    titles[ev.block_id] = ev.title
    if old and agent_task(old) == agent_task(ev.title) then
      return
    end
  else
    return
  end
  refresh(ev.session_id)
end)

rex.on("session_view_changed", function(_, ev)
  refresh(ev.session_id)
end)

rex.on("block_closed", function(_, ev)
  pwds[ev.block_id] = nil
  titles[ev.block_id] = nil
end)

rex.on("session_destroyed", function(_, ev)
  checked_sessions[ev.session_id] = nil
end)

-- Sessions only accept session.view once the script starts listening.
rex.after(0.5, function()
  for _, session in ipairs(list(rex.call("session.list", {}).sessions)) do
    refresh(session.session_id)
  end
end)
