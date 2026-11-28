# Keep config.fish small; Fish automatically loads conf.d/*.fish.
set fish_greeting

set -gx EDITOR nvim
set -gx MANPAGER "less -X"

# Prefer the running Rex server's CLI without moving system tools ahead of user tools.
# Keep this after conf.d.
if set -q REX_BIN_DIR; and test -x "$REX_BIN_DIR/rex"
    and not contains -- (path resolve -- "$REX_BIN_DIR") /usr/bin /bin /usr/local/bin /usr/sbin /sbin
    fish_add_path --path --prepend --move "$REX_BIN_DIR"
end

