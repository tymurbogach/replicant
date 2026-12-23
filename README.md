<h1 align="center">Replicant</h1>

<p align="center">
  <b>Your Omarchy setup, on every machine.</b><br>
  Save it from the bar. Restore it the way Omarchy expects. Keep it in one private repo of your own.
</p>

<p align="center">
  <img src="preview.png" alt="Replicant: the Overview and Settings tabs of the panel" width="880">
</p>

## Install

```bash
omarchy plugin add https://github.com/tymurbogach/replicant --enable
```

Then click the icon in your bar and press **Create private repo**.
[First-time setup](docs/getting-started.md) shows each step.

<details>
<summary>Install without questions</summary>

```bash
omarchy plugin add https://github.com/tymurbogach/replicant --yes
omarchy plugin enable io.github.tymurbogach.replicant --section center --after omarchy.clock
```

</details>

## Why not just copy dotfiles

A copied file is only half of a restore. Each part of Omarchy has one correct way back.

| | Copying dotfiles | Replicant |
| --- | --- | --- |
| **Theme** | Copies `theme.name`, or 556 MB of wallpapers | Records the git origin, and applies the theme again |
| **Hyprland** | Copies the Lua | Copies it, reloads, **and** checks for config errors |
| **Terminals** | Wait for a reboot | Restarts them |
| **Plugins** | Commits the source of somebody else | Records each origin, and installs it when you ask |
| **Shortcuts** | Saves every binding on the machine | Tracks only *your* overrides |
| **Secrets** | Plain text in a repo, or left behind | Encrypted with a post-quantum age key |
| **Desktop and laptop** | One overwrites the other | Each keeps its own copy of what must differ |

## Four tabs

<table>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/overview.png" alt="Overview"><br>
      <b>Overview.</b> What changed, on which machine, and the one button that saves it.</td>
    <td width="50%" valign="top"><img src="docs/images/configs.png" alt="Configs"><br>
      <b>Configs.</b> Every file, its state, and who syncs it: every machine, one profile, or nobody.</td>
  </tr>
  <tr>
    <td width="50%" valign="top"><img src="docs/images/settings.png" alt="Settings"><br>
      <b>Settings.</b> Change a value here. It is applied, and saved, at once.</td>
    <td width="50%" valign="top"><img src="docs/images/restore.png" alt="Restore"><br>
      <b>Restore.</b> Preview it, restore it, and undo it. Every overwritten file keeps a backup.</td>
  </tr>
</table>

- **46 paths out of the box**: 43 configs and 3 secrets, plus any file or folder that you add.
- **96 settings from the panel**, each with a way back to the Omarchy default and to your repo.
- **Every file says where it stands**: **●** unsaved, **↓** to restore, **↑** to push, **✓** saved,
  **○** default, **⊘** off, **·** not here, **⚠** locked.
- **It never saves over another machine.** A file that came from your laptop asks to be restored,
  not saved.
- **It never shows a secret.** The panel gives a kind, a mode and a count, and never a value.

The [guide](docs/guide.md) explains each part, with its command.

## Second machine

```bash
omarchy plugin add https://github.com/tymurbogach/replicant --enable
P=~/.config/omarchy/plugins/io.github.tymurbogach.replicant
$P/bin/replicant clone https://github.com/<you>/<repo>
$P/bin/replicant key import /path/to/identity.txt   # the key that the first machine exported
```

Then open **Restore** and press **Preview**. Nothing changes until you press **Restore**.

## Everyday commands

The panel does not need a terminal. For scripts, run `$P/bin/replicant link` once, then:

```bash
replicant status              # what changed, what is pushed, what is not
replicant save --all          # copy, commit and push
replicant pull                # bring what another machine saved
replicant restore             # a preview; add --apply to write
replicant doctor              # check the tools, the key and the repo
```

To move the icon, run
`omarchy bar move io.github.tymurbogach.replicant --section <left|center|right>`.

## Safe by default

- A restore, a reset and a purge print their plan first, and write only with `--apply`.
- Every file that Replicant overwrites stays beside it as `<file>.bak.<epoch>`.
- The key stays on your machine. The repo holds only its public half.
- Every push first asks GitHub if your repo is **private**. Any other answer stops the push, and
  your commit waits on this machine.
- Nothing outside your home folder is written without a word. You get the exact `sudo` command.

## Requirements

Omarchy 4 (Quattro), and three tools. `replicant doctor` names the ones that are missing.

```bash
omarchy pkg add github-cli jq age
```

## Remove

> [!WARNING]
> `purge --repo` also deletes the secret key of this machine. Export the key first, with
> `replicant key export <path>`. Without a copy of it, nobody can read the secrets in your repo.

`purge` lives inside the plugin, so run it **before** you remove the plugin:

```bash
P=~/.config/omarchy/plugins/io.github.tymurbogach.replicant
$P/bin/replicant purge                 # show what is on disk, and change nothing
$P/bin/replicant purge --apply --repo  # remove it, the local clone and the key included
omarchy plugin remove io.github.tymurbogach.replicant
```

Your repo on GitHub is not touched.

## Docs

- [First-time setup](docs/getting-started.md)
- [Guide](docs/guide.md): every part of the panel, and its command
- [Repository format](docs/SPEC.md)
- [Contributing](CONTRIBUTING.md)

## License

MIT. See [LICENSE](LICENSE).
