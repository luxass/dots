-- Appearance follows macOS. macos-defaults.conf selects the theme pair.
-- These palette actions import the tracked theme files; 'dot update --only rex'
-- runs them through 'rex do' when a theme is missing. No shortcut is bound to them.
for _, theme in ipairs({
  { file = "catppuccin-macchiato", title = "Catppuccin Macchiato" },
  { file = "catppuccin-latte", title = "Catppuccin Latte" },
}) do
  rex.action({
    name = "import_" .. (theme.file:gsub("%-", "_")),
    title = "Import " .. theme.title .. " Theme",
    category = "Appearance",
    keywords = "theme catppuccin dotfiles import",
    run = function()
      rex.client.queue("client.theme.import", {
        path = os.getenv("HOME") .. "/.config/rex/themes/" .. theme.file,
      })
    end,
  })
end
