#!/usr/bin/env bash
set -euo pipefail

force=false
for arg in "$@"; do
  case $arg in
    -f|--force) force=true ;;
    -h|--help)
      echo 'Usage: ./install.sh [-f|--force]'
      echo '  -f, --force  Replace init.lua and rebuild selected parsers and queries.'
      exit 0 ;;
    *) printf 'Unknown option: %s. Try --help.\n' "$arg" >&2; exit 2 ;;
  esac
done

while true; do
  missing=()
  for tool in nvim git sh cat dirname cmp mkdir cp mv head mktemp rm env; do
    if ! command -v "$tool" >/dev/null 2>&1; then
      missing+=("$tool")
    fi
  done
  (( ${#missing[@]} )) || break
  printf 'Missing required commands: %s\nPlease install them before continuing (nvim is usually packaged as neovim).\n' "${missing[*]}" >&2
  [[ -t 0 ]] || exit 1
  read -r -p 'Installed them in another terminal? Recheck now [y/N] ' answer || exit 1
  [[ $answer =~ ^[Yy]([Ee][Ss])?$ ]] || exit 1
done

if ! command -v gh >/dev/null 2>&1; then
  printf 'Optional: install GitHub CLI (gh) for PR details. Local Git features work without it.\n' >&2
  if [[ -t 0 ]]; then
    read -r -p 'Continue without gh? [Y/n] ' answer || exit 1
    [[ -z $answer || $answer =~ ^[Yy]([Ee][Ss])?$ ]] || exit 1
  fi
fi

source_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/nvim"
destination="$config_dir/init.lua"

mkdir -p -- "$config_dir"

# Rename a staged copy so an existing symlink or loaded library is never
# written through, and a failed copy leaves the installed file intact.
install_file() (
  local tmp
  [[ ! -d $2 ]] || { printf 'Expected a file at %s\n' "$2" >&2; exit 1; }
  tmp=$(mktemp -d "${2%/*}/.install.XXXXXXXX") || exit 1
  trap 'rm -rf -- "$tmp"' EXIT
  cp -- "$1" "$tmp/new" && mv -f -- "$tmp/new" "$2"
)

if cmp -s -- "$source_dir/init.lua" "$destination"; then
  printf 'Already installed at %s\n' "$destination"
elif ! "$force" && [[ -e "$destination" || -L "$destination" ]]; then
  printf 'Move the existing config at %s or run ./install.sh --force to replace it.\n' "$destination" >&2
  exit 1
else
  install_file "$source_dir/init.lua" "$destination"
  printf 'Installed to %s\n' "$destination"
fi

# A normal unattended install stays offline. Select individual parsers with
# J_NVIM_PARSERS="cpp rust qml" or use "all".
selected=()
if [[ -n ${J_NVIM_PARSERS:-} ]]; then
  read -ra selected <<< "$J_NVIM_PARSERS"
  if [[ $J_NVIM_PARSERS == all ]]; then selected=(c cpp rust qml); fi
elif [[ -t 0 ]]; then
  echo 'Optional Tree-sitter parsers (GitHub download and local build). Skip for built-in or regex highlighting.'
  prompt="Install if missing"
  if "$force"; then prompt="Install or rebuild"; fi
  for lang in c cpp rust qml; do
    case $lang in
      c) label='C (usually included with Neovim)' ;;
      cpp) label='C++' ;;
      rust) label='Rust' ;;
      qml) label='QML' ;;
    esac
    read -r -p "$prompt: $label parser? [y/N] " answer || break
    if [[ $answer =~ ^[Yy]([Ee][Ss])?$ ]]; then selected+=("$lang"); fi
  done
