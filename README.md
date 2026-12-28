# j-nvim

My personal Neovim config in a single `init.lua`, with no third-party plugins. It includes a custom statusline, Git change signs, and these shortcuts.

- `F2` toggles the file explorer.
- `F3` toggles relative line numbers.
- `F4` toggles the terminal.
- `F5` or the **Diff** button at the top right of the code pane toggles the live Git diff.
- In diff view, use `F6` (↑) for the previous change and `F7` (↓) for the next. Opening Diff centers the first change in the editor. The counter shows the last block you reached and reads zero above the first change. Between blocks, ↑ returns to the preceding change and ↓ jumps to the following one. Each block has clickable arrows on the blank row above it for jumping to its neighbors. Hover in normal mode to see the shortcuts.
- `F8` toggles inline Git blame. Enabled by default, it shows the author, age and commit subject after 300 ms on a line. It follows `HEAD` in every comparison mode and labels local edits, including unsaved ones, as **Uncommitted changes**.

## Dependencies

- **Neovim** (`nvim`) with the bundled netrw explorer. No plugin manager is needed.
- **Git** (`git`) for local comparisons, change signs, the explorer and inline blame.
- **GIO** (`gio`, provided by `libglib2.0-bin` on Ubuntu) for moving explorer entries to Trash. If Trash is unavailable, deletion stops.
- **Optional GitHub CLI** (`gh`) for PR numbers and base branches. Run `gh auth login` to enable GitHub lookups. Local comparisons work without it.

The installer uses Bash. The installer and config also use `sh` and standard Unix utilities (`cat`, `dirname`, `cmp`, `mkdir`, `cp`, `mv`, `head`, `mktemp`, `rm` and `env`). Tested with Neovim 0.9.5 and Git 2.43.0.

## Installation

On Ubuntu 24.04, install the main dependencies with `sudo apt install neovim git`. Add `gh` if you want GitHub PR details.

Run `./install.sh` from this repo. It checks for missing commands before writing files. You can install missing tools in another terminal and ask the script to check again. If only `gh` is missing, you can continue without it. In non-interactive mode, missing required commands stop installation and missing `gh` produces a warning.

The script copies `init.lua` to `${XDG_CONFIG_HOME:-$HOME/.config}/nvim/init.lua`. By default it stops if a different config already exists. Run `./install.sh --force` (or `./install.sh -f`) to overwrite `init.lua` and rebuild only the parsers you select. Unselected parsers and unrelated files stay in place. Start Neovim with `nvim .`.

## Optional Tree-sitter highlighting

Choose optional parsers by number or name, separated by commas or spaces. For example, enter `2,4,5,6,13` for C++, QML, JavaScript, CMake and Lua. Choose **A** for all, or **N** or Enter to skip installation. Neovim still uses compatible parsers already on your machine, including the C and Lua parsers bundled with Neovim 0.9.5.

| Number | Parser | Number | Parser | Number | Parser |
|---|---|---|---|---|---|
| 1 | C | 6 | CMake | 11 | Markdown |
| 2 | C++ | 7 | Python | 12 | Bash |
| 3 | Rust | 8 | XML | 13 | Lua |
| 4 | QML | 9 | JSON | 14 | Elixir |
| 5 | JavaScript | 10 | YAML | | |

Both Tree-sitter and regex highlighting use the Dark+ palette in `init.lua`. Qt resource files (`.qrc`) and SVG use XML. Repository manifests (`.repos`) use YAML. Standalone JavaScript files get extra highlighting for Qt’s `.pragma` and `.import` directives. The Markdown parser highlights block structure. Elixir covers `.ex` and `.exs` files; HEEx templates need a separate grammar and are not included. Neovim detects CMakeLists.txt, headers and templates such as `.cpp.in` using its filetype rules.

DDS IDL uses regex highlighting for annotations such as `@key` and `@appendable`, fixed-width types and bitfields. It needs no additional parser.

For each selected missing parser, the script downloads a pinned grammar from GitHub and compiles its generated C sources locally. It looks for `CC`, `cc`, `gcc`, `clang` or `g++`. If none is available, install a compiler in another terminal (on Ubuntu, `sudo apt install build-essential`) and choose to recheck, or decline to continue with regex highlighting. No Rust toolchain, Qt SDK or Tree-sitter CLI is needed.

The script tests each build in Neovim before placing the library in `parser/` and its highlight rules in `queries/` beside the installed `init.lua`. Without `--force`, it keeps existing parser and query files. A failed download or build does not block the other languages. Rerun the installer to add more parsers later.

Non-interactive installs skip downloads by default. To choose languages explicitly, run one of these commands.

```sh
J_NVIM_PARSERS="cpp rust qml" ./install.sh
J_NVIM_PARSERS=all ./install.sh
```

