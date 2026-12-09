-- Codes d'erreur de `mypy --strict` affichés à droite de la ligne, avec toggle.
local M = {}

local ns = vim.api.nvim_create_namespace("mypy")
local uv = vim.uv or vim.loop
local enabled = true -- mets false pour démarrer désactivé
local DELAY = 300    -- ms d'attente après la dernière modification avant de lancer mypy
local jobs = {}      -- bufnr -> processus mypy en cours
local timers = {}    -- bufnr -> timer de délai
local warned = false

local function kill(bufnr)
  local job = jobs[bufnr]
  jobs[bufnr] = nil
  if job then
    pcall(job.kill, job, 15)
  end
end

local function stop_timer(bufnr)
  local t = timers[bufnr]
  timers[bufnr] = nil
  if t and not t:is_closing() then
    t:stop()
    t:close()
  end
end

local function realpath(p)
  return uv.fs_realpath(p) or p
end

-- "fichier:LIGNE:COL: error: message  [code]"  (COL est absent pour certaines erreurs)
local function parse(output, root, file, nlines)
  local target = realpath(file)
  local diags = {}
  for line in output:gmatch("[^\r\n]+") do
    local path, lnum, col, kind, msg = line:match("^(.-):(%d+):(%d+): (%a+): (.*)$")
    if not path then
      path, lnum, kind, msg = line:match("^(.-):(%d+): (%a+): (.*)$")
    end
    local severity = kind == "error" and vim.diagnostic.severity.ERROR
      or kind == "warning" and vim.diagnostic.severity.WARN
      or nil -- "note" : ignoré
    if path and severity then
      if not vim.startswith(path, "/") then
        path = root .. "/" .. path
      end
      local l = tonumber(lnum) - 1
      -- mypy remonte aussi les erreurs des fichiers importés : on ne garde que ce buffer
      if realpath(path) == target and l < nlines then
        diags[#diags + 1] = {
          lnum = l,
          col = math.max((tonumber(col) or 1) - 1, 0),
          severity = severity,
          message = msg, -- message complet, visible avec Ctrl-w d
          source = "mypy",
          user_data = { code = msg:match("%s%s%[([%w%-_]+)%]$") },
        }
      end
    end
  end
  return diags
end

local function run(bufnr)
  if not enabled or not vim.api.nvim_buf_is_valid(bufnr) or vim.bo[bufnr].buftype ~= "" then
    return
  end
  if vim.fn.executable("mypy") == 0 then
    if not warned then
      warned = true
      vim.notify("mypy introuvable dans le PATH (python3 -m pip install --user mypy)", vim.log.levels.WARN)
    end
    return
  end
  local file = vim.api.nvim_buf_get_name(bufnr)
  if file == "" then
    return
  end
  file = vim.fs.normalize(vim.fn.fnamemodify(file, ":p"))
  local root = vim.fs.root(file, { "mypy.ini", "pyproject.toml", "setup.cfg", ".git" })
    or vim.fs.dirname(file)
  -- cache hors du projet (pas de .mypy_cache dans les dossiers 42), un par projet
  local cache = vim.fn.stdpath("cache") .. "/mypy/" .. vim.fn.sha256(root):sub(1, 12)

  local cmd = {
    "mypy", "--strict", "--show-column-numbers", "--no-error-summary",
    "--no-pretty", "--no-color-output", "--cache-dir=" .. cache,
  }
  -- buffer modifié mais pas enregistré : mypy lit une copie temporaire à la place du fichier
  local tmp
  if vim.bo[bufnr].modified then
    tmp = vim.fn.tempname() .. ".py"
    vim.fn.writefile(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), tmp)
    vim.list_extend(cmd, { "--shadow-file", file, tmp })
  end
  table.insert(cmd, file)

  kill(bufnr)
  local job
  job = vim.system(cmd, { text = true, cwd = root }, function(res)
    vim.schedule(function()
      if tmp then
        os.remove(tmp)
      end
      if jobs[bufnr] ~= job then
        return -- remplacé ou annulé entre-temps
      end
      jobs[bufnr] = nil
      if not enabled or not vim.api.nvim_buf_is_valid(bufnr) or res.signal ~= 0 then
        return
      end
      local diags = parse(res.stdout or "", root, file, vim.api.nvim_buf_line_count(bufnr))
      if res.code >= 2 and #diags == 0 then
        vim.notify("mypy : " .. vim.trim(res.stderr or ""), vim.log.levels.WARN)
        return
      end
      vim.diagnostic.set(ns, bufnr, diags)
    end)
  end)
  jobs[bufnr] = job
end

-- lance mypy après un court délai (évite de le relancer à chaque modification rapide)
local function trigger(bufnr)
  stop_timer(bufnr)
  local t = uv.new_timer()
  timers[bufnr] = t
  t:start(DELAY, 0, vim.schedule_wrap(function()
    if timers[bufnr] == t then
      timers[bufnr] = nil
    end
    if not t:is_closing() then
      t:close()
    end
    run(bufnr)
  end))
end

function M.toggle()
  enabled = not enabled
  if enabled then
    for _, buf in ipairs(vim.api.nvim_list_bufs()) do
      if vim.api.nvim_buf_is_loaded(buf) and vim.bo[buf].filetype == "python" then
        run(buf)
      end
    end
  else
    for buf in pairs(jobs) do
      kill(buf)
    end
    for buf in pairs(timers) do
      stop_timer(buf)
    end
    vim.diagnostic.reset(ns)
  end
  vim.notify("mypy strict : " .. (enabled and "activé" or "désactivé"))
end

function M.setup()
  -- réglages propres à ce namespace : les diagnostics de basedpyright ne changent pas
  vim.diagnostic.config({
    virtual_text = {
      virt_text_pos = "right_align",
      prefix = "",
      spacing = 1,
      format = function(d)
        local code = d.user_data and d.user_data.code
        return code and ("[" .. code .. "]") or "[mypy]"
      end,
    },
    signs = false,
    underline = false,
  }, ns)

  local group = vim.api.nvim_create_augroup("mypy-strict", { clear = true })
  vim.api.nvim_create_autocmd({ "BufReadPost", "BufWritePost", "InsertLeave", "TextChanged" }, {
    group = group,
    pattern = "*.py",
    callback = function(args)
      trigger(args.buf)
    end,
  })
  vim.api.nvim_create_autocmd("BufUnload", {
    group = group,
    pattern = "*.py",
    callback = function(args)
      kill(args.buf)
      stop_timer(args.buf)
    end,
  })

  vim.api.nvim_create_user_command("MypyToggle", M.toggle, {})
  vim.keymap.set("n", "<leader>dm", M.toggle, { desc = "Toggle mypy --strict" })
end

return M
