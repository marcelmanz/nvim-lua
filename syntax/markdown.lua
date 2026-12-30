-- Treesitter highlights markdown and clears 'syntax'; skip loading the regex
-- syntax (and its html/css/yaml includes) only to have it discarded.
vim.b.current_syntax = "markdown"
