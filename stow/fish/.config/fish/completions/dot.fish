complete -c dot -f
complete -c dot -s v -l verbose -d 'Print extra diagnostics'
complete -c dot -s y -l yes -d 'Answer yes to confirmations'
complete -c dot -l no-root -d 'Never use sudo; fail on a step that needs root'
complete -c dot -s h -l help -d 'Show help'
complete -c dot -l version -d 'Show version'

# Generate candidates on Tab, not at shell startup. Dot help uses the same list.
complete -c dot -n '__fish_use_subcommand; or __fish_seen_subcommand_from help' -a '(command dot completions 2>/dev/null)'

# init, update, doctor: component selection
complete -c dot -n '__fish_seen_subcommand_from init update doctor' -l only -x -a '(dot components --names 2>/dev/null)' -d 'Only these components (comma-separated)'
complete -c dot -n '__fish_seen_subcommand_from init update doctor' -l skip -x -a '(dot components --names 2>/dev/null)' -d 'Skip these components (comma-separated)'
complete -c dot -n '__fish_seen_subcommand_from init update' -l dry-run -d 'Print the plan and change nothing'
complete -c dot -n '__fish_seen_subcommand_from update' -l no-pull -d 'Skip the git pull'
complete -c dot -n '__fish_seen_subcommand_from doctor' -l strict -d 'Fail when any check fails, optional ones too'
complete -c dot -n '__fish_seen_subcommand_from components' -l names -d 'Print only component names'
complete -c dot -n '__fish_seen_subcommand_from benchmark-shell' -s r -l runs -x -a '5 10 20 50' -d 'Timed runs per mode'
complete -c dot -n '__fish_seen_subcommand_from benchmark-shell' -l show-runs -d 'Print every run'
complete -c dot -n '__fish_seen_subcommand_from skills-check' -l max-age -x -a '30 60 90 180' -d 'Age in days at which a skill is stale'
complete -c dot -n '__fish_seen_subcommand_from skills-check' -l stale -d 'List only stale skills'
complete -c dot -n '__fish_seen_subcommand_from skills-check' -l check -d 'Exit 1 when a skill is stale'

# package
set -l package_commands list add remove update help
complete -c dot -n "__fish_seen_subcommand_from package; and not __fish_seen_subcommand_from $package_commands" -a list -d 'List packages (default)'
complete -c dot -n "__fish_seen_subcommand_from package; and not __fish_seen_subcommand_from $package_commands" -a add -d 'Install a package and add it to a list'
complete -c dot -n "__fish_seen_subcommand_from package; and not __fish_seen_subcommand_from $package_commands" -a remove -d 'Remove a package from the lists'
complete -c dot -n "__fish_seen_subcommand_from package; and not __fish_seen_subcommand_from $package_commands" -a update -d 'Upgrade packages'
complete -c dot -n "__fish_seen_subcommand_from package; and not __fish_seen_subcommand_from $package_commands" -a help -d 'Show package help'
complete -c dot -n '__fish_seen_subcommand_from package; and __fish_seen_subcommand_from add' -a 'brew cask' -d 'Package type'
complete -c dot -n '__fish_seen_subcommand_from package; and __fish_seen_subcommand_from add remove update list' -a 'base work' -d 'Package list'
complete -c dot -n '__fish_seen_subcommand_from package; and __fish_seen_subcommand_from remove update list' -a all -d 'Every list'
