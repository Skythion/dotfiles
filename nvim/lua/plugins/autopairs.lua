return {
  "windwp/nvim-autopairs",
  -- chargé dès le démarrage : son <CR> est ainsi en place avant celui de nvim-cmp
  lazy = false,
  config = function()
    local npairs = require("nvim-autopairs")
    npairs.setup({})

    local function toggle()
      npairs.toggle()
      vim.notify("Auto-pairs : " .. (npairs.state.disabled and "désactivés" or "activés"))
    end

    vim.api.nvim_create_user_command("AutopairsToggle", toggle, {})
    vim.keymap.set("n", "<leader>dp", toggle, { desc = "Toggle auto-pairs" })
  end,
}
