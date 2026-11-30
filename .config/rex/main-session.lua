-- Rename sessions that get a server-chosen label (such as quiet-meadow)
-- to "Main Session". Run with: rex do --all ~/.config/rex/main-session.lua
local LABEL = "Main Session"

rex.on("session_created", function(_, ev)
  local session = ev.session
  if not session.label:match("^%l+%-%l+$") then
    return
  end

  local ok, err = pcall(rex.session.set_label, { session_id = session.session_id, label = LABEL })
  if not ok then
    print("rename failed: " .. tostring(err))
  end
end)
