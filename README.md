# j-nvim

My personal Neovim config in a single `init.lua`, with no third-party plugins. It includes a custom statusline, Git change signs, and these shortcuts.

- `F2` toggles the file explorer.
- `F3` toggles relative line numbers.
- `F4` toggles the terminal.
- `F5` or the statusline **Diff** button toggles the live Git diff.
- In diff view, use `F6` (↑) for the previous change and `F7` (↓) for the next. The arrows appear when there's a change in that direction. Click an arrow to jump or hover in normal mode to see its shortcut. The counter shows the current block and total, with a dash when the cursor is outside a change.

Run `./install.sh` from this repo, then open Neovim. The script installs to `${XDG_CONFIG_HOME:-$HOME/.config}/nvim/init.lua` and asks you to move a different existing `init.lua` first. Git powers the Git features.
