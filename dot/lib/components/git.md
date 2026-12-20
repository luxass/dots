# Git configuration

Edit the public defaults in [the tracked configuration](../../../stow/git/.config/git/config).
Git reads it through ~/.config/git/config. Keep private identities and credentials
outside the repo. Automatic commit signing and the 1Password signing program stay enabled.

## Set a public signing key

Enable the 1Password SSH agent, then list its public keys:

```fish
ssh-add -L
```

Set user.signingkey to the relevant public key in the tracked configuration.
Never copy private keys or a work-only identity into that file.
Review the diff before committing.

## Add a private identity

Run dot init --only git to create comment-only starter files if they are absent:

```text
~/.config/git/local.conf
~/.config/git/extras/work.conf
```

The same step also does what dot hooks does: it sets the repository hooks and filters.
Existing files and symlinks are preserved. These paths are excluded from Git and Stow.
The public configuration includes local.conf last.

Fill in and uncomment name, email, and signingkey together in extras/work.conf.
Use a public signing key or key reference. Keep private keys in your agent or 1Password.
Then enable the appropriate folder or remote include examples in local.conf.
Replace example paths and organizations with your own local values.

Folder rules match Git's metadata directory. For linked worktrees, that directory
can belong to the main repository. Remote-matched profiles must not define remote URLs.
Relative include paths resolve beside the including file. The last matching value wins,
so put more specific rules last. Keep identity overrides inside conditional profiles.
Unconditional overrides apply to every repository.

From the affected repository, inspect the selected identity before committing:

```fish
git config --show-origin --get user.name
git config --show-origin --get user.email
git config --show-origin --get user.signingkey
git config --show-origin --get commit.gpgsign
```

Do not paste private identity output into public reports. An independent ~/.gitconfig
is read after the XDG configuration and can override it. Dot leaves independent
files unchanged. Doctor accepts local identities without printing their values.

## Certificates on macOS

Git uses Homebrew's ca-certificates bundle at
/opt/homebrew/etc/ca-certificates/cert.pem. Homebrew maintains it in place.
Do not change Apple's system bundle or disable TLS verification.
Repository configuration and environment variables can override the global setting.
This configuration does not change curl or Python.

## Linux

The public configuration names macOS paths: Homebrew's CA bundle and 1Password's
op-ssh-sign. dot init --only git links ~/.config/git/platform.conf to the tracked
[linux.conf](../../../stow/git/.config/git/linux.conf) on Linux and
[macos.conf](../../../stow/git/.config/git/macos.conf) on macOS. The public configuration
includes platform.conf before local.conf.

macos.conf sends GitHub URLs over SSH with the 1Password agent. Linux keeps HTTPS, because
it has no GitHub SSH key.

linux.conf uses the system bundle at /etc/ssl/certs/ca-certificates.crt, turns off
core.fsmonitor (Git's monitor supports only macOS and Windows), and signs with ssh-keygen.
Commit signing stays on. ssh-keygen signs with the public user.signingkey through the SSH
agent, so connect with the 1Password agent forwarded:

```fish
ssh -A my-server
```

At the machine's own keyboard, nothing is forwarded. Point `SSH_AUTH_SOCK` at a local agent
that holds the signing key, such as the 1Password app's agent at `~/.1password/agent.sock`.
Without an agent that holds the signing key, commits fail instead of going out unsigned.

linux.conf also includes ~/.config/git/credentials.conf when it exists. On exe.dev devboxes,
infra writes it: [git-credential-github-app](https://github.com/luxass/git-credential-github-app)
as GitHub's credential helper, the bot author, and commit signing turned off. The linux_extras
component installs the helper. Dots itself holds no credentials.
Doctor checks the platform.conf link and the effective CA bundle.
