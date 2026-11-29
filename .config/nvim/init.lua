vim.g._start_time = vim.uv.hrtime()
vim.loader.enable()

require("vim._core.ui2").enable({
  enable = true,
  msg = {
    targets = "msg",
  },
})

require("config")

require("set")

vim.defer_fn(function()
  require("config.diagnostic")
  require("remap")

  require("custom.copilot-commit-message")
  require("custom.auto-nohlsearch")
  require("custom.detect-indent")
  require("custom.commit-diff-split")
  require("custom.pack-clean")
  require("custom.todo-highlight")
  require("custom.copilot-note-tags")

  require("custom.winbar").setup()
  require("custom.mermaid-diag-generator")

  vim.cmd("packadd nvim.undotree")
  vim.keymap.set("n", "<leader>u", "<cmd>Undotree<cr>", { desc = "open undotree" })
end, 10)

require("custom.statuscol").setup()

vim.api.nvim_create_user_command("Theme", function(opts)
  require("themes").switch_theme(opts.args)
end, {
  nargs = 1,
  complete = function()
    return require("themes").available()
  end,
})

require("themes.terminal").setup()

require("autocmds")

local function transparent_background()
  vim.api.nvim_set_hl(0, "Normal", { bg = "none" })
end
vim.defer_fn(transparent_background, 50)
vim.api.nvim_create_autocmd("ColorScheme", {
  callback = transparent_background,
  desc = "keep the background transparent after a theme change",
})
