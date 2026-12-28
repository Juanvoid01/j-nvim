vim.opt.wrap = false

vim.opt.number = true
vim.opt.relativenumber = false

vim.keymap.set({'n', 'i', 'v'}, '<F3>', function()
	vim.opt.relativenumber = not vim.opt.relativenumber:get()
end,  { desc = "Toggle absolute/relative line number" })

-- Wrap prose on screen without reflowing the file.
do
  local api = vim.api
  local group = api.nvim_create_augroup("ReadingDefaults", { clear = true })
  api.nvim_create_autocmd({ "BufWinEnter", "BufFilePost", "FileType", "WinEnter" }, {
    group = group,
    callback = function(args)
      if args.buf ~= api.nvim_get_current_buf() then return end
      local editor = vim.bo.buftype == "" and api.nvim_win_get_config(0).relative == ""
        and not vim.wo.previewwindow
      local ext = vim.fn.expand("%:e"):lower()
      local reading = editor and (ext == "txt" or ext == "md" or vim.bo.filetype == "markdown")
      -- scrolloff belongs to the window and survives buffer switches.
      if reading then
        vim.w.saved_reading_scrolloff = vim.w.saved_reading_scrolloff or vim.opt_local.scrolloff:get()
        vim.opt_local.scrolloff = 5
      elseif vim.w.saved_reading_scrolloff then
        vim.opt_local.scrolloff = vim.w.saved_reading_scrolloff
        vim.w.saved_reading_scrolloff = nil
      end
      if args.event == "WinEnter" or (not reading and not vim.b.reading_defaults) then return end

      local opt = vim.opt_local
      opt.wrap = reading
      opt.linebreak = reading
      opt.breakindent = reading
      opt.showbreak = reading and "↪ " or ""

      if reading and not vim.b.reading_defaults then
        for _, key in ipairs({ "j", "k" }) do
          vim.keymap.set({ "n", "x" }, key, function()
            return vim.v.count == 0 and vim.wo.wrap and "g" .. key or key
          end, { buffer = args.buf, expr = true, silent = true })
        end
      elseif not reading then
        for _, key in ipairs({ "j", "k" }) do
          vim.keymap.del({ "n", "x" }, key, { buffer = args.buf })
        end
      end
      vim.b.reading_defaults = reading
    end,
  })
end

vim.g.netrw_banner = 0
vim.g.netrw_winsize = 22
vim.g.netrw_liststyle = 3
do
  local api = vim.api
  local netrw = vim.fn["netrw#Call"]

  local function is_editor(win, tab)
    if not api.nvim_win_is_valid(win) or api.nvim_win_get_tabpage(win) ~= tab then
      return false
    end
    local buf = api.nvim_win_get_buf(win)
    return api.nvim_win_get_config(win).relative == "" and not vim.wo[win].previewwindow
      and vim.bo[buf].buftype == "" and vim.bo[buf].filetype ~= "netrw"
  end

  vim.keymap.set({ "n", "i", "v" }, "<F2>", function()
    local origin = api.nvim_get_current_win()
    local previous = vim.g.netrw_chgwin or -1
    local ok, err = pcall(vim.cmd, "Lexplore")
    vim.g.netrw_chgwin = previous
    if not ok then
      error(err, 0)
    end
    if vim.bo.filetype == "netrw" and vim.t.netrw_lexbufnr == api.nvim_get_current_buf() then
      vim.t.nvim_sidebar_win = api.nvim_get_current_win()
      vim.w.netrw_editor_win = origin
    else
      vim.t.nvim_sidebar_win = nil
    end
  end, { desc = "Toggle folder explorer" })

  function _G.nvim_netrw_target(islocal, entry, resolved)
    local sidebar = api.nvim_get_current_win()
    local standalone = islocal == 1 and vim.fn.winnr("$") == 1
    if not standalone and vim.t.nvim_sidebar_win ~= sidebar then return -1 end
    if entry == "" or entry:sub(-1) == "/" then return -1 end
    local target = vim.w.netrw_editor_win
    if islocal == 1 and not resolved then
      local path = netrw("ComposePath", vim.b.netrw_curdir, entry)
      if vim.fn.isdirectory(netrw("NetrwFile", path)) == 1 then
        return -1
      end
    end

    local tab = api.nvim_get_current_tabpage()
    if not target or not is_editor(target, tab) then
      target = nil
      for _, win in ipairs(api.nvim_tabpage_list_wins(tab)) do
        if is_editor(win, tab) then
          target = win
          break
        end
      end
      if not target then
        local width = api.nvim_win_get_width(sidebar)
        vim.cmd("rightbelow vnew")
        target = api.nvim_get_current_win()
        vim.wo[target].winfixwidth = false
        api.nvim_set_current_win(sidebar)
        if standalone then
          vim.t.nvim_sidebar_win = sidebar
          vim.t.netrw_lexbufnr = api.nvim_get_current_buf()
          local size = vim.g.netrw_winsize
          api.nvim_win_set_width(sidebar, size > 0 and math.floor(width * size / 100) or -size)
          vim.wo.winfixwidth = true
        end
      end
      vim.w.netrw_editor_win = target
    end
    return vim.fn.win_id2win(target)
  end

  -- Netrw reapplies user mappings as it browses. Set the target only for this Enter.
  vim.cmd([[
    function! NvimNetrwOpen(islocal) abort
      return NvimNetrwEnter(a:islocal, 1)
    endfunction
    function! NvimNetrwEnter(islocal, ...) abort
      if a:islocal && luaeval('_G.nvim_enter_entry(_A)', a:0 > 0)
        return ''
      endif
      let entry = netrw#Call('NetrwGetWord')
      let previous = g:netrw_chgwin
      let split = g:netrw_browse_split
      try
        let g:netrw_chgwin = luaeval('_G.nvim_netrw_target(_A[1], _A[2])', [a:islocal, entry])
        let g:netrw_browse_split = 0
        let path = netrw#Call('NetrwBrowseChgDir', a:islocal, entry)
        if a:islocal
          call netrw#LocalBrowseCheck(path)
        else
          call netrw#Call('NetrwBrowse', a:islocal, path)
        endif
      finally
        let g:netrw_chgwin = previous
        let g:netrw_browse_split = split
      endtry
      return ''
    endfunction
  ]])
  -- Override TreeSqueeze each time netrw installs its tree mappings.
  vim.g.Netrw_UserMaps = vim.list_extend(vim.g.Netrw_UserMaps or {}, {
    { "<CR>", "NvimNetrwEnter" },
    { "<S-CR>", "NvimNetrwOpen" },
    { "<Right>", "NvimNetrwOpen" },
  })
end




vim.keymap.set({'n', 't'}, '<F4>', function()
  if vim.bo.buftype == 'terminal' then
    vim.cmd('close')
  else
    vim.cmd('botright 12split | terminal')
    vim.cmd('startinsert') 
  end
end, { desc = "Toggle bottom console" })

vim.api.nvim_create_autocmd("TermOpen", {
  group = vim.api.nvim_create_augroup("custom-term-open", { clear = true }),
  callback = function()
    vim.opt_local.number = false
    vim.opt_local.relativenumber = false
  end,
})

vim.keymap.set('t', '<Esc>', [[<C-\><C-n>]], { desc = "Salir del modo terminal" })


vim.g.mapleader = " "

local function shorten_statusline_label(label, width)
  if width <= 0 then
    return ""
  end
  if vim.fn.strdisplaywidth(label) <= width then
    return label
  end

  local prefix = width > 4 and (label:find("/", 1, true) and ".../" or "...") or ""
  local remaining = width - #prefix
  for slash in label:gmatch("()/") do
    local suffix = label:sub(slash + 1)
    if vim.fn.strdisplaywidth(suffix) <= remaining then
      return prefix .. suffix
    end
  end
  local basename = label:match("([^/]+)/?$")
  if basename and vim.fn.strdisplaywidth(basename) <= width then
    return basename
  end

  local suffix = ""
  for start = vim.fn.strchars(label) - 1, 0, -1 do
    local candidate = vim.fn.strcharpart(label, start)
    if vim.fn.strdisplaywidth(candidate) > remaining then
      break
    end
    suffix = candidate
  end
  return prefix .. suffix
end

local git_diff_stats = {}
local git_diff_jobs = {}

