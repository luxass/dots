# Debian and Ubuntu install some tools under other names (packages/apt).
# Arch Linux installs the real bat and fd (packages/pacman), so these aliases
# apply only where the Debian names exist and the usual names do not.
if status is-interactive
    if not command -q bat; and command -q batcat
        alias bat=batcat
    end
    if not command -q fd; and command -q fdfind
        alias fd=fdfind
    end
end

# Devboxes with an egress firewall (infra/exe-dev) let the egress-direct group out directly.
# Socket Firewall fetches packages itself and cannot use the devbox's proxy, so it runs there.
if contains -- egress-direct (id -nG (id -un) | string split ' ')
    function sfw --wraps sfw --description 'Socket Firewall, outside the egress proxy'
        set -l quoted
        for arg in $argv
            set -a quoted "'"(string replace -a "'" "'\\''" -- $arg)"'"
        end
        sg egress-direct -c "exec sfw $quoted"
    end
end
