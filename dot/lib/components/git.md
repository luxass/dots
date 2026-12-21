# Git configuration

Edit the public defaults in [the tracked configuration](../../../stow/git/.config/git/config).
Git reads it through ~/.config/git/config. Keep private identities and credentials
outside the repo. Git signs personal commits and tags with SSH on both platforms.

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

Linux uses the system CA bundle and disables core.fsmonitor. Git uses ssh-keygen
to request a signature from the agent for the public key in `user.signingkey`.
Without that key, signing fails. Do not export the private key.

On a Linux desktop, enable the SSH agent in 1Password under Settings → Developer.
Open a new Fish terminal. In a Wayland or X11 session, interactive Fish selects
`~/.1password/agent.sock` if the socket exists and `SSH_AUTH_SOCK` is empty.
Fish keeps any existing agent and skips this selection in SSH sessions.

For a trusted remote host, forward the Mac's 1Password agent for one connection.
Run this in a local Mac terminal, not in the remote shell:

```fish
ssh -S none -o 'ForwardAgent="~/Library/Group Containers/2BUA8C4S2C.com.1password/t/agent.sock"' lucas@phantom
```

Approve requests on the Mac. `-S none` prevents reuse of a shared SSH connection.
Other processes with access to the forwarded socket can also request signatures.
Close the SSH session when done. A separate Rex session does not inherit this socket.

Use an SSH remote such as `git@github.com:OWNER/REPO.git` for personal repositories.
Unlike macOS, Linux leaves HTTPS URLs unchanged so unattended public updates work
with 1Password locked. GitHub authentication and commit signing can use different
keys from the same agent. Neither requires a personal `gh` login.

linux.conf also includes ~/.config/git/credentials.conf when it exists. On exe.dev devboxes,
infra writes it: [git-credential-github-app](https://github.com/luxass/git-credential-github-app)
as GitHub's credential helper, the bot author, and commit signing turned off. The linux_extras
component installs the helper. Dots itself holds no credentials.
Doctor checks the platform.conf link and the effective CA bundle.