fi
(( ${#selected[@]} )) || exit 0

# Check existing parsers before asking for a compiler. Run in a fresh process
# so the parser and queries are resolved exactly as they are at startup.
check_parser() {
  J_LANG="$1" J_STAGE="${2:-}" nvim --headless -i NONE -u NONE \
    '+lua if vim.env.J_STAGE then vim.opt.runtimepath:prepend(vim.env.J_STAGE) end' \
    '+lua local ok, q = pcall(vim.treesitter.query.get, vim.env.J_LANG, "highlights"); if not ok or not q then vim.cmd("cquit") end' +qa
}

find_compiler() {
  local candidate
  for candidate in "${CC:-}" cc gcc clang g++; do
    if [[ -n $candidate ]] && command -v "$candidate" >/dev/null 2>&1; then
      compiler=$candidate
      return 0
    fi
  done
  return 1
}

# Append local captures to each grammar's upstream highlighting rules.
extra_queries() {
  case $1 in
    cpp) cat <<'SCM'

; Distinguish built-ins and control flow from the broader upstream captures.
(namespace_identifier) @namespace
((field_identifier) @variable.member (#set! "priority" 95))
((auto) @type.builtin (#set! "priority" 105))
("nullptr" @constant.builtin (#set! "priority" 105))
(["catch" "throw" "try" "co_return" "co_yield" "co_await"] @keyword.exception
 (#set! "priority" 105))
SCM
      ;;
    rust) cat <<'SCM'

((identifier) @variable (#set! "priority" 95))
[(integer_literal) (float_literal)] @number
["if" "else" "match" "return" "while" "loop" "for" "break" "continue"] @keyword.conditional
SCM
      ;;
    qmljs) cat <<'SCM'

; The upstream QML query covers bindings and signals. Include common JS expressions.
((identifier) @variable (#set! "priority" 95))
(ui_object_definition type_name: (_) @type)
(ui_object_definition_binding type_name: (_) @type)
(type_identifier) @type
(property_identifier) @property
(comment) @comment
[(string) (template_string)] @string
(number) @number
[(true) (false) (null)] @constant.builtin
(function_declaration name: (identifier) @function)
(call_expression function: (identifier) @function.call)
(call_expression function: (member_expression property: (property_identifier) @function.call))
["function" "const" "var" "let" "new"] @keyword
["if" "else" "return" "for" "while"] @keyword.conditional
SCM
      ;;
  esac
}

build_parser() (
  set -e
  local stage src query
  local -a sources
  stage=$(mktemp -d)
  trap 'rm -rf -- "$stage"' EXIT
  src="$stage/source"
  git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$tag" \
    "https://github.com/$repo.git" "$src"
  [[ $(git -C "$src" rev-parse HEAD) == "$revision" ]] || { echo "Unexpected $tag revision" >&2; exit 1; }

  mkdir -p "$stage/parser" "$stage/queries/$lang"
  sources=("$src/src/parser.c")
  if [[ -f "$src/src/scanner.c" ]]; then sources+=("$src/src/scanner.c"); fi
  "$compiler" -x c -O2 -fPIC -shared -I"$src/src" "${sources[@]}" -o "$stage/parser/$lang.so"

  query="$stage/queries/$lang/highlights.scm"
  # Neovim reads inheritance directives at the very start of a query.
  {
    if [[ $lang == cpp ]]; then echo '; inherits: c'; fi
    cat "$src/queries/highlights.scm"
    extra_queries "$lang"
    # Keep upstream attribution with the installed rules.
    printf '\n; %s @ %s\n' "$repo" "$revision"
    while IFS= read -r line || [[ -n $line ]]; do
      printf '; %s\n' "$line"
    done < "$src/LICENSE"
  } > "$query"
  [[ -s "$stage/parser/$lang.so" ]]
  check_parser "$lang" "$stage"
  mkdir -p "$config_dir/parser" "$config_dir/queries/$lang"
  local rules="$config_dir/queries/$lang/highlights.scm"
  if [[ -e $rules || -L $rules ]]; then
    cp -P -- "$rules" "$stage/previous"
  fi
  install_file "$query" "$rules"
  if ! install_file "$stage/parser/$lang.so" "$config_dir/parser/$lang.so"; then
    if [[ -e $stage/previous || -L $stage/previous ]]; then
      mv -f -- "$stage/previous" "$rules"
    else
      rm -f -- "$rules"
    fi
    exit 1
  fi
  printf 'Installed %s parser and queries in %s\n' "$lang" "$config_dir"
)

for lang in "${selected[@]}"; do
  case $lang in
    c) repo=tree-sitter/tree-sitter-c; tag=v0.23.4; revision=3efee11f784605d44623d7dadd6cd12a0f73ea92 ;;
    cpp) repo=tree-sitter/tree-sitter-cpp; tag=v0.23.4; revision=f41e1a044c8a84ea9fa8577fdd2eab92ec96de02 ;;
    rust) repo=tree-sitter/tree-sitter-rust; tag=v0.23.2; revision=cad8a206f2e4194676b9699f26f6560d07130d3f ;;
    qml|qmljs) lang=qmljs; repo=yuja/tree-sitter-qmljs; tag=0.3.1; revision=de96ed62abded51fcdfcbeaaa120e0dd0d20c697 ;;
    *) printf 'Unknown parser: %s\n' "$lang" >&2; continue ;;
  esac
  if ! "$force" && check_parser "$lang"; then
    printf '%s parser and queries already available.\n' "$lang"
    continue
  fi
  for target in "$config_dir/parser/$lang.so" "$config_dir/queries/$lang/highlights.scm"; do
    if ! "$force" && [[ -e $target || -L $target ]]; then
      printf 'Keeping existing %s. Skipping %s.\n' "$target" "$lang" >&2
      continue 2
    fi
  done
  until find_compiler; do
    echo 'Optional: install GCC or Clang in another terminal (Ubuntu: sudo apt install build-essential).' >&2
    if [[ ! -t 0 ]] || ! read -r -p 'Recheck for a compiler? [y/N] ' answer || [[ ! $answer =~ ^[Yy]([Ee][Ss])?$ ]]; then
      echo 'Skipping remaining builds. Regex highlighting is available.'
      exit 0
    fi
  done
  printf 'Building %s with %s...\n' "$lang" "$compiler"
  # Keep errexit inside the build subshell while allowing later builds to run.
  set +e
  build_parser
  result=$?
  set -e
  if (( result != 0 )); then
    printf 'Could not install %s. Keeping existing highlighting.\n' "$lang" >&2
  fi
done
