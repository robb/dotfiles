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
  if s:find("'", 1, true) then error("name contains a quote: " .. s, 0) end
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

-- The pickers type a command into the focused terminal, so they do nothing
-- unless a shell is in the foreground there, not an editor or another program.
local shells = { sh = true, bash = true, zsh = true, fish = true, dash = true, ksh = true, nu = true }

local function at_shell(ctx)
  local r = rex.block.call("com.superlogical.terminal", "process", { block_id = ctx.block_id })
  local fg = r and r.foreground
  local name = fg and fg.name and (fg.name:gsub("^%-", ""))
  return name ~= nil and shells[name] == true
end

local function write_command(ctx, cmd)
  if not at_shell(ctx) then return end
  local ok, err = rex.block.call("com.superlogical.terminal", "write",
    { block_id = ctx.block_id, data = cmd .. "\r" })
  if ok == nil then error(err, 0) end
end

rex.action{
  name = "git_branch_switch",
  title = "Switch Git Branch",
  description = "Pick a branch by recency and switch to it, or type a new name to create one",
  category = "Git",
  keywords = "git branch checkout switch",
  run = function(ctx, args)
    if not at_shell(ctx) then return end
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

    write_command(ctx, cmd)
  end,
}
rex.bind("cmd+b", "git_branch_switch")

-- ⌘L picks a project in ~/Developer, most recently modified first, and cds
-- into it in the focused terminal.
rex.action{
  name = "developer_dir_open",
  title = "Open Developer Directory",
  description = "Pick a directory in ~/Developer and cd into it",
  category = "Navigation",
  keywords = "cd project directory developer",
  run = function(ctx, args)
    if not at_shell(ctx) then return end
    local home = os.getenv("HOME")
    if not home or home == "" then error("HOME isn't set", 0) end
    local root = home .. "/Developer"

    local res, err = rex.exec({ "ls", "-1tp" }, { cwd = root, timeout = 10 })
    if res == nil then error(err, 0) end
    if not res.ok then error("couldn't list " .. root, 0) end

    local items = {}
    for line in res.stdout:gmatch("[^\n]+") do
      local name = line:match("^(.+)/$")
      if name and #items < 2000 then
        items[#items + 1] = { id = name, icon = "folder" }
      end
    end

    local choice, perr = rex.ui.pick{
      title = "Open Directory",
      placeholder = "Directory in ~/Developer",
      items = items,
    }
    if choice == nil then
      if perr == "cancelled" then return end
      error(perr, 0)
    end

    write_command(ctx, "cd " .. shell_quote(root .. "/" .. choice))
  end,
}
rex.bind("cmd+l", "developer_dir_open")
