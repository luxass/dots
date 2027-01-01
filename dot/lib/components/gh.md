# GitHub CLI

Public preferences and aliases live in [config.yml](../../../stow/gh/.config/gh/config.yml).
Commands such as gh config set and gh alias set change that tracked file.
Review the diff and keep private values out of it.

## Authenticate

On a new machine, dot init offers gh auth login and then installs the extensions.
To do it yourself:

```fish
gh auth login
```

Dots does not copy credentials. Authentication stays in local hosts.yml,
excluded from Git and Stow. The HOME configuration directory stays local with managed file links.
If GH_CONFIG_DIR or XDG_CONFIG_HOME redirects gh elsewhere, doctor fails and names the
directory gh reads. Dot stow links only ~/.config/gh/config.yml, so unset the variable or
link config.yml in that directory yourself.

## Manage extensions

Declare sources in [extensions.txt](../../../stow/gh/.config/gh/extensions.txt).
Dot init installs missing extensions through Socket Firewall.
After editing the list, run dot init --only gh.
Dot update installs missing extensions and offers updates for listed sources only. Versions are not pinned.
Removing a source does not uninstall it. Downloaded code stays local.
Doctor checks the configuration link and missing extensions.
