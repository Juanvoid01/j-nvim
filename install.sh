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
languages=(c cpp rust qml javascript cmake python xml json yaml markdown bash lua elixir)
labels=(C C++ Rust QML JavaScript CMake Python XML JSON YAML Markdown Bash Lua Elixir)
selected=()
selection=${J_NVIM_PARSERS:-}
if [[ -z $selection && -t 0 ]]; then
  echo 'Optional Tree-sitter parsers (GitHub download and local build)'
  for i in "${!labels[@]}"; do
    printf '%2d. %-14s' "$((i+1))" "${labels[i]}"
    if (( (i+1) % 4 == 0 )); then echo; fi
  done
  printf '\nA. All    N. None (keep existing highlighting)\n'
  if "$force"; then echo 'Selected parsers will be rebuilt.'; fi
  read -r -p 'Numbers or names (e.g. 2,4,5,13) [N]: ' selection || selection=
fi
read -ra choices <<< "${selection//,/ }"
for choice in "${choices[@]}"; do
  case $choice in
    A|a|all|All) selected=("${languages[@]}"); break ;;
    N|n|none|None) selected=(); break ;;
    [1-9]|1[0-4]) choice=${languages[choice-1]} ;;
    qmljs) choice=qml ;;
    *)
      for i in "${!labels[@]}"; do
        if [[ $choice == "${labels[i]}" ]]; then choice=${languages[i]}; break; fi
      done
      ;;
  esac
  if [[ " ${selected[*]} " != *" $choice "* ]]; then selected+=("$choice"); fi
done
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
    cmake) cat <<'SCM'
(normal_command (identifier) @function)
[(if) (elseif) (else) (endif) (foreach) (endforeach) (while) (endwhile)] @conditional
[(function) (endfunction) (macro) (endmacro) (block) (endblock)] @keyword
[(line_comment) (bracket_comment)] @comment
[(quoted_argument) (bracket_argument)] @string
(variable) @variable
((unquoted_argument) @constant (#lua-match? @constant "^[A-Z][A-Z_0-9]+$"))
SCM
      ;;
    javascript) cat <<'SCM'

; Qt directives are outside standard JavaScript. Keep the rest of the
; file on the regular JS grammar and color the directive tokens.
((ERROR) @keyword.import
 (#lua-match? @keyword.import "^%.pragma")
 (#set! "priority" 90))
((ERROR) @keyword.import
 (#lua-match? @keyword.import "^%.import")
 (#set! "priority" 90))
(ERROR [(identifier) (property_identifier)] @keyword.import
 (#any-of? @keyword.import "pragma" "import" "as"))
(ERROR (member_expression property: (property_identifier) @keyword.import)
 (#eq? @keyword.import "import"))
SCM
      ;;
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
    elixir) cat <<'SCM'

; Split control flow, imports and literals from the broader upstream captures.
[(boolean) (nil)] @constant.builtin
(char) @character
((call target: (identifier) @keyword.conditional)
 (#any-of? @keyword.conditional "case" "cond" "for" "if" "receive" "unless" "with"))
((call target: (identifier) @keyword.exception)
 (#any-of? @keyword.exception "raise" "reraise" "throw" "try"))
((call target: (identifier) @keyword.import)
 (#any-of? @keyword.import "alias" "import" "require" "use"))
["do" "end" "else"] @keyword.conditional
["after" "catch" "rescue"] @keyword.exception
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
  local grammar="$src" upstream="$src/queries/highlights.scm" license="$src/LICENSE"
  case $lang in
    xml) grammar="$src/xml"; upstream="$src/queries/xml/highlights.scm" ;;
    markdown) grammar="$src/tree-sitter-markdown"; upstream="$grammar/queries/highlights.scm" ;;
    lua) license="$src/LICENSE.md" ;;
  esac
  sources=("$grammar/src/parser.c")
  if [[ -f "$grammar/src/scanner.c" ]]; then sources+=("$grammar/src/scanner.c"); fi
  "$compiler" -x c -O2 -fPIC -shared -I"$grammar/src" "${sources[@]}" -o "$stage/parser/$lang.so"

  query="$stage/queries/$lang/highlights.scm"
  # Neovim reads inheritance directives at the very start of a query.
  {
    if [[ $lang == cpp ]]; then echo '; inherits: c'; fi
    if [[ $lang != cmake ]]; then cat "$upstream"; fi
    extra_queries "$lang"
    # Keep upstream attribution with the installed rules.
    printf '\n; %s @ %s\n' "$repo" "$revision"
    while IFS= read -r line || [[ -n $line ]]; do
      printf '; %s\n' "$line"
    done < "$license"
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
    javascript) repo=tree-sitter/tree-sitter-javascript; tag=v0.23.1; revision=3a837b6f3658ca3618f2022f8707e29739c91364 ;;
    cmake) repo=uyha/tree-sitter-cmake; tag=v0.5.0; revision=d3f2a7595a9cb44fb331f523fcd6bd186c1c4226 ;;
    python) repo=tree-sitter/tree-sitter-python; tag=v0.23.6; revision=bffb65a8cfe4e46290331dfef0dbf0ef3679de11 ;;
    xml) repo=tree-sitter-grammars/tree-sitter-xml; tag=v0.7.0; revision=4b64dd3a03ec002258d6268d712fd93716d6ab57 ;;
    json) repo=tree-sitter/tree-sitter-json; tag=v0.24.8; revision=ee35a6ebefcef0c5c416c0d1ccec7370cfca5a24 ;;
    yaml) repo=tree-sitter-grammars/tree-sitter-yaml; tag=v0.7.0; revision=b733d3f5f5005890f324333dd57e1f0badec5c87 ;;
    markdown) repo=tree-sitter-grammars/tree-sitter-markdown; tag=v0.3.2; revision=1c8dea73bc0c996d92dd9ebc30dd388716b1c5db ;;
    bash) repo=tree-sitter/tree-sitter-bash; tag=v0.23.3; revision=487734f87fd87118028a65a4599352fa99c9cde8 ;;
    lua) repo=tree-sitter-grammars/tree-sitter-lua; tag=v0.2.0; revision=99fc677e6971c425e8d407f59c77ab897e585c92 ;;
    elixir) repo=elixir-lang/tree-sitter-elixir; tag=v0.3.5; revision=e2d9e6e0e76b0c436fa48a0b8c32a031d0cbdf49 ;;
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