The grammar repositories and pinned revisions are listed in `install.sh`. The installer combines custom highlighting rules with the available upstream rules and includes the upstream notice as comments in each installed query.

## Reading text and Markdown

Plain `.txt` files and Markdown files wrap at word boundaries without adding line breaks to the file. Continuation lines keep their indentation and start with `↪`. Neovim keeps five lines of context around the cursor when space allows. Diff wraps text to each pane’s width and adds blank screen rows to keep changes aligned without editing the file.

In Normal and Visual modes, `j` and `k` move by screen line. Counts such as `5j` still move by file line.

## File explorer

When you start with `nvim .`, press Enter or click a file to open it on the right. The explorer stays on the left and reuses the editor pane for later selections. Press `F2` to hide or reopen it.

The sidebar defaults to 22% of the window width. A single header replaces the netrw banner. It shows the folder name when space permits and counts modified (**M**), added (**A**) and deleted (**D**) files for the selected Git range. The button shows the current view. Click **All files** to filter to changes and their parent folders. Click **Only modified** to return to the full listing. Narrow windows shorten the labels.

Click anywhere on a folder row or press **Enter** to expand or collapse it inline. This leaves the search directory unchanged. Right-click, double-click or press **Shift+Enter** to open the folder as the explorer root. On local X11 sessions with VTE terminals, the explorer checks whether Shift is held when Enter arrives. Use **→** if your terminal cannot distinguish Shift+Enter. Enter on the root name leaves the cursor in place. Select `../` to go up one directory.

Use **Ctrl-click** to select a row without opening it, or move the cursor in the explorer. The highlighted row stays selected when you return to the editor. Click a header button or press its uppercase letter in the explorer.

| Button | Action |
| --- | --- |
| **[A]** | Add a file |
| **[F]** | Create a folder |
| **[R]** | Rename the selected file or folder |
| **[D]** or **Delete** | Confirm moving the selection to Trash, including folder contents |

New entries go inside the selected folder, beside the selected file, or in the explorer root on a navigation row. Enter accepts a name and Escape cancels. The root and `../` cannot be renamed or trashed.

**Only modified** automatically expands folders containing changes. Folders you collapse stay closed across saves and Git refreshes. **All files** remembers its own expanded folders for the session.

## Git comparison range

Click **Local changes ▾** in the statusline to choose the comparison for this worktree. The menu supports the mouse wheel, hover, click, and keyboard navigation with ↑/↓ or j/k, Enter and Escape.

When GitHub CLI (`gh`) is available, opening the menu checks for an open PR in the background. A matching branch and base show the PR number in the menu and the active PR button. Results are cached for one minute. Comparisons still use local Git refs and work offline.

- **Full PR** compares against the merge base of HEAD and the target branch. Click the branch name on the right or press → to choose a different target. The default comes from the local `origin/HEAD` ref. If it's missing, pick a branch. No fetch or GitHub login is required.
- **Remote** compares directly against the last locally known remote tip, including local edits. It defaults to the current branch’s upstream. Click the remote name or press → on this row to choose another remote independently of Full PR. The branch lists mark the upstream with ↑. The menu shows commits ahead (↑) and behind (↓) when space allows and marks the exact remote commit with ← when it appears in the first-parent history. Selecting that commit with +N includes the commit itself. Use Remote to exclude it. If you’re behind, remote-only changes appear reversed. Fetch separately to update remote refs.
- **Local changes** compares against HEAD, including staged, unstaged and non-ignored untracked files.
- **+N** includes the selected commit, all newer commits and local changes. The list follows first parents, newest first. Selecting +2 compares against the parent of the second commit. New commits extend the range.

All modes show net changes. The statusline and explorer use files on disk. Gutter signs and the F5 preview also reflect unsaved edits. Selections reset to Local changes when switching branches or restarting Neovim.

## Find and replace

Press **Ctrl+F** or click **🔍** beside **Diff** to open the right sidebar. A single-line Visual selection fills the search field. Hover over buttons for descriptions in the command area.

- Type a literal query. **Aa** toggles case sensitivity and **ab** toggles whole words.
- Use **↑** and **↓** or Shift+Enter and Enter to cycle through matches in the open file.
- Press **Tab** to expand Replace and switch fields. Enter in the replacement field replaces one match. Leave the field empty to delete matches. **Replace All** in file mode makes one undoable edit.
- Click **📁** to search the explorer directory recursively. With the explorer hidden, search uses its last directory or the working directory. Click a result to open it at the first match. The scan includes ignored files and skips binary files, symlinks and Git metadata.
- In folder mode **Replace All** opens a review. Click file headings to collapse or expand changes. **Confirm Replace All** writes clean files to disk. Buffers with unsaved edits stay unsaved. Changes are applied per file, so a write failure can leave other files updated.
- Press **Esc** in the sidebar to cancel a review or close search.
