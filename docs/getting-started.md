# First-time setup

You need Omarchy 4, a GitHub account, and three tools:

```sh
omarchy pkg add github-cli jq age
gh auth login
omarchy plugin add https://github.com/tymurbogach/replicant --enable
```

The commands below assume that `replicant` is on your `PATH`. To put it there, run
`~/.config/omarchy/plugins/io.github.tymurbogach.replicant/bin/replicant link`.

## The first machine

1. Click the Replicant icon in your bar.
2. Press **Create private repo**. Choose a name, and SSH or HTTPS.
3. Press **Create encryption key**. It encrypts your SSH keys and `.env` files.
4. Press **Save to GitHub**.
5. Export the key to a place outside the repo, such as a password manager or a USB drive:

   ```sh
   replicant key export /path/to/identity.txt
   ```

> [!WARNING]
> Keep that export. It is the only way to read your secrets on another machine, or after a
> reinstall.

Setup needs GitHub to answer that the repo is **private**. Any other answer stops it before it
changes anything on this machine. Check `gh auth login` and the network, then try again.

Every later push asks the same question, so each machine needs `gh auth login`. Without an answer,
the save stays on this machine, and `replicant push` sends it later.

In a terminal, the same steps are `replicant create --push`, `replicant key init` and
`replicant save --all --auto`.

## Every other machine

1. Install the plugin, and click its icon.
2. Press **Clone existing** and give the address of your repo.
3. Import the key. Do not create a second one: Replicant refuses it, because two keys cannot read
   one vault.

   ```sh
   replicant key import /path/to/identity.txt
   ```

4. Open **Restore** and press **Preview**. It shows each change and writes nothing.
5. Press **Restore everything**, or restore one area.

The remote must hold a complete Replicant repo. If it is empty, go back to the first machine and
create it there.

In a terminal, the same steps are `replicant clone <url>`, `replicant key import <file>`,
`replicant restore` for the preview, and `replicant restore --apply`.

## Next

Open a file in **Configs** to choose who syncs it. Set `hypr/monitors.lua` and anything else that
describes one machine to its profile. The [guide](guide.md) explains the rest.
