return {
  dir = vim.fn.stdpath("config") .. "/lua/custom/plugins/sandbox.nvim",
  config = function()
    require("sandbox").setup()
  end
}
