if status is-interactive
    # Do not fall back to the desktop agent in an SSH session without forwarding.
    if contains -- "$XDG_SESSION_TYPE" wayland x11; and not set -q SSH_CONNECTION
        and not set -q SSH_CLIENT; and test -z "$SSH_AUTH_SOCK"
        and test -S "$HOME/.1password/agent.sock"
        set -gx SSH_AUTH_SOCK "$HOME/.1password/agent.sock"
    end

    # Debian and Ubuntu install bat and fd under other names. Arch uses the usual names.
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
