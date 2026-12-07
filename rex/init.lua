-- ⌘K clears the terminal, as in Ghostty; the session picker moves to ⌘P.
rex.bind("cmd+k", "com.superlogical.terminal.clear")
rex.bind("cmd+p", "session.switch")

-- ⌘⎋ toggles visibility.
rex.bind("cmd+escape", "client.visibility.toggle")

-- Give ⌘↵ back to the terminal; splits stay on ⌘D/⇧⌘D.
rex.unbind("cmd+enter")

-- ⌘B picks a git branch, most recently committed first, and switches to it
-- in the focused terminal. Typing a name that isn't listed creates that branch.
local function shell_quote(s)
  if s:find("'", 1, true) then error("branch name contains a quote: " .. s, 0) end
  return "'" .. s .. "'"
end

local function focused_cwd(ctx)
  local r, err = rex.block.call("com.superlogical.terminal", "pwd", { block_id = ctx.block_id })
  if r == nil then error(err, 0) end
  -- The shell reports its directory as an OSC 7 URL: file://host/path
  local pwd = r.pwd
  if not pwd or pwd == "" then return nil end
  pwd = pwd:gsub("^file://[^/]*", "")
  return (pwd:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

rex.action{
  name = "git_branch_switch",
  title = "Switch Git Branch",
  description = "Pick a branch by recency and switch to it, or type a new name to create one",
  category = "Git",
  keywords = "git branch checkout switch",
  run = function(ctx, args)
    local cwd = focused_cwd(ctx)
    if not cwd then error("couldn't find the terminal's working directory", 0) end

    local res, err = rex.exec({
      "git", "for-each-ref", "--sort=-committerdate",
      "--format=%(refname)%09%(refname:short)%09%(committerdate:relative)%09%(HEAD)",
      "refs/heads", "refs/remotes",
    }, { cwd = cwd, timeout = 10 })
    if res == nil then error(err, 0) end
    if not res.ok then error("not a git repository: " .. cwd, 0) end

    local items, seen = {}, {}
    for line in res.stdout:gmatch("[^\n]+") do
      local ref, short, date, head = line:match("^([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)$")
      if ref then
        local name, remote = short, nil
        if ref:find("^refs/remotes/") then
          remote, name = short:match("^([^/]+)/(.+)$")
        end
        -- Skip origin/HEAD, and remote branches that already exist locally.
        if name and name ~= "HEAD" and name ~= remote and not seen[name] and #items < 2000 then
          seen[name] = true
          items[#items + 1] = {
            id = name,
            icon = "branch",
            subtitle = (head == "*" and "current") or remote,
            detail = date,
          }
        end
      end
    end

    local choice, perr = rex.ui.pick{
      title = "Switch Branch",
      placeholder = "Branch name, or a new one to create",
      items = items,
      allow_other = true,
    }
    if choice == nil then
      if perr == "cancelled" then return end
      error(perr, 0)
    end

    local cmd
    if type(choice) == "table" then
      local name = choice.text:match("^%s*(.-)%s*$")
      if name == "" then return end
      cmd = "git switch -c " .. shell_quote(name)
    else
      cmd = "git switch " .. shell_quote(choice)
    end

    local ok, werr = rex.block.call("com.superlogical.terminal", "write",
      { block_id = ctx.block_id, data = cmd .. "\r" })
    if ok == nil then error(werr, 0) end
  end,
}
rex.bind("cmd+b", "git_branch_switch")
