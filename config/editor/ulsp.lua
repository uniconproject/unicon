-- ulsp.lua: start the Unicon language server, ulsp, for Unicon files
-- in Neovim 0.9 or later. Neovim calls .icn files filetype "icon".
--
-- Copy this file to ~/.config/nvim/plugin/, or add its contents to
-- your init.lua. ulsp must be on your PATH.

vim.api.nvim_create_autocmd("FileType", {
  pattern = "icon",
  callback = function(args)
    vim.lsp.start({
      name = "ulsp",
      cmd = { "ulsp", "--stdio" },
      root_dir = vim.fs.dirname(vim.api.nvim_buf_get_name(args.buf)),
    })
  end,
})
