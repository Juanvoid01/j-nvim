#!/usr/bin/env bash
set -euo pipefail

while true; do
  missing=()
  for tool in nvim git sh dirname cmp mkdir cp head mktemp rm env; do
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

if cmp -s -- "$source_dir/init.lua" "$destination"; then
  printf 'Already installed at %s\n' "$destination"
elif [[ -e "$destination" || -L "$destination" ]]; then
  printf 'Move your existing config at %s before running this installer.\n' "$destination" >&2
  exit 1
else
  cp -- "$source_dir/init.lua" "$destination"
  printf 'Installed to %s\n' "$destination"
fi
