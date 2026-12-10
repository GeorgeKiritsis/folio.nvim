if vim.g.loaded_folio then
  return
end
vim.g.loaded_folio = true

-- Register the .ipynb handlers; setup() is only needed to change options.
require("folio").init()
