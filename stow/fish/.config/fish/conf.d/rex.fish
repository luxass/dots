# Keep the Rex CLI available outside Rex. Do not install or start its server.
# This is the macOS app's bundled CLI. On Linux, apt or pacman installs rex on PATH, the
# directory does not exist, and this does nothing.
set -l rex_cli_dir "$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS"
if test -x "$rex_cli_dir/rex"
    fish_add_path --global --path "$rex_cli_dir"
end
