# j-nvim

My personal Neovim config in a single `init.lua`, with no third-party plugins. It includes a custom statusline, Git change signs, and these shortcuts.

- `F2` toggles the file explorer.
- `F3` toggles relative line numbers.
- `F4` toggles the terminal.
- `F5` or the **Diff** button at the top right of the code pane toggles the live Git diff.
- In diff view, use `F6` (↑) for the previous change and `F7` (↓) for the next. The counter above the diff pane starts at zero and tracks the last block start you passed. Between blocks, ↑ returns to the preceding change and ↓ jumps to the following one. Each block has clickable arrows on the blank row above it for jumping to its neighbors. Hover in normal mode to see the shortcuts.

Run `./install.sh` from this repo, then open Neovim. The script installs to `${XDG_CONFIG_HOME:-$HOME/.config}/nvim/init.lua` and asks you to move a different existing `init.lua` first. Git powers the Git features.
