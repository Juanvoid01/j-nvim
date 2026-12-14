#!/usr/bin/env bash
set -euo pipefail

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