local function statusline_git_counts(added, removed)
  local counts, format = {}, {}
  if added > 0 then
    counts[#counts + 1] = "+" .. added
    format[#format + 1] = "%#StatuslineGitAdded#" .. counts[#counts] .. "%*"
  end
  if removed > 0 then
    counts[#counts + 1] = "-" .. removed
    format[#format + 1] = "%#StatuslineGitRemoved#" .. counts[#counts] .. "%*"
  end
  if #counts == 0 then
    return "", 0
  end
  return "  " .. table.concat(format, " "), 2 + #table.concat(counts, " ")
end

-- A private index lets Git count new files without staging anything in the repository.
local remote_targets = {}
local ranges, requests, targets = {}, {}, {}
local function baseline(root)
  return ranges[root] and ranges[root].base or "HEAD"
end

local function git_async(root, args, done, input)
  local output = {}
  local job = vim.fn.jobstart(args, {
    cwd = root, stdout_buffered = true,
    on_stdout = function(_, lines)
      if lines[#lines] == "" then table.remove(lines) end
      output = lines
    end,
    on_exit = function(_, code) done(code, output) end,
  })
  if job <= 0 then done(1, {}) return end
  if input then
    vim.fn.chansend(job, input)
    vim.fn.chanclose(job, "stdin")
  end
  return job
end

local function publish_range(root, range)
  requests[root] = nil
  ranges[root] = range
  git_diff_stats[root] = nil
  vim.schedule(function()
    vim.api.nvim_exec_autocmds("User", { pattern = "GitRangeChanged", data = root })
    vim.cmd("redrawstatus")
  end)
end

-- Keep the inclusive boundary pinned even when new commits arrive.
local resolve_range_command = [[
set -e
if [ "$1" = pr ]; then
  git merge-base HEAD "$2"
elif [ "$1" = remote ]; then
  git rev-parse --verify "$2^{commit}"
else
  git merge-base --is-ancestor "$2" HEAD
  parent=$(git rev-parse --verify -q "$2^1") || {
    test "$(git rev-parse --is-shallow-repository)" = false || exit 1
    parent=$(git hash-object -t tree --stdin </dev/null)
  }
  printf '%s\n' "$parent"
  git rev-list --first-parent --count "$2..HEAD"
fi
]]

local function choose_range(root, item, refreshing)
  if not item then return publish_range(root, nil) end
  local token = {}
  requests[root] = token
  git_async(root, { "sh", "-c", resolve_range_command, "git-range", item.kind, item.ref }, function(code, out)
    if requests[root] ~= token then return end
    requests[root] = nil
    if code ~= 0 or not out[1] then
      if refreshing then publish_range(root, nil) end
      vim.notify("Cannot compare against " .. item.ref .. ". Check the base or available history.", vim.log.levels.WARN)
      return
    end
    local range = { kind = item.kind, ref = item.ref, base = out[1] }
    if item.kind == "remote" then
      range.label = "Remote → " .. item.ref:gsub("^refs/remotes/", "")
    elseif item.kind == "pr" then
      range.label = "PR → " .. item.ref:gsub("^refs/heads/", ""):gsub("^refs/remotes/", "")
    else
      range.count = tonumber(out[2]) + 1
      range.label = "+" .. range.count .. (range.count == 1 and " commit" or " commits")
    end
    local old = ranges[root]
    if not old or old.kind ~= range.kind or old.base ~= range.base or old.label ~= range.label or old.ref ~= range.ref then
      publish_range(root, range)
    end
  end)
end


local git_diff_command = [[
set -eu
export LC_ALL=C GIT_OPTIONAL_LOCKS=0
base=$(git rev-parse --verify -q "$1") || base=$(git hash-object -t tree --stdin </dev/null)
if [ -n "$(git ls-files --others --exclude-standard | head -n 1)" ]; then
  index=$(git rev-parse --path-format=absolute --git-path index)
  objects=$(git rev-parse --path-format=absolute --git-path objects)
  scratch=$(mktemp -d)
  trap 'rm -rf -- "$scratch"' EXIT

  if [ -f "$index" ]; then
    cp -- "$index" "$scratch/index"
  fi
  mkdir -p -- "$scratch/objects/info"
  printf '%s\n' "$objects" > "$scratch/objects/info/alternates"
  export GIT_INDEX_FILE="$scratch/index" GIT_OBJECT_DIRECTORY="$scratch/objects"
  git -c core.splitIndex=false -c core.fsmonitor=false add --intent-to-add --all -- .
fi
git ls-tree -r -d --name-only -z "$base"
printf '\000'
git diff --raw --numstat -z --no-ext-diff --no-textconv "$base" --
]]

local function netrw_directory(buf)
  return vim.bo[buf].filetype == "netrw" and vim.b[buf].netrw_curdir or nil
end

local git_directories = {}
local git_branches = {}
local git_repository_command = [[
git rev-parse --show-toplevel || exit "$?"
git symbolic-ref --quiet HEAD || printf '\n'
]]

local function git_directory(buf)
  if not vim.api.nvim_buf_is_valid(buf) or vim.bo[buf].buftype ~= "" and vim.bo[buf].filetype ~= "netrw" then
    return nil
  end
  local directory = netrw_directory(buf)
  if directory then
    if not directory:find("://", 1, true) then
      directory = directory:gsub("/+$", "")
      return directory ~= "" and directory or "/"
    end
    return nil
  end
  local filename = vim.api.nvim_buf_get_name(buf)
  if filename ~= "" and not filename:find("://", 1, true) then
    return vim.fs.dirname(filename)
  end
end

local function statusline_worktree(buf)
  buf = vim.b[buf].git_preview_source or buf
  if not vim.api.nvim_buf_is_valid(buf) then return "" end
  local repository = git_directories[git_directory(buf)]
  return repository and repository.worktree or ""
end

-- Keep subprocesses outside the statusline and share a lookup among its consumers.
local function resolve_git_repository(directory, refresh, callback)
  if not directory then
    callback("")
    return
  end
  local repository = git_directories[directory]
  if not repository then
    repository = {}
    git_directories[directory] = repository
  end
  if repository.waiting then
    table.insert(repository.waiting, callback)
    return
  end
  if repository.worktree ~= nil and not refresh then
    callback(repository.worktree)
    return
  end

  repository.waiting = { callback }
  local function complete(worktree, branch)
    local waiting = repository.waiting
    repository.worktree, repository.waiting = worktree, nil
    if worktree ~= "" then
      if git_branches[worktree] and git_branches[worktree] ~= branch then
        remote_targets[worktree] = nil
        publish_range(worktree, nil)
      end
      git_branches[worktree] = branch
    end
    for _, notify in ipairs(waiting) do
      notify(worktree)
    end
    vim.cmd("redrawstatus")
  end

  -- A new file can be in a directory that has yet to be created.
  local workdir = directory
  while workdir and vim.fn.isdirectory(workdir) == 0 do
    local parent = vim.fs.dirname(workdir)
    workdir = parent ~= workdir and parent or nil
  end
  if not workdir or vim.fn.executable("git") ~= 1 then
    complete("", "")
    return
  end
  local job = vim.fn.jobstart({ "sh", "-c", git_repository_command }, {
    cwd = workdir,
    stdout_buffered = true,
    on_stdout = function(_, output)
      local worktree, branch = table.concat(output, "\n"):match("^(.*)\n([^\n]*)\n$")
      complete(worktree or "", branch and branch:match("^refs/heads/(.+)$") or "")
    end,
  })
  if job <= 0 then
    complete("", "")
  end
end

local netrw_git_marks = vim.api.nvim_create_namespace("NetrwGitDiff")
local netrw_git_labels = { N = "NetrwGitNew", M = "NetrwGitModified", D = "NetrwGitDeleted" }
local netrw_git_columns = {}
local explorer_trees = {}
local expanded, collapsed = {}, {}

local netrw_git_statuscolumn = "%{%v:lua.nvim_netrw_git_column()%}"
local netrw_git_field_groups = { "NetrwGitAdded", "NetrwGitRemoved", "NetrwGitFolder" }

function _G.nvim_netrw_git_column()
  local column = netrw_git_columns[vim.api.nvim_get_current_buf()]
  if column then
    return (vim.v.virtnum == 0 and column.rows[vim.v.lnum]) or column.blank
  end
  return ""
end

local function clear_netrw_git_column(win)
  if win and vim.wo[win].statuscolumn == netrw_git_statuscolumn then
    vim.wo[win].statuscolumn = ""
  end
end

local function measure_netrw_git_fields(entries, compact)
  local widths = { 0, 0, 0 }
  for _, entry in ipairs(entries) do
    local info = entry.info
    local folder = ""
    if info.changed then
      folder = info.changed .. (compact and "f" or (info.changed == 1 and " file" or " files"))
    end
    entry.fields = {
      info.added > 0 and ("+" .. info.added) or "",
      info.removed > 0 and ("-" .. info.removed) or "",
      folder,
    }
    for i, field in ipairs(entry.fields) do
      if field ~= "" then
        widths[i] = math.max(widths[i], #field + 1)
      end
    end
  end
  return widths, widths[1] + widths[2] + widths[3]
end

local function netrw_git_column_format(chunks)
  local formatted = {}
  for i, chunk in ipairs(chunks) do
    formatted[i] = chunk[2] and ("%#" .. chunk[2] .. "#" .. chunk[1] .. "%*") or chunk[1]
  end
  return table.concat(formatted)
end

local netrw_lists = {}
local netrw_bar = "%{%v:lua.nvim_explorer_bar()%}"
local actions = { "A", "F", "R", "D" }

local function explorer_buttons(win, width)
  local tree = explorer_trees[vim.api.nvim_win_get_buf(win)]
  if not tree or width < 4 then return "", width end
  local selected = tree.paths[vim.api.nvim_win_get_cursor(win)[1]]
  local compact = width < (vim.w[win].git_counts and 17 or 12)
  local buttons = {}
  for i, key in ipairs(actions) do
    local label = compact and key or "[" .. key .. "]"
    if i > 2 and not selected then
      buttons[i] = "%#Comment#" .. label .. "%*"
    else
      local group = key == "D" and "ExplorerTrash" or "RangeButton"
      buttons[i] = "%#" .. group .. "#%" .. i .. "@v:lua.nvim_explorer_action@" .. label .. "%T%*"
    end
    width = width - #label
  end
  return table.concat(buttons), width
end

function _G.nvim_explorer_bar()
  local win = vim.api.nvim_get_current_win()
  local width = vim.api.nvim_win_get_width(win)
  local directory = netrw_directory(vim.api.nvim_win_get_buf(win)) or ""
  local folder = vim.fn.strtrans(vim.fn.fnamemodify(directory, ":t"))
  local function title(room)
    return shorten_statusline_label(folder, room - 1):gsub("%%", "%%%%") .. "/"
  end
  local counts = vim.w[win].git_counts
  local tools, room_left = explorer_buttons(win, width)
  width = room_left
  if not counts then return (width >= 3 and title(width - 1) or "") .. "%=" .. tools end

  local filtered = vim.w[win].git_only_changes
  local label = filtered and "[Only modified]" or "[All files]"
  local digits = #tostring(counts.M) + #tostring(counts.N) + #tostring(counts.D)
  local room = width - digits - 6
  if room < #label then label = filtered and "[Changes]" or "[All]" end
  if room < #label then label = filtered and "[Mod]" or "[All]" end
  local button = "%=" .. tools
  if width >= #label then button = button .. "%#RangeButton#%@v:lua.nvim_explorer_toggle@" .. label .. "%T%*" end
  if room < #label then return button end

  local summary = netrw_git_column_format({
    { counts.M .. "M ", "NetrwGitModified" },
    { counts.N .. "A ", "NetrwGitNew" },
    { counts.D .. "D", "NetrwGitDeleted" },
  })
  local available = room - #label - 2
  local prefix = available >= 6 and (title(available) .. "  ") or ""
  return prefix .. summary .. button
end

-- Keep the original listing until netrw rebuilds it (navigation, sorting or refresh).
local function explorer_lines(buf, first)
  local saved = netrw_lists[buf]
  if saved and saved.tick == vim.api.nvim_buf_get_changedtick(buf) and saved.first == first then
    return saved.lines
  end
  netrw_lists[buf] = nil
  return vim.api.nvim_buf_get_lines(buf, first, -1, false)
end

local function set_explorer_lines(buf, win, first, lines, visible)
  local api = vim.api
  local wanted = visible or lines
  if not vim.deep_equal(wanted, api.nvim_buf_get_lines(buf, first, -1, false)) then
    local cursor = api.nvim_win_get_cursor(win)
    local selected = api.nvim_buf_get_lines(buf, cursor[1] - 1, cursor[1], false)[1]
    local opts = vim.bo[buf]
    local readonly, modifiable = opts.readonly, opts.modifiable
    opts.readonly, opts.modifiable = false, true
    api.nvim_buf_set_lines(buf, first, -1, false, wanted)
    opts.modified, opts.modifiable, opts.readonly = false, modifiable, readonly
    if cursor[1] > first and wanted[cursor[1] - first] ~= selected then
      for i, line in ipairs(wanted) do
        if line == selected then
          api.nvim_win_set_cursor(win, { first + i, cursor[2] })
          break
        end
      end
    end
  end
  netrw_lists[buf] = visible and { lines = lines, first = first, tick = api.nvim_buf_get_changedtick(buf) } or nil
end

-- Keep netrw's root listing and tree paths. Only enumerate visible branches.
local function explorer_tree(win, root, stats)
  local dict = vim.w[win].netrw_treedict or {}
  local top = dict[root] or dict[root .. "/"]
  if not top then return end
  local open, paths = {}, {}
  local lines = { "../", vim.fn.fnamemodify(root, ":t") .. "/" }
  local function append(parent, names, indent, raw)
    local seen = {}
    for _, name in ipairs(names) do
      if name ~= "../" and name ~= "./" then
        lines[#lines + 1] = indent .. name
        local path = parent:gsub("/+$", "") .. "/" .. (raw and raw[name] or name:gsub("/$", ""))
        -- Netrw appends classification marks to root entries.
        if not raw and path:match("[*@=|]$") and not vim.loop.fs_lstat(path) then
          path = path:sub(1, -2)
        end
        paths[#lines] = path
        if seen[name] then
          -- Two names can render identically after escaping or classification.
          paths[seen[name]], paths[#lines] = nil, nil
        end
        seen[name] = #lines
        if name:sub(-1) == "/" then
          local show = expanded[path]
          if stats then show = stats.folders[path] and not collapsed[path] end
          if show then
            local children, originals = {}, {}
            for child, kind in vim.fs.dir(path) do
              local suffix = kind == "directory" and "/" or kind == "link" and "@" or ""
              local label = vim.fn.strtrans(child) .. suffix
              children[#children + 1] = label
              originals[label] = child
            end
            table.sort(children, function(a, b)
              local ad, bd = a:sub(-1) == "/", b:sub(-1) == "/"
              if ad ~= bd then return ad end
              return a < b
            end)
            open[path] = children
            append(path, children, indent .. "| ", originals)
          end
        end
      end
    end
  end
  append(root, top, "| ")
  local listing = vim.tbl_extend("force", open, { [root] = top })
  if not vim.deep_equal(dict, listing) then vim.w[win].netrw_treedict = listing end
  return lines, open, paths
end

local explorer_maps
local function render_netrw_git(buf, worktree)
  vim.api.nvim_buf_clear_namespace(buf, netrw_git_marks, 0, -1)
  netrw_git_columns[buf] = nil
  local previous = explorer_trees[buf]
  explorer_trees[buf] = nil
  local stats = git_diff_stats[worktree]
  local directory = netrw_directory(buf)
  local win = vim.fn.win_findbuf(buf)[1]
  if not win then return end
  local first = math.max(0, (vim.w[win].netrw_bannercnt or 1) - 1)
  vim.w[win].git_counts = nil
  vim.wo[win].winbar = netrw_bar
  if not directory or directory:find("://", 1, true) then
    if netrw_lists[buf] then set_explorer_lines(buf, win, first, explorer_lines(buf, first)) end
    clear_netrw_git_column(win)
    return
  end
  local style = vim.w[win].netrw_liststyle or vim.g.netrw_liststyle or 0
  if style ~= 0 and style ~= 3 then
    clear_netrw_git_column(win)
    return
  end

  local tree = style == 3
  local root = (tree and (vim.w[win].netrw_treetop or directory) or directory):gsub("/+$", "")
  if root == "" then root = "/" end
  if stats then
    vim.w[win].git_counts = stats.folders[root] and stats.folders[root].counts or { M = 0, N = 0, D = 0 }
  end
  local filtered = stats and vim.w[win].git_only_changes
  local lines, open, layout, paths
  if tree then
    lines, open, paths = explorer_tree(win, root, filtered and stats)
    if not lines then return end
    layout = { dirs = { [first + 1] = vim.fs.dirname(root), [first + 2] = root }, open = open, root = root }
    explorer_trees[buf] = layout
    layout.paths, layout.rows = {}, {}
    vim.wo[win].cursorline = true
    explorer_maps(buf)
  else
    lines = explorer_lines(buf, first)
  end
  stats = stats or { folders = {}, files = {}, deleted = {} }
  local visible = filtered and {} or nil
  local parents = { [0] = root }
  local entries = {}
  local function add_deleted(folder, row, indent)
    for _, file in ipairs(stats.deleted[folder] or {}) do
      entries[#entries + 1] = { row = row, name = indent .. vim.fn.strtrans(file.name), info = file }
    end
  end

  for row, line in ipairs(lines) do
    local name = line:gsub("\t -->.*$", "")
    local depth, indent = 0, ""
    if tree then
      while name:sub(1, 2) == "| " or name:sub(1, 4) == "│ " do
        local length = name:sub(1, 2) == "| " and 2 or 4
        indent, name = indent .. name:sub(1, length), name:sub(length + 1)
        depth = depth + 1
      end
    end
    local parent = parents[depth]
    if parent and name ~= "./" and name ~= "../" then
      local line_number = first + (visible and #visible or row - 1)
      local path = parent:gsub("/+$", "") .. "/" .. name
      local info
      if name:sub(-1) == "/" then
        local folder = tree and depth == 0 and root or path:sub(1, -2)
        parents[depth + 1] = folder
        info = stats.folders[folder]
        if layout and depth > 0 and (not filtered or info) then
          layout.dirs[line_number + 1] = folder
        end
        if tree and (depth == 0 or open[folder] or open[folder .. "/"]) then
          add_deleted(folder, line_number, indent .. (indent:sub(-2) == "| " and "| " or "│ "))
        end
      else
        path = paths and paths[row] or path
        info = stats.files[path]
        if not info and path:match("[*@]$") then
          local unmarked = stats.files[path:sub(1, -2)]
          if unmarked and not vim.loop.fs_lstat(path) then
            info = unmarked
          end
        end
      end
      if layout and paths[row] and (not filtered or info) then
        layout.paths[line_number + 1] = paths[row]
        layout.rows[paths[row]] = line_number + 1
      end
      if visible and (info or (tree and depth == 0)) then table.insert(visible, line) end
      if info and info.kind ~= "D" then
        entries[#entries + 1] = { row = line_number, info = info }
      end
    elseif visible then
      table.insert(visible, line)
    end
  end
  local cursor = vim.api.nvim_win_get_cursor(win)[1]
  local selected = layout and previous and previous.root == root and previous.paths[cursor]
  if tree or visible or netrw_lists[buf] then set_explorer_lines(buf, win, first, lines, visible) end
  if layout and previous and previous.pending and previous.root == root and previous.pending.row == cursor then
    local pending = previous.pending
    if layout.rows[pending.path] then
      selected = pending.path
    elseif pending.stats == stats then
      layout.pending = pending
    end
  end
  if selected then
    while not layout.rows[selected] and selected ~= root and selected ~= "/" do
      selected = vim.fs.dirname(selected)
    end
    vim.api.nvim_win_set_cursor(win, { layout.rows[selected] or first + 2, 0 })
  end
  if not tree then
    -- Keep deletions near the top, below the first navigable netrw row.
    -- Virtual lines at the end can fall below the last reachable line.
    add_deleted(root, math.min(first, vim.api.nvim_buf_line_count(buf) - 1), "")
  end

  if #entries == 0 then
    clear_netrw_git_column(win)
    return
  end

  local win_width = vim.api.nvim_win_get_width(win)
  -- Neovim 0.9 truncates status columns past 20 cells.
  local column_limit = math.min(20, math.floor(win_width * 0.65))
  local left, right = "│ ", " │ "
  local widths, field_width = measure_netrw_git_fields(entries, false)
  if 6 + field_width > column_limit then
    right = "│ "
  end
  if 5 + field_width > column_limit then
    left, right = "│", "│ "
    widths, field_width = measure_netrw_git_fields(entries, true)
    if 4 + field_width > math.min(20, win_width - 5) then
      widths, field_width = { 0, 0, 0 }, 0
    end
  end
  local column = { rows = {}, blank = netrw_git_column_format({
    { left, "NetrwGitBorder" }, { string.rep(" ", field_width + 1) }, { right, "NetrwGitBorder" },
  }) }
  local deleted_rows = {}
  for _, entry in ipairs(entries) do
    local info = entry.info
    local chunks = { { left, "NetrwGitBorder" }, { info.kind or " ", netrw_git_labels[info.kind] } }
    for i, width in ipairs(widths) do
      if width > 0 then
        local field = entry.fields[i]
        chunks[#chunks + 1] = { string.rep(" ", width - #field) .. field, netrw_git_field_groups[i] }
      end
    end
    chunks[#chunks + 1] = { right, "NetrwGitBorder" }
    if entry.name then
      chunks[#chunks + 1] = { entry.name, "NetrwGitDeletedName" }
      deleted_rows[entry.row] = deleted_rows[entry.row] or {}
      table.insert(deleted_rows[entry.row], chunks)
    else
      column.rows[entry.row + 1] = netrw_git_column_format(chunks)
    end
  end
  netrw_git_columns[buf] = column
  vim.wo[win].statuscolumn = netrw_git_statuscolumn
  for row, virtual_lines in pairs(deleted_rows) do
    vim.api.nvim_buf_set_extmark(buf, netrw_git_marks, row, 0, {
      virt_lines = virtual_lines,
      virt_lines_leftcol = true,
    })
  end
end

function _G.nvim_explorer_toggle(_, _, button)
  if button ~= "l" then return end
  local win = vim.fn.getmousepos().winid
  if not vim.api.nvim_win_is_valid(win) or vim.wo[win].winbar ~= netrw_bar or not vim.w[win].git_counts then return end
  local buf = vim.api.nvim_win_get_buf(win)
  vim.w[win].git_only_changes = not vim.w[win].git_only_changes
  render_netrw_git(buf, statusline_worktree(buf))
  vim.cmd("redrawstatus")
end

local function parse_git_diff(output, worktree)
  -- Job callbacks encode NUL bytes within each line as newlines.
  local bytes = table.concat(vim.tbl_map(function(line)
    return line:gsub("\n", "\0")
  end, output), "\n")
  local records = bytes:gmatch("([^%z]*)%z")
  local prefix = worktree:gsub("/+$", "") .. "/"
  local tracked_folders = { [prefix:sub(1, -2)] = true }
  for path in records do
    if path == "" then
      break
    end
    tracked_folders[prefix .. path] = true
  end

  local files, added, removed = {}, 0, 0
  for record in records do
    if record:sub(1, 1) == ":" then
      local status = record:match(" ([A-Z])%d*$")
      local path = records()
      if status == "R" or status == "C" then
        path = records()
      end
      if status and path then
        local kind = (status == "A" or status == "C") and "N" or (status == "D" and "D" or "M")
        files[prefix .. path] = { kind = kind, added = 0, removed = 0 }
      end
    else
      local insertions, deletions, path = record:match("^([%d%-]+)\t([%d%-]+)\t(.*)$")
      if path == "" then
        records()
        path = records()
      end
      local file = path and files[prefix .. path]
      if file then
        file.added, file.removed = tonumber(insertions) or 0, tonumber(deletions) or 0
        added, removed = added + file.added, removed + file.removed
      end
    end
  end
  return files, added, removed, tracked_folders
end

local function netrw_folder_stats(files, worktree, tracked_folders)
  local folders, deleted = {}, {}
  local root = worktree:gsub("/+$", "")
  local existing_folders = { [root] = true }
  local deleted_folders = {}
  local function folder_exists(path)
    if existing_folders[path] == nil then
      local stat = vim.loop.fs_lstat(path)
      existing_folders[path] = stat ~= nil and stat.type == "directory"
    end
    return existing_folders[path]
  end

  for path, file in pairs(files) do
    local parent, name = path:match("^(.*)/([^/]+)$")
    if file.kind == "D" then
      local visible_parent, missing = parent, nil
      while not folder_exists(visible_parent) do
        missing = visible_parent
        visible_parent, name = visible_parent:match("^(.*)/([^/]+)$")
      end
      deleted[visible_parent] = deleted[visible_parent] or {}
      if missing then
        local group = deleted_folders[missing]
        if not group then
          group = { name = name .. "/", kind = "D", changed = 0, added = 0, removed = 0 }
          deleted_folders[missing] = group
          table.insert(deleted[visible_parent], group)
        end
        group.changed = group.changed + 1
        group.added = group.added + file.added
        group.removed = group.removed + file.removed
      else
        table.insert(deleted[parent], { name = name, kind = file.kind, added = file.added, removed = file.removed })
      end
    end
    while parent and #parent >= #root do
      local total = folders[parent] or {
        counts = { M = 0, N = 0, D = 0 },
        kind = not tracked_folders[parent] and "N" or nil,
        changed = 0,
        added = 0,
        removed = 0,
      }
      total.counts[file.kind] = total.counts[file.kind] + 1
      total.changed = total.changed + 1
      total.added = total.added + file.added
      total.removed = total.removed + file.removed
      folders[parent] = total
      parent = parent:match("^(.*)/")
    end
  end
  for _, entries in pairs(deleted) do
    table.sort(entries, function(a, b) return a.name < b.name end)
  end
  return folders, deleted
end

local function netrw_refresh_new_folders(win, directory, parents)
  local style = vim.w[win].netrw_liststyle or vim.g.netrw_liststyle or 0
  local reload = parents[directory:gsub("/+$", "")]
  if style == 3 and not reload then
    for folder in pairs(vim.w[win].netrw_treedict or {}) do
      if parents[folder:gsub("/+$", "")] then
        reload = true
        break
      end
    end
  end
  if reload then
    vim.api.nvim_win_call(win, function()
      vim.fn["netrw#Call"]("NetrwRefresh", 1, directory)
    end)
  end
end

local function refresh_worktree_diff(worktree, refresh)
  if worktree == "" then
    return
  end
  local pending = git_diff_jobs[worktree]
  if pending and pending.base == baseline(worktree) then
    pending.refresh = pending.refresh or refresh
    return
  end

  local request = { base = baseline(worktree) }
  git_diff_jobs[worktree] = request
  local job = vim.fn.jobstart({ "sh", "-c", git_diff_command, "git-stats", request.base }, {
    cwd = worktree,
    stdout_buffered = true,
    on_stdout = function(_, output)
      if git_diff_jobs[worktree] ~= request or request.base ~= baseline(worktree) then return end
      git_diff_jobs[worktree] = nil

      local files, added, removed, tracked_folders = parse_git_diff(output, worktree)
      local folders, deleted = netrw_folder_stats(files, worktree, tracked_folders)
      local previous = git_diff_stats[worktree]
      local new_folder_parents = {}
      if previous then
        for folder, info in pairs(folders) do
          if info.kind == "N" and not previous.folders[folder] then
            new_folder_parents[folder:match("^(.*)/")] = true
          end
        end
      end
      local format, width = statusline_git_counts(added, removed)
      git_diff_stats[worktree] = {
        files = files,
        folders = folders,
        deleted = deleted,
        width = width,
        format = format,
      }
      for _, win in ipairs(vim.api.nvim_list_wins()) do
        local buf = vim.api.nvim_win_get_buf(win)
        local directory = netrw_directory(buf)
        if directory and statusline_worktree(buf) == worktree then
          netrw_refresh_new_folders(win, directory, new_folder_parents)
          render_netrw_git(vim.api.nvim_win_get_buf(win), worktree)
        end
      end
      vim.cmd("redrawstatus")
      if request.refresh then
        refresh_worktree_diff(worktree)
      end
    end,
  })
  if job <= 0 then
    git_diff_jobs[worktree] = nil
  end
end

local function refresh_git_diff(buf, refresh)
  local directory = git_directory(buf)
  resolve_git_repository(directory, refresh, function(worktree)
    if git_directory(buf) ~= directory then
      return
    end
    if netrw_directory(buf) then
      render_netrw_git(buf, worktree)
    end
    refresh_worktree_diff(worktree, refresh)
  end)
end

local statusline_git = vim.api.nvim_create_augroup("StatuslineGit", { clear = true })
vim.api.nvim_create_autocmd({ "VimEnter", "BufEnter", "BufFilePost", "BufWritePost" }, {
  group = statusline_git,
  callback = function(args)
    refresh_git_diff(args.buf, args.event == "BufWritePost")
  end,
})
local git_refresh_events = { "FocusGained", "ShellCmdPost", "TermClose" }
vim.api.nvim_create_autocmd("User", {
  group = statusline_git, pattern = "GitRangeChanged",
  callback = function(args) refresh_worktree_diff(args.data, true) end,
})
vim.api.nvim_create_autocmd(git_refresh_events, {
  group = statusline_git,
  callback = function()
    for root, item in pairs(ranges) do
      if not requests[root] then choose_range(root, item, true) end
    end
    local seen = {}
    for _, win in ipairs(vim.api.nvim_list_wins()) do
      local buf = vim.api.nvim_win_get_buf(win)
      if not seen[buf] then
        seen[buf] = true
        refresh_git_diff(buf, true)
      end
    end
  end,
})
-- Defer cursor changes until the mouse expression mapping releases textlock.
local function click_tree_row(pos, open)
  local api = vim.api
  local buf = api.nvim_win_get_buf(pos.winid)
  if pos.winrow == 1 or pos.line == 0 or vim.fn.screenpos(pos.winid, pos.line, 1).row ~= pos.screenrow then
    return ""
  end
  vim.schedule(function()
    if not api.nvim_win_is_valid(pos.winid) or api.nvim_win_get_buf(pos.winid) ~= buf then return end
    api.nvim_set_current_win(pos.winid)
    api.nvim_win_set_cursor(pos.winid, { pos.line, 0 })
    if open then _G.nvim_enter_entry(open) end
  end)
  return ""
end

do
  local api, uv = vim.api, vim.loop
  local function warn(message)
    vim.notify(message, vim.log.levels.WARN)
  end

  local function inside(name, path)
    return name == path or vim.startswith(name, path .. "/")
  end

  local function update_folders(state, path, dest)
    local moved = {}
    for folder in pairs(state) do
      if inside(folder, path) then
        if dest then moved[dest .. folder:sub(#path + 1)] = true end
        state[folder] = nil
      end
    end
    for folder in pairs(moved) do state[folder] = true end
  end

  local function change_entry(key)
    local buf = api.nvim_get_current_buf()
    local tree = explorer_trees[buf]
    if not tree then return end
    local view = vim.fn.winsaveview()
    local path = tree.paths[view.lnum]
    local create = key == "A" or key == "F"
    if not create and not path then return end
    local parent = path and vim.fs.dirname(path) or tree.root
    if create and tree.dirs[view.lnum] and path then parent = path end
    local dest, affected = nil, {}
    if not create then
      for _, b in ipairs(api.nvim_list_bufs()) do
        local name = api.nvim_buf_get_name(b)
        if vim.bo[b].buftype == "" and inside(name, path) then
          if vim.bo[b].modified then return warn("Save changes first in " .. name) end
          affected[b] = name
        end
      end
    end
    if key == "D" then
      if vim.fn.executable("gio") ~= 1 then return warn("Trash unavailable (gio missing)") end
      if vim.fn.confirm("Move to Trash?\n" .. path, "&Cancel\n&Trash", 1) ~= 2 then return end
    else
      local labels = { A = "New file", F = "New folder", R = "Rename" }
      local name = vim.fn.input({ prompt = labels[key] .. " in " .. parent .. ": ",
        default = key == "R" and vim.fs.basename(path) or "", cancelreturn = "" })
      if name == "" then return end
      if name == "." or name == ".." or name:find("[/%c]") then return warn("Enter a single valid name") end
      dest = parent:gsub("/+$", "") .. "/" .. name
      if key == "R" and dest == path then return end
      if uv.fs_lstat(dest) then return warn("Already exists: " .. dest) end
      for _, b in ipairs(api.nvim_list_bufs()) do
        if api.nvim_buf_is_loaded(b) and inside(api.nvim_buf_get_name(b), dest) then
          return warn("Buffer already exists for " .. dest)
        end
      end
    end

    local last = api.nvim_buf_line_count(buf)
    local ok, err
    if key == "D" then
      local output = vim.fn.system({ "gio", "trash", "--", path })
      if vim.v.shell_error ~= 0 then return warn("Trash failed: " .. output) end
    elseif key == "R" then
      ok, err = uv.fs_rename(path, dest)
    elseif key == "F" then
      ok, err = uv.fs_mkdir(dest, 493)
    else
      ok, err = uv.fs_open(dest, "wx", 420)
      if ok then uv.fs_close(ok) end
    end
    if err then return warn(err) end

    if create then
      expanded[parent], collapsed[parent] = true, nil
    else
      update_folders(expanded, path, dest)
      update_folders(collapsed, path, dest)
      for b, name in pairs(affected) do
        if dest then
          api.nvim_buf_set_name(b, dest .. name:sub(#path + 1))
        else
          for _, w in ipairs(vim.fn.win_findbuf(b)) do
            api.nvim_win_set_buf(w, api.nvim_create_buf(true, false))
          end
          api.nvim_buf_delete(b, {})
        end
      end
    end

    vim.fn["netrw#Call"]("NetrwRefresh", 1, tree.root)
    buf = api.nvim_get_current_buf()
    render_netrw_git(buf, statusline_worktree(buf))
    local current = explorer_trees[buf]
    if current then
      local row = current.rows[dest]
      if not dest then
        for _, step in ipairs({ 1, -1 }) do
          for i = view.lnum + step, step == 1 and last or 1, step do
            local sibling = tree.paths[i]
            if sibling and vim.fs.dirname(sibling) == parent and current.rows[sibling] then
              row = current.rows[sibling]
              break
            end
          end
          if row then break end
        end
      end
      view.lnum, view.col = row or current.rows[parent] or 2, 0
      vim.fn.winrestview(view)
      if dest and not row and vim.w.git_only_changes then
        current.pending = { row = view.lnum, path = dest, stats = git_diff_stats[statusline_worktree(buf)] }
      end
    end
    refresh_git_diff(buf, true)
    vim.cmd("redrawstatus")
  end

  function _G.nvim_explorer_action(index, _, button)
    local win = vim.fn.getmousepos().winid
    if button ~= "l" or win == 0 or vim.wo[win].winbar ~= netrw_bar then return end
    vim.schedule(function()
      if not api.nvim_win_is_valid(win) then return end
      api.nvim_set_current_win(win)
      change_entry(actions[index])
    end)
  end

  local function select_only()
    local pos = vim.fn.getmousepos()
    if pos.winid == 0 then return "<C-LeftMouse>" end
    local buf = api.nvim_win_get_buf(pos.winid)
    if not explorer_trees[buf] then return "<C-LeftMouse>" end
    return click_tree_row(pos)
  end
  vim.keymap.set("n", "<C-LeftMouse>", select_only, { expr = true })
  vim.keymap.set("n", "<C-2-LeftMouse>", select_only, { expr = true })
  explorer_maps = function(buf)
    for _, key in ipairs(actions) do
      vim.keymap.set("n", key, function() change_entry(key) end, { buffer = buf, nowait = true })
    end
    vim.keymap.set("n", "<Del>", function() change_entry("D") end, { buffer = buf, nowait = true })
    -- Prevent netrw's visual-mode permanent delete from bypassing Trash.
    for _, key in ipairs({ "D", "<Del>", "R" }) do
      vim.keymap.set("x", key, "<Esc>", { buffer = buf, nowait = true })
    end
    vim.keymap.set("n", "<C-LeftMouse>", select_only, { buffer = buf, expr = true })
  end
end

-- Older VTE terminals send CR for both Enter and Shift+Enter. On local
-- X11 only, sample the modifier state when handling a folder's Enter.
local function explorer_shift()
  if not vim.env.VTE_VERSION or vim.env.XDG_SESSION_TYPE ~= "x11"
    or not vim.env.DISPLAY or vim.env.SSH_CONNECTION or vim.env.TMUX then return false end
  local ok, held = pcall(function()
    local ffi = require("ffi")
    local x11 = ffi.load("libX11.so.6")
    if not pcall(ffi.typeof, "JNvimXkbState") then
      ffi.cdef[[
      typedef struct {
        unsigned char group, locked_group;
        unsigned short base_group, latched_group;
        unsigned char mods, base_mods, latched_mods, locked_mods, compat_state;
        unsigned char grab_mods, compat_grab_mods, lookup_mods, compat_lookup_mods;
        unsigned short ptr_buttons;
      } JNvimXkbState;
      void *XOpenDisplay(const char *);
      int XCloseDisplay(void *);
      int XkbGetState(void *, unsigned int, JNvimXkbState *);
      ]]
    end
    local display = x11.XOpenDisplay(nil)
    if display == nil then return false end
    local state = ffi.new("JNvimXkbState[1]")
    local status = x11.XkbGetState(display, 0x100, state)
    x11.XCloseDisplay(display)
    return status == 0 and state[0].mods % 2 == 1
  end)
  return ok and held
end

-- Parent navigation always changes the root. Regular folders toggle in place.
function _G.nvim_enter_entry(change_root)
  local buf = vim.api.nvim_get_current_buf()
  local tree = explorer_trees[buf]
  if not tree then return false end
  local row = vim.fn.line(".")
  local path = tree.dirs[row]
  if not path then
    local file = tree.paths[row]
    if not file then return false end
    local target = _G.nvim_netrw_target(1, file, true)
    if target > 0 then vim.api.nvim_set_current_win(vim.fn.win_getid(target)) end
    vim.cmd("edit " .. vim.fn.fnameescape(file))
    return true
  end
  if path == tree.root then return true end
  if change_root ~= 0 or path == vim.fs.dirname(tree.root) or explorer_shift() then
    vim.w.netrw_treetop = path
    vim.w.netrw_treedict = nil
    vim.fn["netrw#LocalBrowseCheck"](path)
  else
    if vim.w.git_only_changes and vim.w.git_counts then
      collapsed[path] = tree.open[path] and true or nil
    else
      expanded[path] = not tree.open[path] or nil
    end
    render_netrw_git(buf, statusline_worktree(buf))
    vim.cmd("redrawstatus")
  end
  return true
end

local function explorer_folder(pos)
  if pos.winid == 0 or pos.line == 0 or pos.winrow == 1 then return end
  local tree = explorer_trees[vim.api.nvim_win_get_buf(pos.winid)]
  local path = tree and tree.dirs[pos.line]
  if path and vim.fn.screenpos(pos.winid, pos.line, 1).row == pos.screenrow then
    return path, tree
  end
end

-- Use the same file target as Enter, leaving winbar clicks to Neovim.
local function explorer_selection(pos, double)
  if pos.winid == 0 or pos.line == 0 then return end
  local buf = vim.api.nvim_win_get_buf(pos.winid)
  local directory = netrw_directory(buf)
  if directory and not directory:find("://", 1, true)
    and pos.line >= (vim.w[pos.winid].netrw_bannercnt or 1)
    and pos.wincol <= vim.api.nvim_win_get_width(pos.winid) then
    if explorer_trees[buf] then
      -- Native clicks in the Git column can leave the cursor in the editor.
      return click_tree_row(pos, double and 1 or 0)
    end
    return "<LeftMouse><Cmd>call NvimNetrwEnter(1)<CR>"
  end
end

-- Netrw binds right-click to removal. Route clicks by the window under
-- the pointer, even when the editor has keyboard focus.
local function explorer_right_click()
  local pos = vim.fn.getmousepos()
  if pos.winid == 0 or vim.bo[vim.api.nvim_win_get_buf(pos.winid)].filetype ~= "netrw" then
    return "<RightMouse>"
  end
  if explorer_folder(pos) then return explorer_selection(pos, true) or "" end
  return ""
end

vim.keymap.set("n", "<RightMouse>", explorer_right_click, { expr = true })
local function explorer_mouse(buf)
  vim.keymap.set("n", "<RightMouse>", explorer_right_click, { buffer = buf, expr = true })
  vim.keymap.set("x", "<RightMouse>", "<Esc>", { buffer = buf })
  if vim.g.netrw_mousemaps ~= 1 then return end
  local function mouse(fallback, double)
    local pos = vim.fn.getmousepos()
    if pos.winid ~= 0 and pos.winrow == 1 and vim.wo[pos.winid].winbar ~= "" then
      return "<LeftMouse>"
    end
    return explorer_selection(pos, double) or fallback
  end
  local opts = { buffer = buf, expr = true }
  vim.keymap.set("n", "<LeftMouse>", function() return mouse("<Plug>NetrwLeftmouse") end, opts)
  vim.keymap.set("n", "<2-LeftMouse>", function() return mouse("<Plug>Netrw2Leftmouse", true) end, opts)
end

vim.api.nvim_create_autocmd("FileType", {
  group = statusline_git,
  pattern = "netrw",
  callback = function(args)
    vim.schedule(function()
      if vim.api.nvim_buf_is_loaded(args.buf) then
        explorer_mouse(args.buf)
        refresh_git_diff(args.buf)
      end
    end)
  end,
})
vim.api.nvim_create_autocmd("WinResized", {
  group = statusline_git,
  callback = function()
    for _, win in ipairs(vim.v.event.windows) do
      local buf = vim.api.nvim_win_get_buf(win)
      if netrw_directory(buf) then
        render_netrw_git(buf, statusline_worktree(buf))
      end
    end
  end,
})
vim.api.nvim_create_autocmd("BufWinEnter", {
  group = statusline_git,
  callback = function(args)
    if vim.bo[args.buf].filetype ~= "netrw" then
      if vim.wo.winbar == netrw_bar then vim.wo.winbar = "" end
      clear_netrw_git_column(vim.api.nvim_get_current_win())
    end
  end,
})
vim.api.nvim_create_autocmd("BufWipeout", {
  group = statusline_git,
  callback = function(args)
    explorer_trees[args.buf] = nil
    netrw_lists[args.buf] = nil
    netrw_git_columns[args.buf] = nil
  end,
})

-- GitHub metadata is optional. Only query it when opening the menu.
local pull_requests = {}
local function pr_number(root, ref)
  local pr = pull_requests[root]
  if not pr or pr.branch ~= git_branches[root] or not pr.number then return end
  if ref == "refs/remotes/origin/" .. pr.base or ref == "refs/heads/" .. pr.base then
    return "#" .. pr.number
  end
end

local function lookup_pr(root, redraw)
  local branch, cached = git_branches[root], pull_requests[root]
  if not branch or branch == "" or vim.fn.executable("gh") == 0 then return end
  if cached and cached.branch == branch and os.time() - cached.checked < 60 then return end
  local request = { branch = branch, checked = os.time() }
  pull_requests[root] = request
  git_async(root, { "env", "GH_PROMPT_DISABLED=1", "gh", "pr", "view", "--json",
    "number,state,baseRefName,headRefName" }, function(code, out)
    if code ~= 0 or pull_requests[root] ~= request or git_branches[root] ~= branch then return end
    local ok, pr = pcall(vim.json.decode, table.concat(out))
    if ok and type(pr) == "table" and pr.state == "OPEN" and pr.headRefName == branch then
      request.number, request.base = pr.number, pr.baseRefName
      redraw()
      vim.cmd("redrawstatus")
    end
  end)
end

-- The menu owns its mappings and scratch buffer only while open.
local range_menu
function _G.nvim_range_click(_, _, button)
  if button ~= "l" or range_menu then return end
  local api = vim.api
  local root = statusline_worktree(api.nvim_get_current_buf())
  if root == "" then return end
  local width = math.min(76, vim.o.columns - 2)
  local height = math.min(13, vim.o.lines - vim.o.cmdheight - 4)
  if width < 18 or height < 3 then return end
  local buf = api.nvim_create_buf(false, true)
  vim.bo[buf].bufhidden = "wipe"
  local row = vim.o.lines - vim.o.cmdheight - 1
  local col = math.max(0, math.min(vim.o.columns - width - 2, vim.fn.getmousepos().screencol - math.floor(width / 2)))
  local win = api.nvim_open_win(buf, true, {
    relative = "editor", anchor = "SW", row = row, col = col,
    width = width, height = height, border = "rounded", style = "minimal",
    title = " Compare ", title_pos = "left",
  })
  range_menu = win
  vim.wo[win].winhighlight = "Normal:RangeMenu,FloatBorder:RangeBorder,FloatTitle:RangeAccent,CursorLine:RangeFocus"
  vim.wo[win].wrap = false
  vim.wo[win].cursorline = true
  vim.wo[win].scrolloff = 0
  local ns = api.nvim_create_namespace("GitRangeMenu")
  local colors = api.nvim_create_namespace("GitRangeColors")
  local entries, commits, branches = {}, {}, false
  local loading, more = false, true
  local local_row = 3
  local upstream, remote, tip, tracking
  local active = ranges[root]
  local function alive() return range_menu == win and api.nvim_win_is_valid(win) end
  local function close()
    if alive() then api.nvim_win_close(win, true) end
  end
  api.nvim_create_autocmd("WinClosed", {
    pattern = tostring(win), once = true, callback = function() range_menu = nil end,
  })
  api.nvim_create_autocmd("BufLeave", { buffer = buf, once = true, callback = function() vim.schedule(close) end })
  local function menu_label(text, room)
    local limit = math.min(40, math.max(0, room))
    if vim.fn.strdisplaywidth(text) <= limit then return text end
    if limit <= 3 then return string.rep(".", limit) end
    local prefix = vim.fn.strcharpart(text, 0, limit - 3)
    while vim.fn.strdisplaywidth(prefix) > limit - 3 do
      prefix = vim.fn.strcharpart(prefix, 0, vim.fn.strchars(prefix) - 1)
    end
    return prefix .. "..."
  end
  local function draw()
    if not alive() then return end
    local lines = {}
    local cursor = api.nvim_win_get_cursor(win)[1]
    for i, entry in ipairs(entries) do
      local selected
      if branches then
        local target = targets[root]
        if branches == "remote" then target = remote end
        selected = entry.ref and entry.ref == target
      elseif active then
        selected = entry.kind == active.kind and entry.ref == active.ref
      else
        selected = i == local_row
      end
      local label = entry.text
      entry.marker = nil
      if branches and entry.ref then
        entry.marker = entry.ref == upstream and "↑ " or nil
        local prefix = (entry.marker or "") .. (entry.local_branch and "local  " or "")
        entry.marker_col = 0
        label = prefix .. menu_label(label, width - 2 - vim.fn.strdisplaywidth(prefix))
      elseif entry.kind == "commit" then
        local room = width - 2 - #entry.prefix
        if entry.ref == tip then
          entry.marker = "← " .. menu_label(remote:sub(14), room - 4 - math.min(40, math.floor(room / 2)))
          room = room - vim.fn.strdisplaywidth(entry.marker)
        end
        label = entry.prefix .. menu_label(entry.text, room - (entry.marker and 2 or 0))
        if entry.marker then
          label = label .. string.rep(" ", math.max(0, room + #entry.prefix - vim.fn.strdisplaywidth(label)))
          entry.marker_col = #label
          label = label .. entry.marker
        end
      end
      lines[i] = (selected and "✓ " or "  ") .. label
    end
    vim.bo[buf].modifiable = true
    api.nvim_buf_set_lines(buf, 0, -1, false, lines)
    vim.bo[buf].modifiable = false
    api.nvim_buf_clear_namespace(buf, colors, 0, -1)
    for i, line in ipairs(lines) do
      local prefix = line:match("^✓ ") or "  "
      if prefix ~= "  " then api.nvim_buf_add_highlight(buf, colors, "RangeSelected", i-1, 0, #prefix) end
      if entries[i].marker then
        local start = #prefix + entries[i].marker_col
        api.nvim_buf_add_highlight(buf, colors, "DiagnosticInfo", i-1, start, start + #entries[i].marker)
      end
      if not branches and i < local_row then
        api.nvim_buf_add_highlight(buf, colors, "RangeAccent", 0, #prefix, -1)
      elseif not branches and i > local_row then
        api.nvim_buf_add_highlight(buf, colors, "RangeAccent", i-1, #prefix, #prefix + 4)
        api.nvim_buf_add_highlight(buf, colors, "RangeMuted", i-1, #prefix + 5, #prefix + 12)
      end
    end
    api.nvim_win_set_cursor(win, { math.min(cursor, #lines), 0 })
  end
  local function highlight()
    if not alive() then return end
    api.nvim_buf_clear_namespace(buf, ns, 0, -1)
    if branches then return end
    local row = api.nvim_win_get_cursor(win)[1]
    if row > local_row + 1 then
      api.nvim_buf_set_extmark(buf, ns, local_row, 0, { end_row = row - 1, hl_group = "RangeIncluded", hl_eol = true })
    end
  end
  local function page()
    if loading or not more or branches then return end
    loading = true
    git_async(root, { "git", "log", "--first-parent", "--skip=" .. #commits, "-50", "--format=%H %s",
      commits[1] and commits[1].ref or "HEAD", "--" }, function(code, out)
      if not alive() then return end
      loading, more = false, code == 0 and #out == 50
      if branches or code ~= 0 then return end
      for _, line in ipairs(out) do
        local ref, subject = line:match("^(%x+) (.*)$")
        if ref then
          local prefix = string.format("+%-3d %s  ", #commits + 1, ref:sub(1, 7))
          local entry = { ref = ref, kind = "commit", prefix = prefix,
            text = vim.fn.strtrans(subject) }
          table.insert(commits, entry)
          table.insert(entries, entry)
        end
      end
      draw()
      if active and active.count and active.count <= #commits and api.nvim_win_get_cursor(win)[1] == local_row then
        api.nvim_win_set_cursor(win, { active.count + local_row, 0 })
      end
      highlight()
    end)
  end
  local function target_entry(kind)
    local target, label = remote, "Remote"
    if kind == "pr" then
      target = targets[root]
      local number = pr_number(root, target)
      label = number and width >= 28 and ("Full PR " .. number) or "Full PR"
    elseif tracking and width >= 24 + vim.fn.strdisplaywidth(tracking) then
      label = label .. " " .. tracking
    end
    local name = target and target:gsub("^refs/heads/", ""):gsub("^refs/remotes/", "") or "Choose base"
    local size = vim.fn.strdisplaywidth(label)
    name = menu_label(name, width - size - 6) .. " ›"
    local col = width - vim.fn.strdisplaywidth(name)
    return { text = label .. string.rep(" ", col - size - 2) .. name, ref = target, kind = kind, col = col }
  end
  local function main()
    branches = false
    entries = { target_entry("pr"), target_entry("remote"), { text = "Local changes" } }
    vim.list_extend(entries, commits)
    draw()
    local row = local_row
    if active then
      row = active.count and active.count + local_row or (active.kind == "remote" and 2 or 1)
    end
    api.nvim_win_set_cursor(win, { math.min(#entries, row), 0 })
    highlight()
    page()
  end
  local function bases(kind)
    branches = kind
    entries = {}
    local args = { "git", "for-each-ref", "--format=%(refname)", "refs/remotes" }
    if kind == "pr" then table.insert(args, "refs/heads") end
    git_async(root, args, function(_, refs)
      if not alive() or branches ~= kind then return end
      entries = { { text = "‹ Back" } }
      for _, ref in ipairs(refs) do
        if not ref:match("/HEAD$") then
          table.insert(entries, { text = ref:gsub("^refs/heads/", ""):gsub("^refs/remotes/", ""),
            local_branch = ref:match("^refs/heads/"), ref = ref })
        end
      end
      draw()
      api.nvim_win_set_cursor(win, { 1, 0 })
      highlight()
    end)
  end
  local function select_row(row, col)
    local item = entries[row]
    if not item then return end
    if branches then
      if row == 1 then return main() end
      if branches == "remote" then
        remote_targets[root] = item.ref ~= upstream and item.ref or nil
      else
        targets[root] = item.ref
      end
      item.kind = branches
    elseif item.col and (not item.ref or col > item.col) then
      return bases(item.kind)
    end
    close()
    choose_range(root, item.ref and item or nil)
  end
  local function map(key, fn) vim.keymap.set("n", key, fn, { buffer = buf, silent = true }) end
  map("<Esc>", close)
  map("q", close)
  map("<CR>", function() select_row(api.nvim_win_get_cursor(win)[1], 0) end)
  map("<Right>", function()
    if not branches and entries[1] then bases(api.nvim_win_get_cursor(win)[1] == 2 and "remote" or "pr") end
  end)
  map("<Left>", function() if branches then main() end end)
  map("<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    if pos.winid ~= win then return close() end
    select_row(pos.line, pos.wincol)
  end)
  map("<MouseMove>", function()
    local pos = vim.fn.getmousepos()
    if pos.winid == win and entries[pos.line] then api.nvim_win_set_cursor(win, { pos.line, 0 }) end
  end)
  api.nvim_create_autocmd({ "CursorMoved", "WinScrolled" }, {
    buffer = buf, callback = function()
      if not alive() then return end
      highlight()
      if vim.fn.line("w$", win) >= #entries - 5 then page() end
    end,
  })
  lookup_pr(root, function()
    if alive() and not branches and entries[1] then
      entries[1] = target_entry("pr")
      draw()
      highlight()
    end
  end)
  git_async(root, { "sh", "-c", [[
    git symbolic-ref -q refs/remotes/origin/HEAD || echo
    git rev-parse --symbolic-full-name --verify -q '@{upstream}' || echo
  ]] }, function(_, refs)
    if not alive() or branches then return end
    targets[root] = targets[root] or (refs[1] ~= "" and refs[1] or nil)
    upstream = refs[2] and refs[2]:match("^refs/remotes/.+")
    remote = remote_targets[root] or upstream
    if remote then
      -- Selection, commit prefix, subject, gap and arrow precede the remote name.
      local needed = 2 + 14 + 40 + 2 + 2 + vim.fn.strdisplaywidth(menu_label(remote:sub(14), 40))
      if needed > width then
        width = math.min(needed, vim.o.columns - 2)
        api.nvim_win_set_config(win, { relative = "editor", row = row, anchor = "SW",
          col = math.min(col, vim.o.columns - width - 2), width = width })
      end
    end
    main()
    if not remote then return end
    git_async(root, { "sh", "-c", [[
      tip=$(git rev-parse --verify -q "$1^{commit}") || exit 1
      echo "$tip"
      git rev-list --left-right --count "HEAD...$tip"
    ]], "git-remote", remote }, function(_, out)
      if not alive() then return end
      tip = out[1]
      local ahead, behind = (out[2] or ""):match("(%d+)%s+(%d+)")
      if ahead then tracking = "↑" .. ahead .. " ↓" .. behind end
      if not branches then
        entries[2] = target_entry("remote")
        draw()
        highlight()
      end
    end)
  end)
end


function _G.nvim_statusline_left()
  local buf = vim.api.nvim_get_current_buf()
  local filename = vim.fn.expand("%")
  if filename == "" then
    filename = "[No Name]"
  end

  local worktree = statusline_worktree(buf)
  local branch = git_branches[worktree] or ""
  local stats = git_diff_stats[worktree]
  local file = stats and vim.bo.buftype == "" and vim.bo.filetype ~= "netrw"
    and stats.files[vim.api.nvim_buf_get_name(buf)]
  local file_counts, file_width = "", 0
  if file then
    file_counts, file_width = statusline_git_counts(file.added, file.removed)
  end

  local display_width = vim.fn.strdisplaywidth
  local width = vim.o.laststatus == 3 and vim.o.columns or vim.api.nvim_win_get_width(0)
  local flags = vim.api.nvim_eval_statusline("%h%m%r", {}).width
  local available = width - vim.api.nvim_eval_statusline("%l:%c %P", {}).width - 1
  local selector = ""
  if worktree ~= "" and available >= 8 then
    local range = ranges[worktree]
    local label = range and range.label or "Local changes"
    if range and range.kind == "pr" then
      local number = pr_number(worktree, range.ref)
      if number then label = "PR " .. number end
    end
    label = " " .. shorten_statusline_label(label, math.min(32, available - 6)) .. " ▾ "
    available = available - display_width(label)
    selector = " %#RangeButton#%@v:lua.nvim_range_click@" .. label:gsub("%%", "%%%%") .. "%T%*"
    available = available - 1
  end
  if file_width > available then
    if file_width > 0 and file_width - 2 <= available then
      file_counts, file_width = file_counts:sub(3), file_width - 2
    else
      file_counts, file_width = "", 0
    end
  end
  available = available - file_width

  local branch_segment = ""
  local separator = branch ~= "" and "   ↳ " or ""
  local repo_counts, repo_width = stats and stats.format or "", stats and stats.width or 0
  local minimum_label_width = branch ~= "" and 2 or 1
  if available < repo_width + display_width(separator) + minimum_label_width then
    separator = branch ~= "" and " ↳ " or ""
  end
  local separator_width = display_width(separator)
  if repo_width > 0 and available < repo_width + separator_width + minimum_label_width then
    repo_counts, repo_width = repo_counts:sub(2), repo_width - 1
  end
  local branch_budget = repo_width + separator_width + minimum_label_width
  if repo_width > 0 and available == branch_budget - 1 and file_counts:sub(1, 2) == "  " then
    file_counts, available = file_counts:sub(2), available + 1
  end
  local show_branch = available >= branch_budget
  if flags > 0 and available - flags - 1 >= (show_branch and branch_budget or 1) then
    available = available - flags - 1
  else
    flags = 0
  end
  if show_branch then
    available = available - repo_width - separator_width
    if branch ~= "" then
      local basename = filename:match("([^/]+)/?$") or filename
      local filename_share = math.min(available - 1, display_width(filename),
        math.max(display_width(basename), math.floor(available * 2 / 3)))
      local label = shorten_statusline_label(branch, available - filename_share)
      branch_segment = separator .. label:gsub("%%", "%%%%")
      available = available - display_width(label)
    end
    branch_segment = branch_segment .. repo_counts
  end

  return "%<" .. shorten_statusline_label(filename, available):gsub("%%", "%%%%")
    .. (flags > 0 and " %h%m%r" or "") .. file_counts .. branch_segment .. selector
end

vim.opt.laststatus = 3
vim.opt.statusline = "%{%v:lua.nvim_statusline_left()%}%=%l:%c %P"

local git_baseline_command = [[
missing_file() {
  [ "$2" = gutter ] || return 0
  if git check-ignore -q -- "$1"; then return 5; fi
  if git --literal-pathspecs ls-files --error-unmatch -- "$1" >/dev/null 2>&1; then return 0; fi
  return 4
}
head=$(git rev-parse --verify -q "$3") || {
  result=$?
  if [ "$result" = 1 ]; then missing_file "$@"; exit "$?"; fi
  exit "$result"
}
entry=$(git --literal-pathspecs ls-tree --full-tree --format='%(objectmode) %(objectname)' "$head" -- "$1") || exit "$?"
case "$entry" in
  '') missing_file "$@" ;;
  100644\ *|100755\ *) set -- $entry; exec git cat-file blob "$2" ;;
  *) exit 3 ;;
esac
]]

local function is_git_file(buf)
  return vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].buftype == "" and vim.bo[buf].filetype ~= "netrw"
    and vim.api.nvim_buf_get_name(buf) ~= ""
end

local function read_git_baseline(worktree, path, mode, callback)
  local code, output
  local function complete()
    if code ~= nil and output ~= nil then
      callback(code, output)
    end
  end
  local job = vim.fn.jobstart({ "sh", "-c", git_baseline_command, "nvim-git-baseline", path, mode, baseline(worktree) }, {
    cwd = worktree,
    stdout_buffered = true,
    on_stdout = function(_, lines)
      output = table.concat(vim.tbl_map(function(line)
        return line:gsub("\n", "\0")
      end, lines), "\n")
      complete()
    end,
    on_exit = function(_, status)
      code = status
      complete()
    end,
  })
  if job > 0 then
    return job
  end
  callback(job, "")
end

local function git_buffer_diff(buf, before)
  local options = vim.bo[buf]
  local encoding = options.fileencoding
  if encoding ~= "" and encoding ~= "utf-8" and before ~= "" then
    local ok, converted = pcall(vim.fn.iconv, before, encoding, "utf-8")
    if ok and converted ~= "" then
      before = converted
    end
  end
  before = before:gsub("^\239\187\191", ""):gsub("\r\n", "\n")
  if options.fileformat == "mac" then
    before = before:gsub("\r", "\n")
  end
  if options.binary or before:find("\0", 1, true) then
    return nil
  end

  local current = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
  for _, line in ipairs(current) do
    if line:find("[%z\n]") then
      return nil
    end
  end
  local after = table.concat(current, "\n")
  if options.endofline and vim.api.nvim_buf_get_offset(buf, #current) >= 0 then
    after = after .. "\n"
  end
  local hunks = vim.diff(before, after, { result_type = "indices", algorithm = "histogram" })
  return hunks, before, after, current
end

local function stop_git_timer(state)
  if state.timer and not state.timer:is_closing() then
    state.timer:stop()
    state.timer:close()
  end
  state.timer = nil
end

-- Git change signs for ordinary file buffers.
do
  local api = vim.api
  local namespace = api.nvim_create_namespace("GitGutter")
  local buffers = {}
  local generation = 0

  local function render_signs(buf, state)
    api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
    if state.baseline == nil then
      return
    end
    local hunks = git_buffer_diff(buf, state.baseline)
    local function sign(row, symbol, highlight)
      api.nvim_buf_set_extmark(buf, namespace, row - 1, 0, {
        sign_text = symbol,
        sign_hl_group = highlight,
        priority = 6,
      })
    end
    for _, hunk in ipairs(hunks or {}) do
      local _, old_count, start, count = unpack(hunk)
      if count == 0 then
        sign(math.max(start, 1), start == 0 and "▔" or "▁", "GitGutterDelete")
      else
        local highlight = old_count == 0 and "GitGutterAdd" or "GitGutterChange"
        for row = start, start + count - 1 do
          local symbol = state.untracked and "┆" or "┃"
          if row == start + count - 1 and old_count > count then
            symbol = "~"
          end
          sign(row, symbol, highlight)
        end
      end
    end
  end

  local function forget_buffer(buf)
    local state = buffers[buf]
    if state then
      buffers[buf] = nil
      stop_git_timer(state)
      if state.job then
        vim.fn.jobstop(state.job)
      end
    end
  end

  local function load_signs(buf, refresh)
    if not is_git_file(buf) then
      return
    end
    local filename = api.nvim_buf_get_name(buf)
    local previous = buffers[buf]
    if previous and previous.filename == filename and previous.generation == generation and not refresh then
      return
    end
    forget_buffer(buf)
    if previous and previous.filename ~= filename then
      api.nvim_buf_clear_namespace(buf, namespace, 0, -1)
    end

    local state = { filename = filename, generation = generation }
    buffers[buf] = state
    resolve_git_repository(git_directory(buf), refresh, function(worktree)
      if buffers[buf] ~= state or not is_git_file(buf) then
        return
      end
      local root = worktree:gsub("/+$", "") .. "/"
      local stat = vim.loop.fs_lstat(filename)
      if worktree == "" or not vim.startswith(filename, root) or (stat and stat.type ~= "file") then
        render_signs(buf, state)
        return
      end
      state.job = read_git_baseline(worktree, filename:sub(#root + 1), "gutter", function(code, output)
        if buffers[buf] == state and is_git_file(buf) then
          state.job = nil
          state.untracked = code == 4
          state.baseline = (code == 0 or state.untracked) and output or nil
          render_signs(buf, state)
        end
      end)
    end)
  end

  local group = api.nvim_create_augroup("GitGutter", { clear = true })
  api.nvim_create_autocmd({ "BufReadPost", "BufNewFile", "BufEnter", "BufFilePost" }, {
    group = group,
    callback = function(args)
      load_signs(args.buf)
    end,
  })
  api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP", "BufWritePost" }, {
    group = group,
    callback = function(args)
      local state = buffers[args.buf]
      if not state or state.baseline == nil then
        if args.event == "BufWritePost" then
          load_signs(args.buf, true)
        end
        return
      end
      stop_git_timer(state)
      state.timer = vim.defer_fn(function()
        state.timer = nil
        if buffers[args.buf] == state and is_git_file(args.buf) then
          render_signs(args.buf, state)
        end
      end, 100)
    end,
  })
  api.nvim_create_autocmd("User", {
    group = group, pattern = "GitRangeChanged",
    callback = function(args)
      generation = generation + 1
      for _, win in ipairs(api.nvim_list_wins()) do
        local buf = api.nvim_win_get_buf(win)
        if statusline_worktree(buf) == args.data then load_signs(buf, true) end
      end
    end,
  })
  api.nvim_create_autocmd(git_refresh_events, {
    group = group,
    callback = function()
      generation = generation + 1
      for _, win in ipairs(api.nvim_list_wins()) do
        local buf = api.nvim_win_get_buf(win)
        if not buffers[buf] or buffers[buf].generation ~= generation then
          load_signs(buf, true)
        end
      end
    end,
  })
  api.nvim_create_autocmd("BufUnload", {
    group = group,
    callback = function(args)
      forget_buffer(args.buf)
    end,
  })
end

-- Inline blame always follows HEAD, independently of the diff range.
do
  local api = vim.api
  local group = api.nvim_create_augroup("GitInlineBlame", { clear = true })
  local ns = api.nvim_create_namespace("GitInlineBlame")
  local enabled, active, cache = true, nil, {}

  local function colors()
    api.nvim_set_hl(0, "GitBlameAuthor", { fg = "#686e78" })
    api.nvim_set_hl(0, "GitBlameText", { fg = "#505660" })
  end
  colors()
  api.nvim_create_autocmd("ColorScheme", { group = group, callback = colors })

  local function relative_time(timestamp)
    local age = os.time() - timestamp
    for _, unit in ipairs({
      { 31536000, "year" }, { 2592000, "month" }, { 86400, "day" },
      { 3600, "hour" }, { 60, "minute" },
    }) do
      if age >= unit[1] then
        local n = math.floor(age / unit[1])
        return n .. " " .. unit[2] .. (n == 1 and "" or "s") .. " ago"
      end
    end
    return "just now"
  end

  local function parse(lines)
    if not lines[1] then return end
    if lines[1]:match("^0+ ") then return {} end
    local entry = {}
    for _, line in ipairs(lines) do
      local key, value = line:match("^(%S+) (.*)")
      if key == "author" then entry.author = value end
      if key == "author-time" then entry.time = tonumber(value) end
      if key == "summary" then entry.subject = value:gsub("%c", " ") end
    end
    if entry.author and entry.time and entry.subject then return entry end
  end

  local function display(state, entry)
    local width = vim.fn.strdisplaywidth
    local room = api.nvim_win_get_width(0) - vim.fn.getwininfo(state.win)[1].textoff
      - width(api.nvim_get_current_line()) - 4
    if room < 3 then return end
    local author = entry.author or ""
    local text = "Uncommitted changes"
    if entry.author then
      text = author .. " · " .. relative_time(entry.time) .. " · " .. entry.subject
    end

    local suffix = ""
    if width(text) > room then
      suffix = "..."
      text = vim.fn.strcharpart(text, 0, room - #suffix)
      while width(text) > room - #suffix do
        text = vim.fn.strcharpart(text, 0, vim.fn.strchars(text) - 1)
      end
      text = text:gsub("%s+$", "")
    end
    local chunks = {
      { "    " .. text:sub(1, #author), "GitBlameAuthor" },
      { text:sub(#author + 1) .. suffix, "GitBlameText" },
    }
    api.nvim_buf_set_extmark(state.buf, ns, state.row - 1, 0, { virt_text = chunks, virt_text_pos = "eol" })
  end

  local function current(state)
    return active == state and api.nvim_get_current_win() == state.win
      and api.nvim_get_current_buf() == state.buf and api.nvim_get_mode().mode == "n"
      and api.nvim_win_get_cursor(0)[1] == state.row and api.nvim_buf_get_changedtick(0) == state.tick
  end

  local function lookup(state)
    if not current(state) then return end
    local dir = git_directory(state.buf)
    local path = api.nvim_buf_get_name(state.buf)
    if not dir or vim.fn.isdirectory(dir) == 0 or vim.fn.foldclosed(state.row) >= 0 then return end
    if api.nvim_buf_line_count(0) == 1 and api.nvim_get_current_line() == "" then return end
    state.job = git_async(dir, { "git", "rev-parse", "--verify", "HEAD" }, function(code, out)
      if not current(state) then return end
      state.job = nil
      if code ~= 0 then return end
      if cache.path ~= path or cache.buf ~= state.buf or cache.tick ~= state.tick or cache.head ~= out[1] then
        cache = { path = path, buf = state.buf, tick = state.tick, head = out[1], order = {} }
      end
      local row = state.row
      if cache[row] then return display(state, cache[row]) end

      local lines = api.nvim_buf_get_lines(0, 0, -1, false)
      local eol = vim.bo.fileformat == "dos" and "\r\n" or "\n"
      local input = table.concat(lines, eol) .. (vim.bo.endofline and eol or "")
      if vim.bo.bomb then input = "\239\187\191" .. input end
      state.job = git_async(dir, {
        "git", "blame", "--line-porcelain", "-L", row .. ",+1", "--contents", "-", "--", vim.fs.basename(path),
      }, function(status, output)
        if not current(state) then return end
        state.job = nil
        if status ~= 0 then return end
        local entry = parse(output)
        if not entry then return end
        if #cache.order == 64 then cache[table.remove(cache.order, 1)] = nil end
        table.insert(cache.order, row)
        cache[row] = entry
        display(state, entry)
      end, input)
    end)
  end

  local function clear()
    local state = active
    active = nil
    if not state then return end
    stop_git_timer(state)
    if state.job then pcall(vim.fn.jobstop, state.job) end
    if api.nvim_buf_is_loaded(state.buf) then api.nvim_buf_clear_namespace(state.buf, ns, 0, -1) end
  end

  local function refresh()
    clear()
    local buf, win = api.nvim_get_current_buf(), api.nvim_get_current_win()
    if not enabled or api.nvim_get_mode().mode ~= "n" or not is_git_file(buf) or vim.bo.binary
      or vim.wo.diff or vim.fn.win_gettype() ~= "" or api.nvim_win_get_config(win).relative ~= "" then return end
    local state = { buf = buf, win = win, row = api.nvim_win_get_cursor(win)[1], tick = api.nvim_buf_get_changedtick(buf) }
    active = state
    state.timer = vim.defer_fn(function() lookup(state) end, 300)
  end

  api.nvim_create_autocmd({ "BufLeave", "WinLeave", "InsertEnter", "FocusLost" }, { group = group, callback = clear })
  api.nvim_create_autocmd({ "BufEnter", "WinEnter", "CursorMoved", "TextChanged", "ModeChanged",
    "BufWritePost", "BufFilePost", "WinResized" }, { group = group, callback = refresh })
  api.nvim_create_autocmd(git_refresh_events, { group = group, callback = refresh })
  vim.keymap.set({ "n", "i", "v" }, "<F8>", function()
    enabled = not enabled
    refresh()
    vim.notify("Inline blame " .. (enabled and "enabled" or "disabled"))
  end, { desc = "Toggle inline Git blame" })
end

local search_mouse, search_hint
-- Live Git diff for the active file.
do
  local api = vim.api
  local previews = {}
  local bar = "%{%v:lua.nvim_diff_bar()%}"
  local function update_bar(win)
    local view = previews[api.nvim_win_get_tabpage(win)]
    local buf = api.nvim_win_get_buf(win)
    local show = is_git_file(buf) or (view and buf == view.buf)
    local opts = vim.wo[win]
    if show and opts.winbar == "" then
      opts.winbar = bar
    elseif not show and opts.winbar == bar then
      opts.winbar = ""
    end
  end
  local marks = api.nvim_create_namespace("GitDiffPreview")
  local padding_marks = api.nvim_create_namespace("GitDiffPreviewPadding")
  local applied_padding = {}
  local function update_source_decorations(buf)
    if not buf or not api.nvim_buf_is_loaded(buf) then
      return
    end
    local windows = vim.fn.win_findbuf(buf)
    local padding, highlights, width
    -- These marks are buffer-local in Neovim 0.9. Keep them out of other views of the file.
    if #windows == 1 then
      for _, view in pairs(previews) do
        if view.source == buf and view.source_win == windows[1] then
          padding = view.padding
          highlights = view.highlights
          width = api.nvim_win_get_width(view.source_win)
          break
        end
      end
    end
    local applied = applied_padding[buf]
    if (not applied and not padding) or (applied and applied.padding == padding and applied.width == width) then
      return
    end
    applied_padding[buf] = padding and { padding = padding, width = width } or nil
    api.nvim_buf_clear_namespace(buf, padding_marks, 0, -1)
    if not padding then
      return
    end

    -- Virtual text starts after the gutter and clips at the window edge.
    local deletion_gap = { { string.rep(" ", width), "GitPreviewSourceRemoved" } }
    for _, block in ipairs(padding) do
      local blank = {}
      for i, line in ipairs(block.lines) do
        blank[i] = line[1][2] == "GitPreviewRemoved" and deletion_gap or { { "" } }
      end
      api.nvim_buf_set_extmark(buf, padding_marks, block.row, 0, {
        virt_lines = blank,
        virt_lines_above = block.above,
        strict = false,
      })
    end
    for row, group in pairs(highlights or {}) do
      if group == "GitPreviewAdded" then
        api.nvim_buf_set_extmark(buf, padding_marks, row - 1, 0, {
          line_hl_group = "GitPreviewSourceAdded",
          strict = false,
        })
      end
    end
  end

  local function highlight_preview_row(view)
    if not view.highlights then return end
    local row = api.nvim_win_get_cursor(view.source_win)[1]
    if row == view.cursor_row then return end
    -- Neovim 0.9 only displays one line highlight per row. Restore the
    -- previous row's diff color before changing the new row's highlight.
    local old = view.cursor_row
    if old then
      if view.highlights[old] then
        api.nvim_buf_set_extmark(view.buf, marks, old - 1, 0, {
          id = view.line_marks[old], line_hl_group = view.highlights[old],
        })
      else
        api.nvim_buf_del_extmark(view.buf, marks, view.line_marks[old])
        view.line_marks[old] = nil
      end
      view.cursor_row = nil
    end
    if row > api.nvim_buf_line_count(view.buf) then return end
    view.line_marks[row] = api.nvim_buf_set_extmark(view.buf, marks, row - 1, 0, {
      id = view.line_marks[row],
      line_hl_group = view.highlights[row] and "GitPreviewCursorAdded" or "GitPreviewCursor",
    })
    view.cursor_row = row
  end

  local function sync_preview_scroll(view)
    local source_win = view.source_win
    if not view.virtual or not source_win or not api.nvim_win_is_valid(source_win)
      or api.nvim_win_get_buf(source_win) ~= view.source then
      return
    end
    highlight_preview_row(view)
    local source = api.nvim_win_call(source_win, vim.fn.winsaveview)
    api.nvim_win_call(view.win, function()
      local preview = vim.fn.winsaveview()
      if preview.topline ~= source.topline or preview.topfill ~= source.topfill or preview.lnum ~= source.lnum
        or preview.skipcol ~= source.skipcol then
        vim.fn.winrestview({ topline = source.topline, topfill = source.topfill, lnum = source.lnum, skipcol = source.skipcol })
      end
    end)
  end

  local function text_width(win)
    return math.max(1, api.nvim_win_get_width(win) - vim.fn.getwininfo(win)[1].textoff)
  end

  -- virtcol includes the cells used by linebreak, showbreak and breakindent.
  -- Measure the last character, since the cursor after it can wrap again.
  local function heights(win, lines, width)
    return api.nvim_win_call(win, function()
      local result = {}
      for row, line in ipairs(lines) do
        result[row] = 1
        if line ~= "" then
          result[row] = math.max(1, math.ceil(vim.fn.virtcol({ row, #line }) / width))
        end
      end
      return result
    end)
  end

  -- Virtual lines clip at the window edge. Split removed text at display
  -- cell boundaries, preferring whitespace and keeping combining marks.
  local function wrap_removed(block, width)
    local wrapped = {}
    for _, chunks in ipairs(block.lines) do
      local text, group = unpack(chunks[1])
      local chars = vim.fn.split(text, [[\zs]])
      local first, prefix = 1, ""
      while first <= #chars do
        local cells, last, space = vim.fn.strdisplaywidth(prefix), first - 1, nil
        for i = first, #chars do
          local size = vim.fn.strdisplaywidth(chars[i], cells)
          if cells + size > width and i > first then break end
          cells, last = cells + size, i
          if chars[i]:match("%s") and cells > 2 then space = i end
        end
        if last < #chars and space then last = space end
        local part = prefix .. table.concat(chars, "", first, last)
        wrapped[#wrapped + 1] = { { part, group } }
        first, prefix = last + 1, width >= 4 and "↪ " or ""
      end
    end
    block.lines = wrapped
  end

  local function align_rows(view, lines, virtual)
    local source, preview = view.source_win, view.win
    local opts, other = vim.wo[source], vim.wo[preview]
    other.wrap = opts.wrap
    if not opts.wrap then return virtual end
    other.linebreak, other.breakindent, other.showbreak = opts.linebreak, opts.breakindent, opts.showbreak
    local width = text_width(preview)
    for _, block in ipairs(virtual) do wrap_removed(block, width) end
    local padding = vim.list_extend({}, virtual)
    local original = heights(source, api.nvim_buf_get_lines(view.source, 0, -1, false), text_width(source))
    local added = heights(preview, lines, width)
    for row = 1, #lines do
      local delta = (original[row] or 1) - (added[row] or 1)
      if delta ~= 0 then
        local target = delta > 0 and virtual or padding
        local blank = {}
        for i = 1, math.abs(delta) do blank[i] = { { "" } } end
        target[#target + 1] = { row = row - 1, above = false, lines = blank }
      end
    end
    return padding
  end

  local function set_preview(view, lines, highlights, virtual, blocks)
    view.blocks = blocks
    local cursor = api.nvim_win_get_cursor(view.win)
    vim.bo[view.buf].modifiable = true
    api.nvim_buf_set_lines(view.buf, 0, -1, false, lines)
    vim.bo[view.buf].modifiable = false
    vim.bo[view.buf].modified = false
    api.nvim_buf_clear_namespace(view.buf, marks, 0, -1)
    view.line_marks, view.cursor_row = {}, nil
    for row, group in pairs(highlights or {}) do
      view.line_marks[row] = api.nvim_buf_set_extmark(view.buf, marks, row - 1, 0, { line_hl_group = group })
    end
    view.padding = virtual and align_rows(view, lines, virtual) or nil
    for _, block in ipairs(virtual or {}) do
      api.nvim_buf_set_extmark(view.buf, marks, block.row, 0, {
        virt_lines = block.lines,
        virt_lines_above = block.above,
      })
    end
    api.nvim_win_set_cursor(view.win, { math.min(cursor[1], #lines), cursor[2] })
    -- Overlay the blank context row without shifting the aligned source lines.
    view.arrows = {}
    for i, block in ipairs(blocks or {}) do
      local row = block.context
      if lines[row] == "" and #blocks > 1 then
        local up, down = blocks[i - 1], blocks[i + 1]
        view.arrows[row] = { up = up, down = down }
        api.nvim_buf_set_extmark(view.buf, marks, row - 1, 0, {
          virt_text = { { (up and "[↑]" or "   ") .. " " .. (down and "[↓]" or "   "), "Special" } },
          virt_text_pos = "right_align",
        })
      end
    end
    view.virtual, view.highlights = virtual, highlights
    update_source_decorations(view.source)
    sync_preview_scroll(view)
    vim.cmd("redrawstatus")
  end

  local function render_preview(view)
    if previews[view.tab] ~= view or not view.source or not api.nvim_buf_is_loaded(view.source) then
      return
    end
    if view.message then
      view.opening = nil
      set_preview(view, { view.message })
      return
    end
    if view.baseline == nil then
      return
    end

    local opening = view.opening
    view.opening = nil
    local hunks, before, after, current = git_buffer_diff(view.source, view.baseline)
    if not hunks then
      set_preview(view, { "No text diff for binary files." })
      return
    end
    if #hunks == 0 then
      set_preview(view, { "No changes." })
      return
    end

    local previous = vim.split(before:gsub("\n$", ""), "\n", { plain = true })
    local lines, highlights, virtual, blocks = {}, {}, {}, {}
    for i = 1, #current do
      lines[i] = ""
    end
    for _, hunk in ipairs(hunks) do
      local old_start, old_count, new_start, new_count = unpack(hunk)
      local start = math.min(#current, new_start + (new_count == 0 and 1 or 0))
      blocks[#blocks + 1] = {
        start = start, finish = start + math.max(1, new_count) - 1,
        context = new_count == 0 and new_start or new_start - 1,
      }
      if old_count > 0 then
        -- For a pure deletion, Git gives the number of the preceding new line.
        local anchor = new_count == 0 and new_start or new_start - 1
        local block = { row = math.min(anchor, #current - 1), above = anchor < #current, lines = {} }
        for i = old_start, old_start + old_count - 1 do
          block.lines[#block.lines + 1] = { { "- " .. previous[i], "GitPreviewRemoved" } }
          if i == #previous and before:sub(-1) ~= "\n" then
            block.lines[#block.lines + 1] = { { "\\ No newline at end of file", "Comment" } }
          end
        end
        virtual[#virtual + 1] = block
      end
      for i = new_start, new_start + new_count - 1 do
        lines[i], highlights[i] = "+ " .. current[i], "GitPreviewAdded"
        if i == #current and after:sub(-1) ~= "\n" then
          virtual[#virtual + 1] = { row = i - 1, above = false, lines = {
            { { "\\ No newline at end of file", "Comment" } },
          } }
        end
      end
    end
    set_preview(view, lines, highlights, virtual, blocks)
    if opening and opening == view.source then
      api.nvim_win_call(view.source_win, function()
        api.nvim_win_set_cursor(view.source_win, { blocks[1].start, 0 })
        vim.cmd("normal! zvzz")
      end)
      sync_preview_scroll(view)
    end
  end

  local function stop_preview_job(view)
    view.request = nil
    if view.job then
      vim.fn.jobstop(view.job)
      view.job = nil
    end
  end

  local function read_preview_baseline(view, worktree)
    local filename = view.filename
    local root = worktree:gsub("/+$", "") .. "/"
    local stat = vim.loop.fs_lstat(filename)
    if worktree == "" or not vim.startswith(filename, root) then
      view.message = "No Git repository for this file."
    elseif stat and stat.type ~= "file" then
      view.message = "No text diff for this file."
    else
      view.message = nil
    end
    if view.message then
      view.baseline = nil
      render_preview(view)
      return
    end
    if view.baseline == nil then
      set_preview(view, { "Loading diff…" })
    end

    local request = {}
    view.request = request
    view.job = read_git_baseline(worktree, filename:sub(#root + 1), "preview", function(code, output)
      if view.request ~= request then
        return
      end
      view.job, view.request = nil, nil
      if code == 0 then
        view.baseline = output
      else
        view.baseline = nil
        view.message = code == 3 and "No text diff for this file." or "Could not read the Git baseline."
      end
      render_preview(view)
    end)
  end

  local function load_preview_baseline(view, refresh)
    stop_preview_job(view)
    local request = {}
    view.request = request
    local directory = git_directory(view.source)
    resolve_git_repository(directory, refresh, function(worktree)
      if view.request == request then
        view.request = nil
        read_preview_baseline(view, worktree)
      end
    end)
  end

  local function follow_preview_source()
    local view = previews[api.nvim_get_current_tabpage()]
    local win, buf = api.nvim_get_current_win(), api.nvim_get_current_buf()
    if not view or win == view.win or not is_git_file(buf) then
      return
    end
    view.source_win = win
    local filename = api.nvim_buf_get_name(buf)
    if view.source ~= buf or view.filename ~= filename then
      stop_git_timer(view)
      local old_source = view.source
      view.source, view.filename, view.baseline = buf, filename, nil
      vim.b[view.buf].git_preview_source = buf
      view.virtual, view.padding, view.highlights, view.blocks, view.arrows = nil, nil, nil, nil, nil
      update_source_decorations(old_source)
      load_preview_baseline(view)
    else
      update_source_decorations(buf)
      sync_preview_scroll(view)
    end
  end

  local function forget_preview(view)
    previews[view.tab] = nil
    update_source_decorations(view.source)
    stop_git_timer(view)
    stop_preview_job(view)
  end

  local function toggle_preview()
    local tab, win = api.nvim_get_current_tabpage(), api.nvim_get_current_win()
    local view = previews[tab]
    if view then
      if #api.nvim_tabpage_list_wins(tab) == 1 then
        local buf = view.source
        api.nvim_win_set_buf(view.win, buf and api.nvim_buf_is_valid(buf) and buf or api.nvim_create_buf(true, false))
      else
        if win == view.win and view.source_win and api.nvim_win_is_valid(view.source_win) then
          api.nvim_set_current_win(view.source_win)
        end
        api.nvim_win_close(view.win, true)
      end
      return
    end

    local width = math.max(1, math.floor(api.nvim_win_get_width(win) * 0.4))
    vim.cmd("rightbelow " .. width .. "vsplit")
    local preview_win = api.nvim_get_current_win()
    local buf = api.nvim_create_buf(false, true)
    vim.bo[buf].bufhidden = "wipe"
    vim.bo[buf].modifiable = false
    vim.bo[buf].swapfile = false
    api.nvim_win_set_buf(preview_win, buf)
    local opts = vim.wo[preview_win]
    local original_winfixwidth = opts.winfixwidth
    opts.number, opts.relativenumber, opts.wrap = false, false, false
    opts.signcolumn, opts.foldcolumn, opts.statuscolumn = "no", "0", ""
    opts.cursorline, opts.cursorcolumn, opts.winfixwidth = false, false, true

    view = { opening = api.nvim_win_get_buf(win), tab = tab, win = preview_win, buf = buf, original_winfixwidth = original_winfixwidth }
    previews[tab] = view
    update_bar(preview_win)
    api.nvim_set_current_win(win)
    follow_preview_source()
    if not view.source then
      for _, candidate in ipairs(api.nvim_tabpage_list_wins(tab)) do
        if is_git_file(api.nvim_win_get_buf(candidate)) then
          api.nvim_win_call(candidate, follow_preview_source)
          break
        end
      end
    end
    if not view.source then
      set_preview(view, { "Open a file to preview its diff." })
    end
  end

  vim.keymap.set({ "n", "i", "v" }, "<F5>", toggle_preview, { desc = "Toggle live Git diff" })

  local function block_positions(view)
    if not view.blocks or not api.nvim_win_is_valid(view.source_win)
      or api.nvim_win_get_buf(view.source_win) ~= view.source then
      return 0, 0
    end
    local row = api.nvim_win_get_cursor(view.source_win)[1]
    local previous, current = nil, 0
    for i, block in ipairs(view.blocks) do
      if row < block.start then
        return current, #view.blocks, previous, block.start
      end
      current = i
      if row > block.finish then
        previous = block.start
      end
    end
    return current, #view.blocks, previous
  end

  local function jump_block(forward, block)
    local view = previews[api.nvim_get_current_tabpage()]
    if not view then return end
    if view.timer then
      stop_git_timer(view)
      render_preview(view)
    end
    local _, _, previous, following = block_positions(view)
    local target = previous
    if forward then target = following end
    if block then target = math.min(block.start, api.nvim_buf_line_count(view.source)) end
    if not target then return end
    api.nvim_set_current_win(view.source_win)
    api.nvim_win_set_cursor(view.source_win, { target, 0 })
    vim.cmd("normal! zvzz")
    sync_preview_scroll(view)
  end

  vim.keymap.set("n", "<F6>", function() jump_block(false) end, { desc = "Previous diff block" })
  vim.keymap.set("n", "<F7>", function() jump_block(true) end, { desc = "Next diff block" })

  function _G.nvim_diff_click(id, _, button)
    if button ~= "l" then return end
    if id == 5 then
      toggle_preview()
    elseif id == 6 or id == 7 then
      jump_block(id == 7)
    else
      local view = previews[api.nvim_get_current_tabpage()]
      if view and view.blocks then jump_block(true, view.blocks[2]) end
    end
  end

  local function diff_controls(win, mouse_col)
    local view = previews[api.nvim_get_current_tabpage()]
    if view and win == view.win then
      local current, total, previous, following = block_positions(view)
      local counter = "%=" .. current .. "/" .. total
      -- Inline arrows scroll away with the changes. Keep a way to reach
      -- the nearest blocks when the entire viewport is unchanged.
      if total > 0 then
        local top, bottom = vim.fn.line("w0", win), vim.fn.line("w$", win)
        local above = current == 0 or view.blocks[current].finish < top
        if above and (not following or following > bottom) then
          local links, hint, width = "", nil, 0
          local function link(row, key, arrow, help)
            if not row then return end
            local label = "[" .. arrow .. " " .. row .. "]"
            local right = api.nvim_win_get_width(win) - width
            if mouse_col and mouse_col <= right and mouse_col > right - vim.fn.strdisplaywidth(label) then
              hint = help
            end
            width = width + vim.fn.strdisplaywidth(label) + 1
            links = " %" .. key .. "@v:lua.nvim_diff_click@" .. label .. "%T" .. links
          end
          link(following, 7, "↓", "Next diff block (F7)")
          link(previous, 6, "↑", "Previous diff block (F6)")
          return counter .. links, hint
        end
      end
      -- A change on line one has no context row for its next button.
      if total > 1 and view.blocks[1].context == 0 and vim.fn.line("w0", win) == 1 then
        local hover = mouse_col and mouse_col > api.nvim_win_get_width(win) - 3
        return counter .. " %8@v:lua.nvim_diff_click@[↓]%T", hover and "Next diff block (F7)" or nil
      end
      return counter
    end
    local label = view and "[Close diff]" or "[Diff]"
    local hint
    if mouse_col and mouse_col > api.nvim_win_get_width(win) - #label then
      hint = view and "Close Git diff (F5)" or "Open Git diff (F5)"
    end
    local icon = "[🔍]"
    if mouse_col and not hint and mouse_col > api.nvim_win_get_width(win) - #label - 1 - vim.fn.strdisplaywidth(icon) then hint = "Search and replace (Ctrl+F)" end
    return "%=%1@v:lua.nvim_find_click@" .. icon .. "%T %5@v:lua.nvim_diff_click@" .. label .. "%T", hint
  end

  function _G.nvim_diff_bar()
    return (diff_controls(api.nvim_get_current_win()))
  end

  local function arrow_at(pos)
    local view = previews[api.nvim_get_current_tabpage()]
    if not view or pos.winid ~= view.win or not view.arrows then return end
    local arrows = view.arrows[pos.line]
    if not arrows or vim.fn.screenpos(view.win, pos.line, 1).row ~= pos.screenrow then return end
    local offset = api.nvim_win_get_width(view.win) - pos.wincol
    if offset >= 4 and offset <= 6 then return arrows.up, false end
    if offset >= 0 and offset <= 2 then return arrows.down, true end
  end

  vim.keymap.set("n", "<LeftMouse>", function()
    local pos = vim.fn.getmousepos()
    if search_mouse and search_mouse(pos) then return "" end
    if pos.winid == vim.t.nvim_sidebar_win and pos.winrow > 1 then
      return explorer_selection(pos) or "<LeftMouse>"
    end
    local block, forward = arrow_at(pos)
    if not block then return "<LeftMouse>" end
    vim.schedule(function() jump_block(forward, block) end)
    return ""
  end, { expr = true })

  if vim.fn.exists("+mousemoveevent") == 1 then
    vim.o.mousemoveevent = true
    local last_hint
    vim.keymap.set("n", "<MouseMove>", function()
      local pos = vim.fn.getmousepos()
      local hint = search_hint and search_hint(pos)
      local folder, tree = explorer_folder(pos)
      if folder and folder ~= tree.root and folder ~= vim.fs.dirname(tree.root) then
        hint = (tree.open[folder] and "Collapse" or "Expand") .. " (Enter) · Open folder (right-click, Shift+Enter or →)"
      end
      if pos.winid ~= 0 and pos.winrow == 1 and vim.wo[pos.winid].winbar == bar then
        hint = select(2, diff_controls(pos.winid, pos.wincol))
      else
        local block, forward = arrow_at(pos)
        if block then hint = forward and "Next diff block (F7)" or "Previous diff block (F6)" end
      end
      if hint ~= last_hint then
        api.nvim_echo({ { hint or "", "ModeMsg" } }, false, {})
        last_hint = hint
      end
    end, { silent = true })
  end

  local group = api.nvim_create_augroup("GitDiffPreview", { clear = true })
  api.nvim_create_autocmd({ "BufWinEnter", "WinEnter", "BufFilePost", "FileType" }, {
    group = group,
    callback = function()
      update_bar(api.nvim_get_current_win())
    end,
  })
  api.nvim_create_autocmd({ "CursorMoved", "CursorMovedI" }, {
    group = group,
    callback = function()
      local view = previews[api.nvim_get_current_tabpage()]
      if view and view.source_win == api.nvim_get_current_win() then
        highlight_preview_row(view)
        vim.cmd("redrawstatus")
      end
    end,
  })
  api.nvim_create_autocmd({ "BufEnter", "WinEnter", "BufFilePost" }, {
    group = group,
    callback = function()
      vim.schedule(follow_preview_source)
    end,
  })
  api.nvim_create_autocmd({ "BufWinEnter", "BufWinLeave" }, {
    group = group,
    callback = function(args)
      vim.schedule(function()
        update_source_decorations(args.buf)
      end)
    end,
  })
  api.nvim_create_autocmd("WinScrolled", {
    group = group,
    callback = function()
      local view = previews[api.nvim_get_current_tabpage()]
      if view and vim.v.event[tostring(view.source_win)] then
        sync_preview_scroll(view)
      end
    end,
  })
  api.nvim_create_autocmd("WinResized", {
    group = group,
    callback = function()
      local view = previews[api.nvim_get_current_tabpage()]
      if view and view.virtual and api.nvim_win_is_valid(view.source_win)
        and api.nvim_win_get_buf(view.source_win) == view.source and vim.wo[view.source_win].wrap then
        render_preview(view)
      elseif view then
        update_source_decorations(view.source)
      end
    end,
  })
  api.nvim_create_autocmd({ "TextChanged", "TextChangedI", "TextChangedP", "BufWritePost" }, {
    group = group,
    callback = function(args)
      for _, view in pairs(previews) do
        if view.source == args.buf then
          stop_git_timer(view)
          local timer
          timer = vim.defer_fn(function()
            if view.timer == timer then
              view.timer = nil
              render_preview(view)
            end
          end, 150)
          view.timer = timer
        end
      end
    end,
  })
  local function refresh_preview_baselines()
    for _, view in pairs(previews) do
      if view.source and is_git_file(view.source) then
        load_preview_baseline(view, true)
      end
    end
  end
  api.nvim_create_autocmd("User", {
    group = group, pattern = "GitRangeChanged", callback = refresh_preview_baselines,
  })
  api.nvim_create_autocmd(git_refresh_events, {
    group = group,
    callback = refresh_preview_baselines,
  })
  api.nvim_create_autocmd({ "WinClosed", "BufWipeout" }, {
    group = group,
    callback = function(args)
      if args.event == "BufWipeout" then
        applied_padding[args.buf] = nil
      end
      for _, view in pairs(previews) do
        if (args.event == "WinClosed" and tonumber(args.match) == view.win)
          or (args.event == "BufWipeout" and args.buf == view.buf) then
          if args.event == "BufWipeout" and api.nvim_win_is_valid(view.win) then
            vim.wo[view.win].winfixwidth = view.original_winfixwidth
          end
          forget_preview(view)
          break
        end
      end
    end,
  })
end

-- Diff colors: backgrounds sutiles (diff normal y 3-way merge)
vim.opt.termguicolors = true
vim.opt.background = "dark"

-- VS Code Dark+ colors shared by Tree-sitter and Vim syntax.
do
  local api = vim.api
  local group = api.nvim_create_augroup("CodeColors", { clear = true })
  local parsers = {
    c = "c", cpp = "cpp", rust = "rust", qml = "qmljs", qmljs = "qmljs",
    javascript = "javascript", cmake = "cmake", python = "python", xml = "xml",
    json = "json", yaml = "yaml", markdown = "markdown", sh = "bash", bash = "bash", lua = "lua",
    elixir = "elixir",
  }
  -- Neovim already detects CMakeLists.txt, .idl and templates like .cpp.in.
  vim.filetype.add({ extension = { qml = "qml", qrc = "xml", svg = "xml", repos = "yaml" } })
  local function colors()
    local function paint(dark, light, captures, syntax)
      local style = { fg = vim.o.background == "light" and light or dark }
      for name in syntax:gmatch("%S+") do api.nvim_set_hl(0, name, style) end
      for capture in captures:gmatch("%S+") do
        for _, lang in pairs(parsers) do
          api.nvim_set_hl(0, "@" .. capture .. "." .. lang, style)
        end
      end
    end
    paint("#569CD6", "#225db1", "keyword keyword.function keyword.operator keyword.modifier keyword.type storageclass type.qualifier",
      "cStorageClass cTypedef cStructure cOperator cppStatement cppStorageClass cppModifier cppStructure cppOperator rustKeyword rustTypedef rustStructure rustStorage JQmlKeyword JElixirKeyword")
    paint("#569CD6", "#225db1", "type.builtin variable.builtin boolean constant.builtin string.special.symbol",
      "cType cppType cppBoolean rustBoolean rustSelf JElixirAtom")
    paint("#C586C0", "#783da2", "keyword.return keyword.conditional keyword.repeat keyword.exception conditional repeat",
      "cStatement cConditional cRepeat cppExceptions rustConditional rustRepeat JQmlFlow JElixirFlow")
    paint("#4EC9B0", "#007267", "type type.definition namespace module constructor", "JCppType JCppScope rustType JQmlType JElixirModule")
    paint("#DCDCAA", "#885600", "function function.builtin function.call function.method function.method.call function.signal method method.call",
      "JCFunction rustFunction rustFuncName rustFuncCall JQmlFunction JElixirFunction")
    paint("#9CDCFE", "#245488", "variable parameter variable.parameter field variable.member property string.special.key", "JCVariable rustIdentifier JQmlIdentifier JElixirIdentifier")
    paint("#B5CEA8", "#356a20", "number number.float float", "cNumber cFloat cOctal cppNumber cppFloat rustNumber rustFloat JQmlNumber JElixirNumber")
    paint("#CE9178", "#a13e12", "string string.regex character", "cString cCharacter cppString cppCharacter cppRawString rustString rustCharacter JQmlString JElixirString")
    paint("#C586C0", "#a12462", "include preproc define keyword.import keyword.directive keyword.directive.define function.macro",
      "cInclude cPreProc cPreCondit cDefine cppModule rustMacro rustAttribute")
    paint("#C586C0", "#a12462", "constant", "cConstant cppConstant JCConstant rustConstant")
    paint("#6A9955", "#586879", "comment comment.documentation comment.doc comment.doc.__attribute__ comment.unused", "cComment rustCommentLine rustCommentLineDoc JQmlComment JElixirComment")
    paint("#D4D4D4", "#404040", "operator punctuation.delimiter punctuation.bracket conditional.ternary", "JCOperator rustOperator")
    paint("#569CD6", "#225db1", "tag text.title markup.heading",
      "xmlTagName xmlEndTag xmlTag luaStatement pythonStatement javaScriptStatement shStatement idlStructure idlType JDdsType")
    paint("#C586C0", "#783da2", "attribute punctuation.special",
      "JDdsAnnotation JQtDirective JElixirAttribute luaCond luaRepeat pythonConditional pythonRepeat javaScriptConditional shConditional cmakeCommandConditional")
    paint("#DCDCAA", "#885600", "", "cmakeCommand luaFunction pythonFunction javaScriptFunction shFunction")
    paint("#9CDCFE", "#245488", "text.uri markup.link",
      "xmlAttrib jsonKeyword yamlBlockMappingKey cmakeVariableValue shVariable luaIdentifier")
    paint("#B5CEA8", "#356a20", "", "jsonNumber yamlInteger luaNumber pythonNumber javaScriptNumber shNumber idlNumber")
    paint("#CE9178", "#a13e12", "text.literal markup.raw string.special",
      "xmlString jsonString yamlString cmakeString luaString pythonString javaScriptStringD javaScriptStringS shDoubleQuote shSingleQuote idlString")
    paint("#6A9955", "#586879", "", "xmlComment yamlComment cmakeComment luaComment pythonComment javaScriptComment javaScriptLineComment shComment idlComment")
    paint("#4EC9B0", "#007267", "", "idlStructName idlModuleName idlEnumName markdownH1 markdownH2 markdownH3")
  end
  colors()
  api.nvim_create_autocmd("ColorScheme", { group = group, callback = colors })

  local function start_parser(buf, lang)
    if not vim.treesitter.query.get(lang, "highlights") then return false end
    vim.treesitter.start(buf, lang)
    return true
  end

  -- Let the runtime load its syntax first. A missing parser or incompatible
  -- query leaves the built-in string, comment and keyword rules in place.
  api.nvim_create_autocmd("FileType", {
    group = group,
    callback = function(ev)
      local buf, ft = ev.buf, ev.match
      local lang = parsers[ft]
      if vim.b[buf].j_code_parser and vim.b[buf].j_code_parser ~= lang then
        vim.b[buf].j_code_parser = nil
        vim.treesitter.stop(buf)
      end
      if not lang and ft ~= "idl" then return end
      vim.schedule(function()
        if not api.nvim_buf_is_loaded(buf) or vim.bo[buf].filetype ~= ft or vim.bo[buf].buftype ~= "" then return end
        if vim.b[buf].j_code_parser then return end
        if ft == "idl" then
          api.nvim_buf_call(buf, function()
            vim.cmd([[
              syntax match JDdsAnnotation /@\h\w*\%(::\h\w*\)*/ containedin=ALLBUT,idlComment,idlString,idlCommentL
              syntax keyword JDdsType int8 uint8 int16 uint16 int32 uint32 int64 uint64 float32 float64 float128 map bitset bitmask bitfield containedin=ALLBUT,idlComment,idlString,idlCommentL
            ]])
          end)
          return
        end
        local ok, started = pcall(start_parser, buf, lang)
        if ok and started then
          vim.b[buf].j_code_parser = lang
          return
        end
        api.nvim_buf_call(buf, function()
          vim.bo[buf].syntax = ft
          if lang == "javascript" then
            vim.cmd([[syntax match JQtDirective /^\s*\.\%(pragma\|import\)\>.*$/]])
          end
          if lang == "elixir" and not vim.b[buf].current_syntax then
            -- Neovim 0.9 ships without Elixir syntax.
            vim.cmd([[
              syntax match JElixirIdentifier /\<[a-z_]\w*[?!]\?/
              syntax match JElixirFunction /\<[a-z_]\w*[?!]\?\ze(/
              syntax match JElixirModule /\<\u\w*\>/
              syntax match JElixirAtom /:\@<!:\h\w*[?!]\?/
              syntax match JElixirAtom /\<\h\w*[?!]\?:\ze\_s/
              syntax match JElixirAttribute /@\h\w*/
              syntax match JElixirNumber /\<\d[0-9_]*\%(\.\d\+\)\?\>/
              syntax keyword JElixirKeyword def defp defmodule defmacro defmacrop defstruct defexception defprotocol defimpl defdelegate defguard defguardp defoverridable fn when and or not in quote unquote
              syntax keyword JElixirAtom true false nil
              syntax match JElixirFlow /\<\%(do\|end\|if\|else\|unless\|case\|cond\|for\|with\|receive\|try\|catch\|rescue\|after\|raise\|throw\|alias\|import\|require\|use\)\>[?!:]\@!/
              syntax match JElixirComment /#.*$/
              syntax region JElixirString start=+"+ skip=+\\.+ end=+"+
              syntax region JElixirString start=+'+ skip=+\\.+ end=+'+
              syntax region JElixirString start=+"""+ end=+"""+
            ]])
            vim.b[buf].current_syntax = "elixir"
            return
          end
          if lang ~= "c" and lang ~= "cpp" and lang ~= "qmljs" then return end
          if lang == "qmljs" then
            -- Neovim 0.9 ships without QML syntax.
            if not vim.b[buf].current_syntax then
              vim.cmd([[
                syntax keyword JQmlKeyword import as pragma component property signal readonly required default alias function var let const new true false null
                syntax keyword JQmlFlow if else return for while switch case break continue
                syntax match JQmlIdentifier /\<\h\w*\>/
                syntax match JQmlType /\<\u\w*\>/
                syntax match JQmlFunction /\<\h\w*\ze\s*(/
                syntax match JQmlNumber /\<\d\+\%(\.\d\+\)\?\>/
                syntax region JQmlString start=+"+ skip=+\\.+ end=+"+
                syntax region JQmlString start=+'+ skip=+\\.+ end=+'+
                syntax region JQmlString start=+`+ skip=+\\.+ end=+`+
                syntax match JQmlComment +//.*$+
                syntax region JQmlComment start=+/\*+ end=+\*/+
              ]])
              vim.b[buf].current_syntax = "qml"
            end
            return
          end
          vim.cmd([[
            syntax match JCVariable /\<\h\w*\>/
            syntax match JCOperator /[+*=!%&|^~?:<>-]/
            syntax match JCConstant /\<[A-Z][A-Z0-9_]\+\>/
            syntax match JCFunction /\<\h\w*\ze\s*(/
          ]])
          if lang == "cpp" then
            vim.cmd([[
              syntax match JCppScope /\<\h\w*\ze::/
              syntax match JCppType /\<\u\w*\l\w*\>/
              syntax match JCppType /\<\h\w*\ze<\h/
            ]])
          end
        end)
      end)
    end,
  })
end

local function diff_highlights()
  local set = vim.api.nvim_set_hl
  local light = vim.o.background == "light"
  local black = "#000000"
  local statusline_bg = light and "#e7e9ef" or "#292d36"
  local added_fg = light and "#216e36" or "#8ac784"
  local removed_fg = light and "#bd1129" or "#ff5b61"
  for _, name in ipairs({ "Normal", "NormalNC", "SignColumn" }) do
    local hl = vim.api.nvim_get_hl(0, { name = name, link = false })
    hl.bg, hl.reverse = black, nil
    hl.fg = hl.fg or "#e3e7ed"
    set(0, name, hl)
  end

  set(0, "RangeButton", { bg = light and "#d2e4fa" or "#273e58", fg = light and "#184979" or "#afd6ff", bold = true })
  set(0, "ExplorerTrash", { bg = light and "#fce1df" or "#512d36", fg = light and "#932329" or "#ffb5ad", bold = true })
  set(0, "RangeMenu", { bg = "#191e27", fg = "#dce3ed" })
  set(0, "RangeBorder", { bg = "#191e27", fg = "#526781" })
  set(0, "RangeAccent", { fg = "#9bcaff", bold = true })
  set(0, "RangeSelected", { fg = "#93d6a5", bold = true })
  set(0, "RangeMuted", { fg = "#929fb2" })
  set(0, "RangeFocus", { bg = "#30445e" })
  set(0, "RangeIncluded", { bg = "#222f40" })
  set(0, "StatusLine",           { bg = statusline_bg, fg = light and "#272d37" or "#e3e7ed" })
  set(0, "StatuslineGitAdded",    { bg = statusline_bg, fg = added_fg })
  set(0, "StatuslineGitRemoved",  { bg = statusline_bg, fg = removed_fg })
  set(0, "NetrwGitAdded",         { fg = added_fg })
  set(0, "NetrwGitRemoved",       { fg = removed_fg })
  set(0, "NetrwGitNew",           { fg = light and "#1a5da8" or "#82b5f7", bold = true })
  set(0, "NetrwGitModified",      { fg = light and "#825600" or "#e1b866", bold = true })
  set(0, "NetrwGitDeleted",       { fg = removed_fg, bold = true })
  set(0, "NetrwGitDeletedName",   { link = "Comment" })
  set(0, "NetrwGitFolder",        { link = "Comment" })
  set(0, "NetrwGitBorder",        { fg = light and "#929bad" or "#697486" })
  set(0, "GitGutterAdd",          { fg = added_fg, bg = black })
  set(0, "GitGutterChange",       { fg = light and "#825600" or "#e1b866", bg = black })
  set(0, "GitGutterDelete",       { fg = removed_fg, bg = black })
  set(0, "DiffAdd",    { bg = "#1f3a2a" })
  set(0, "DiffDelete", { bg = "#3d2327", fg = "#6b4046" })
  set(0, "GitPreviewAdded",   { bg = light and "#e7f3e8" or "#1f3a2a", fg = added_fg })
  set(0, "GitPreviewCursor", { bg = light and "#dce8f7" or "#202d40" })
  set(0, "GitPreviewCursorAdded", { bg = light and "#c4e7cd" or "#30583e", fg = added_fg })
  set(0, "GitPreviewRemoved", { bg = light and "#f9e8ea" or "#3d2327", fg = removed_fg })
  set(0, "GitPreviewSourceAdded",   { bg = light and "#edf6ee" or "#19261e" })
  set(0, "GitPreviewSourceRemoved", { bg = light and "#faeeee" or "#2b1d21" })
  set(0, "DiffChange", { bg = "#25303f" })
  set(0, "DiffText",   { bg = "#3b5578", bold = true })
end
diff_highlights()
vim.api.nvim_create_autocmd("ColorScheme", { callback = diff_highlights })

-- Search sidebar. Keep results and controls separate from the two editable rows.
do
  local a, fn = vim.api, vim.fn
  local state, last
  a.nvim_create_autocmd({"BufWinEnter","FileType","BufWinLeave"}, {
    callback=function(ev)
      local dir = netrw_directory(ev.buf)
      if dir and not dir:find("://",1,true) then vim.t.search_root = dir end
    end
  })
  local function directory()
    local w = vim.t.nvim_sidebar_win
    if w and a.nvim_win_is_valid(w) then
      vim.t.search_root = netrw_directory(a.nvim_win_get_buf(w)) or vim.t.search_root
    end
    return vim.t.search_root or fn.getcwd()
  end

  local function snapshot(path)
    local b = fn.bufnr(path)
    if b > 0 and a.nvim_buf_is_loaded(b) and a.nvim_buf_get_name(b) == path then
      return a.nvim_buf_get_lines(b, 0, -1, false), b
    end
    -- Reject common binary formats before reading the entire file.
    local handle = io.open(path,"rb")
    if not handle then return end
    local prefix = handle:read(8192)
    handle:close()
    if not prefix or prefix:find("\0",1,true) then return end
    local ok, lines = pcall(fn.readfile, path)
    if not ok then return end
    for _, line in ipairs(lines) do
      if line:find("\n", 1, true) then return end
    end
    return lines
  end

  local function open(win, seed)
    if state then
      if a.nvim_win_is_valid(state.win) then
        if state.review then a.nvim_set_current_win(state.win); return end
        a.nvim_set_current_win(state.win)
        a.nvim_win_set_cursor(state.win, {2, 0})
        vim.cmd("startinsert!")
        return
      end
    end
    if not win or not a.nvim_win_is_valid(win) or vim.bo[a.nvim_win_get_buf(win)].buftype ~= "" then return end
    a.nvim_set_current_win(win)
    local s = { source = win, query = seed or last or "", replacement = "", files = {}, matches = {}, index = 0 }
    state = s
    vim.cmd("botright " .. math.max(32, math.floor(vim.o.columns * .3)) .. "vnew")
    s.win, s.buf = a.nvim_get_current_win(), a.nvim_get_current_buf()
    local b, w = s.buf, s.win
    local bo, wo = vim.bo[b], vim.wo[w]
    bo.buftype, bo.bufhidden, bo.swapfile, bo.undolevels = "nofile", "wipe", false, -1
    wo.number, wo.relativenumber, wo.wrap, wo.winfixwidth = false, false, false, true
    wo.signcolumn, wo.winbar, wo.cursorline = "no", "", false
    local ns = a.nvim_create_namespace("FindPanel")
    local render, refresh, apply, visit
    local function clear()
      for _, id in ipairs(s.ids or {}) do pcall(fn.matchdelete, id, win) end
      s.ids = {}
    end
    local function close()
      if state ~= s then return end
      search_mouse,search_hint=nil,nil
      state, last = nil, s.query
      clear()
      if a.nvim_win_is_valid(w) then a.nvim_win_close(w, true) end
      if a.nvim_win_is_valid(win) then a.nvim_set_current_win(win) end
    end
    local function positions(lines)
      local hits = {}
      if not s.pattern then return hits end
      for i,line in ipairs(lines) do
        local start = 0
        while start < #line do
          local _, left, right = unpack(fn.matchstrpos(line, s.pattern, start))
          if left < 0 or right <= left then break end
          hits[#hits+1] = {i, left+1, right-left}
          start = right
        end
      end
      return hits
    end
    local function show(index)
      clear()
      local n = #s.matches
      s.index = n == 0 and 0 or (index-1)%n+1
      if n == 0 then return end
      local hit = s.matches[s.index]
      s.ids = {
        fn.matchadd("Search", s.pattern, 11, -1, {window=win}),
        fn.matchaddpos("IncSearch", {hit}, 12, -1, {window=win})
      }
      a.nvim_win_set_cursor(win, {hit[1],hit[2]-1})
      a.nvim_win_call(win, function() vim.cmd("normal! zv") end)
    end
    local function collect(path, lines)
      local hits = positions(lines)
      if #hits > 0 then
        s.files[#s.files+1] = {path=path, lines=lines, hits=hits}
        s.total = s.total + #hits
      end
    end
    local function current()
      s.target = a.nvim_win_get_buf(win)
      s.lines = a.nvim_buf_get_lines(s.target,0,-1,false)
      s.matches = positions(s.lines)
      show(1)
    end
    refresh = function()
      if state ~= s or not a.nvim_win_is_valid(win) then return end
      s.review, s.busy = nil, false
      s.files, s.total, s.root = {}, 0, directory()
      local files = s.files
      local q = s.query
      s.pattern = q ~= "" and ((s.case and [[\C]] or [[\c]]) .. [[\V]] ..
        (s.word and [[\<]] or "") .. fn.escape(q, "\\") .. (s.word and [[\>]] or "")) or nil
      current()
      if s.folder and s.pattern then
        s.busy = true
        local queue, iter = {s.root}
        local function batch()
          if state ~= s or files ~= s.files then return end
          for _ = 1,32 do
            if not iter then
              local dir = table.remove(queue)
              if not dir then
                table.sort(files,function(x,y) return x.path < y.path end)
                s.busy = false
                render()
                return
              end
              iter = vim.fs.dir(dir)
              s.dir = dir
            end
            local name, kind = iter()
            if not name then iter = nil
            elseif name ~= ".git" then
              local path = vim.fs.normalize(s.dir .. "/" .. name)
              if kind == "directory" then queue[#queue+1] = path
              elseif kind == "file" then
                local lines = snapshot(path)
                if lines then collect(path,lines) end
              end
            end
          end
          vim.schedule(batch)
        end
        vim.defer_fn(batch,150)
      end
      render()
    end
    local function changed(file)
      local lines = vim.list_extend({},file.lines)
      for i=#file.hits,1,-1 do
        local row,col,len = unpack(file.hits[i])
        local line = lines[row]
        lines[row] = line:sub(1,col-1) .. s.replacement .. line:sub(col+len)
      end
      return lines
    end
    local function edit(buf,file)
      if not vim.bo[buf].modifiable or vim.bo[buf].readonly then error("Read only") end
      if not vim.deep_equal(file.lines,a.nvim_buf_get_lines(buf,0,-1,false)) then error("Changed") end
      local first, final = file.hits[1][1], file.hits[#file.hits][1]
      a.nvim_buf_set_lines(buf,first-1,final,false,vim.list_slice(changed(file),first,final))
    end
    apply = function(all, confirmed)
      if all and s.folder then
        if s.busy or s.total == 0 then return end
        if not confirmed then
          vim.cmd("stopinsert")
          s.review = true
          render()
          a.nvim_win_set_cursor(w,{1,0})
          return
        end
        if not s.review or directory() ~= s.root then refresh(); return end
        for _,file in ipairs(s.files) do
          local lines, buf = snapshot(file.path)
          local stale = false
          if buf and not vim.bo[buf].modified then
            local ok, disk = pcall(fn.readfile,file.path)
            stale = not ok or not vim.deep_equal(disk,file.lines)
          end
          if stale or not vim.deep_equal(lines,file.lines) then
            refresh()
            vim.notify("Files changed. Review replacements again.")
            return
          end
        end
        local failed = {}
        s.applying = true
        for _,file in ipairs(s.files) do
          local ok,err = pcall(function()
            local buf = fn.bufadd(file.path)
            fn.bufload(buf)
            local dirty = vim.bo[buf].modified
            if not dirty and fn.filewritable(file.path) ~= 1 then error("Read only") end
            edit(buf,file)
            if not dirty then a.nvim_buf_call(buf,function() vim.cmd("silent write") end) end
          end)
          if not ok then failed[#failed+1] = file.path .. " " .. tostring(err) end
        end
        s.applying = false
        refresh()
        if #failed > 0 then vim.notify(table.concat(failed,"\n"),vim.log.levels.ERROR) end
      elseif s.index > 0 then
        local hit = s.matches[s.index]
        local ok,err = pcall(edit,s.target,{lines=s.lines,hits=all and s.matches or {hit}})
        refresh()
        if not ok then vim.notify(tostring(err)); return end
        if not all then
          for i,h in ipairs(s.matches) do
            if h[1]>hit[1] or h[1]==hit[1] and h[2]>=hit[2]+#s.replacement then show(i); break end
          end
          render()
        end
      end
    end
    visit = function(file)
      vim.cmd("stopinsert")
      a.nvim_set_current_win(win)
      local ok = pcall(vim.cmd,"hide edit " .. fn.fnameescape(file.path))
      if ok then current(); render() end
    end
    local function step(delta)
      show(s.index+delta)
      render()
    end
    local function focus(row)
      a.nvim_win_set_cursor(w,{row,0})
      vim.cmd("startinsert!")
    end
    render = function()
      if state ~= s or not a.nvim_win_is_valid(w) then return end
      local lines,buttons,colors = {},{},{}
      local function row(label,color)
        lines[#lines+1] = label or ""
        if color then colors[#lines] = color end
      end
      local function button(label,hint,action,active)
        local i = #lines
        local start = #lines[i]
        lines[i] = lines[i] .. label .. " "
        buttons[#buttons+1] = {i,start,start+#label,hint,action,active}
      end
      if s.review then
        row("Review "..s.total.." changes in "..#s.files.." files","Title")
        row()
        button("[Cancel]","Cancel review (Esc)",function() s.review=nil; render(); focus(2) end)
        button("[Confirm Replace All]","Apply reviewed changes",function() apply(true,true) end)
        row("- "..s.query,"DiffDelete")
        row("+ "..s.replacement,"DiffAdd")
        wo.wrap = true
        for _,file in ipairs(s.files) do
          row()
          button((file.fold and "▸ " or "▾ ")..file.path:sub(#s.root+2),"Toggle preview",function()
            file.fold = not file.fold; render()
          end)
          if not file.fold then
            local after = changed(file)
            for i,line in ipairs(file.lines) do
              if line ~= after[i] then row("- "..line,"DiffDelete"); row("+ "..after[i],"DiffAdd") end
            end
          end
        end
      else
        wo.wrap = false
        row()
        button("[×]","Close search (Esc)",close)
        button("Find","Edit search (Ctrl+F)",function() focus(2) end)
        row(s.query,"Visual")
        row()
        local function toggle(key,label,hint)
          button(label,hint,function() s[key]=not s[key]; refresh() end,s[key])
        end
        toggle("case","[Aa]","Match case")
        toggle("word","[ab]","Match whole word")
        toggle("folder","[📁]","Search explorer folder recursively")
        row(s.index.."/"..#s.matches.." ")
        button("[↑]","Previous match (Up)",function() step(-1) end)
        button("[↓]","Next match (Down)",function() step(1) end)
        row()
        button(s.expand and "▾ Replace" or "▸ Replace","Toggle replacement field (Tab)",function()
          s.expand=not s.expand; render(); focus(s.expand and 6 or 2)
        end)
        if s.expand then
          row(s.replacement,"Visual")
          row()
          button("[Replace]","Replace current match (Enter)",function() apply(false) end)
          button("[Replace All]",s.folder and "Review all folder replacements" or "Replace all in file",function() apply(true) end)
        end
        if s.folder then
          row(fn.fnamemodify(s.root,":~"),"Directory")
          row(s.busy and "Searching…" or s.total.." matches in "..#s.files.." files","Title")
          if not s.busy then
            for _,file in ipairs(s.files) do
              row()
              button(#file.hits.."  "..file.path:sub(#s.root+2),file.path,function() visit(file) end,
                file.path == a.nvim_buf_get_name(s.target))
            end
          end
        end
      end
      s.buttons,s.rows = buttons,lines
      bo.modifiable=true
      local cursor = a.nvim_win_get_cursor(w)
      if not vim.deep_equal(lines,a.nvim_buf_get_lines(b,0,-1,false)) then
        a.nvim_buf_set_lines(b,0,-1,false,lines)
        if cursor[1]<=#lines then a.nvim_win_set_cursor(w,cursor) end
      end
      bo.modifiable=not s.review
      a.nvim_buf_clear_namespace(b,ns,0,-1)
      for i,color in pairs(colors) do
        a.nvim_buf_set_extmark(b,ns,i-1,0,{line_hl_group=color})
      end
      for _,item in ipairs(buttons) do
        a.nvim_buf_add_highlight(b,ns,item[6] and "IncSearch" or "Directory",item[1]-1,item[2],item[3])
      end
    end
    local function control(row,col)
      for _,item in ipairs(s.buttons) do
        if item[1]==row and col>=item[2] and col<item[3] then return item end
      end
    end
    local function sync()
      if state~=s or s.review then return end
      local lines = a.nvim_buf_get_lines(b,0,-1,false)
      if vim.deep_equal(lines,s.rows) then return end
      if #lines ~= #s.rows then render(); return end
      if s.expand then s.replacement = lines[6] end
      if s.query ~= lines[2] then s.query=lines[2]; refresh() else render() end
    end
    local function map(key,action,expr)
      vim.keymap.set({"n","i"},key,action,{buffer=b,expr=expr,silent=true})
    end
    search_mouse=function(p)
      if state~=s or p.winid~=w then return false end
      local item=control(p.line,p.column-1)
      if item then
        local controls=s.buttons
        vim.schedule(function()
          if state==s and controls==s.buttons then
            a.nvim_set_current_win(w)
            sync()
            if s.review then vim.cmd("stopinsert") end
            item[5]()
          end
        end)
        return true
      end
      if not s.review and (p.line==2 or s.expand and p.line==6) then
        vim.schedule(function() if state==s then vim.cmd("startinsert") end end)
        return false
      end
      return true
    end
    search_hint=function(p)
      local item=state==s and p.winid==w and control(p.line,p.column-1)
      return item and item[4]
    end
    map("<LeftMouse>",function()
      return search_mouse(fn.getmousepos()) and "" or "<LeftMouse>"
    end,true)
    map("<MouseMove>",function()
      local p=fn.getmousepos()
      local item=p.winid==w and control(p.line,p.column-1)
      a.nvim_echo({{item and item[4] or "","ModeMsg"}},false,{})
    end)
    map("<Esc>",function()
      if s.review then s.review=nil; render(); focus(2) else vim.cmd("stopinsert"); close() end
    end)
    map("<Tab>",function()
      if s.review then return end
      sync()
      s.expand=true; render(); focus(fn.line(".")==2 and 6 or 2)
    end)
    map("<C-f>",function() if not s.review then focus(2) end end)
    map("<Up>",function() if s.review then vim.cmd("normal! k") else sync(); step(-1) end end)
    map("<Down>",function() if s.review then vim.cmd("normal! j") else sync(); step(1) end end)
    map("<S-CR>",function() if not s.review then step(-1) end end)
    map("<CR>",function()
      sync()
      if s.review then
        local item=control(fn.line("."),fn.col(".")-1)
        if item then item[5]() end
      elseif fn.line(".")==6 then apply(false) else step(1) end
    end)
    a.nvim_create_autocmd({"TextChangedI","TextChanged","TextChangedP"},{buffer=b,callback=sync})
    a.nvim_create_autocmd("WinClosed",{pattern=tostring(w),once=true,callback=function()
      if state==s then state=nil; clear() end
      if not state then search_mouse,search_hint=nil,nil end
    end})
    a.nvim_create_autocmd({"BufEnter","TextChanged","TextChangedI","BufWritePost","WinClosed","FileType"},{
      callback=function(ev)
        if state~=s then return true end
        if ev.buf==b or s.applying then return end
        vim.schedule(function()
          if state~=s then return end
          if not a.nvim_win_is_valid(win) then close(); return end
          if s.folder and (directory()~=s.root or ev.event=="BufWritePost") or a.nvim_win_get_buf(win)~=s.target
            or ev.buf==s.target and ev.event:match("^TextChanged") then refresh() end
        end)
      end
    })
    refresh()
    focus(2)
  end
  function _G.nvim_find_click(_,_,button)
    if button=="l" then open(fn.getmousepos().winid) end
  end
  vim.keymap.set({"n","i","x"},"<C-f>",function()
    local seed
    if fn.mode()=="v" and fn.line("v")==fn.line(".") then
      local x,y=fn.col("v"),fn.col(".")
      local line=fn.getline(".")
      local endcol=math.max(x,y)
      seed=line:sub(math.min(x,y),endcol-1)..fn.strcharpart(line:sub(endcol),0,1)
      vim.cmd("normal! v")
    end
    open(a.nvim_get_current_win(),seed)
  end,{desc="Search and replace"})
end
