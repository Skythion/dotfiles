return {
    "Diogo-ss/42-header.nvim",
    config = function()
        local header = require("42header")
        local user = "gperrard"
        local email = "gperrard@learner.42.tech"
        header.setup({
            length = 80,            -- headers of different sizes are incompatible with each other
            margin = 5,
            default_map = true,     -- default Mapping <F1> in normal mode
            auto_update = true,     -- update header when saving
            user = user,            -- your user
            mail = email,           -- your mail
        })

        vim.api.nvim_set_keymap('n', '<leader>11', ':Stdheader<CR>', { noremap = true, silent = true })
    end
}
