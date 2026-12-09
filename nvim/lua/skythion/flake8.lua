-- Diagnostics flake8 (analyse du buffer via stdin, sans sauvegarde), avec toggle.
local M = {}

local ns = vim.api.nvim_create_namespace("flake8")
local uv = vim.uv or vim.loop
local enabled = true -- mets false pour démarrer désactivé
local DELAY = 300    -- ms d'attente après la dernière modification
local jobs = {}      -- bufnr -> processus flake8 en cours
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

-- erreurs de syntaxe / noms indéfinis = ERROR, tout le reste (style, imports inutilisés...) = WARN
local function severity_of(code)
  if code:match("^E9") or code:match("^F7") or code:match("^F82") then
    return vim.diagnostic.severity.ERROR
  end
  return vim.diagnostic.severity.WARN
end

-- format demandé à flake8 : LIGNE:COL:CODE:MESSAGE
local function parse(output, nlines)
  local diags = {}
  for line in output:gmatch("[^\r\n]+") do
    local lnum, col, code, msg = line:match("^(%d+):(%d+):(%w+):(.*)$")
    if lnum and tonumber(lnum) <= nlines then
      diags[#diags + 1] = {
        lnum = math.max(tonumber(lnum) - 1, 0),
        col = math.max(tonumber(col) - 1, 0),
        severity = severity_of(code),
        message = msg,
        code = code,
        source = "flake8",
      }
    end
  end
  return diags
end

local function run(bufnr)
  if not enabled or not vim.api.nvim_buf_is_valid(bufnr) or vim.bo[bufnr].buftype ~= "" then
    return
  end
  if vim.fn.executable("flake8") == 0 then
    if not warned then
      warned = true
      vim.notify("flake8 introuvable dans le PATH (python3 -m pip install --user flake8)", vim.log.levels.WARN)
    end
    return
  end
  local file = vim.api.nvim_buf_get_name(bufnr)
  if file == "" then
    return
  end
  file = vim.fs.normalize(vim.fn.fnamemodify(file, ":p"))
  -- flake8 lit sa config (setup.cfg, tox.ini, .flake8) dans le dossier courant
  local root = vim.fs.root(file, { "setup.cfg", "tox.ini", ".flake8", ".git" })
    or vim.fs.dirname(file)
  local text = table.concat(vim.api.nvim_buf_get_lines(bufnr, 0, -1, false), "\n") .. "\n"

  kill(bufnr)
  local job
  job = vim.system({
    "flake8", "--stdin-display-name", file,
    "--format=%(row)d:%(col)d:%(code)s:%(text)s", "-",
  }, { text = true, cwd = root, stdin = text }, function(res)
    vim.schedule(function()
      if jobs[bufnr] ~= job then
        return -- remplacé ou annulé entre-temps
      end
      jobs[bufnr] = nil
      if not enabled or not vim.api.nvim_buf_is_valid(bufnr) or res.signal ~= 0 then
        return
      end
      local diags = parse(res.stdout or "", vim.api.nvim_buf_line_count(bufnr))
      if res.code >= 2 and #diags == 0 then
        vim.notify("flake8 : " .. vim.trim(res.stderr or ""), vim.log.levels.WARN)
        return
      end
      vim.diagnostic.set(ns, bufnr, diags)
    end)
  end)
  jobs[bufnr] = job
end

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
  vim.notify("flake8 : " .. (enabled and "activé" or "désactivé"))
end

function M.setup()
  -- affichage : signe dans la marge + soulignement (le code mypy reste seul à droite)
  vim.diagnostic.config({
    virtual_text = false,
    signs = true,
    underline = true,
  }, ns)

  local group = vim.api.nvim_create_augroup("flake8-lint", { clear = true })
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

  vim.api.nvim_create_user_command("Flake8Toggle", M.toggle, {})
  vim.keymap.set("n", "<leader>df", M.toggle, { desc = "Toggle flake8" })
end

return M
