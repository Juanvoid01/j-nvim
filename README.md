# j-nvim

My personal Neovim config in a single `init.lua`, with no third-party plugins. It includes a custom statusline, Git change signs, and these shortcuts.

- `F2` toggles the file explorer.
- `F3` toggles relative line numbers.
- `F4` toggles the terminal.
- `F5` toggles the live Git diff.

Run `./install.sh` from this repo, then open Neovim. The script installs to `${XDG_CONFIG_HOME:-$HOME/.config}/nvim/init.lua` and asks you to move a different existing `init.lua` first. Git powers the Git features.
