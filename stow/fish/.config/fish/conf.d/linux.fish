# Debian and Ubuntu install some tools under other names (packages/apt).
if status is-interactive
    if not command -q bat; and command -q batcat
        alias bat=batcat
    end
    if not command -q fd; and command -q fdfind
        alias fd=fdfind
    end
end
