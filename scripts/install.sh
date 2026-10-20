#!/usr/bin/env bash
# Links the spoon from this checkout into Hammerspoon and loads it at startup. Idempotent.
set -euo pipefail

repo=$(cd "$(dirname "$0")/.." && pwd -P)
spoons="$HOME/.hammerspoon/Spoons"
init="$HOME/.hammerspoon/init.lua"
config_dir="$HOME/.config/limelight"

mkdir -p "$spoons" "$config_dir"
ln -sfn "$repo/Limelight.spoon" "$spoons/Limelight.spoon"

if ! grep -qs 'loadSpoon("Limelight")' "$init"; then
  [[ -s $init ]] && printf '\n' >> "$init"
  cat >> "$init" <<'LUA'
require("hs.ipc")
hs.loadSpoon("Limelight")
spoon.Limelight:start()
LUA
fi

[[ -e $config_dir/config.lua ]] || cp "$repo/examples/config.lua" "$config_dir/config.lua"

echo "Linked $spoons/Limelight.spoon -> $repo/Limelight.spoon"
echo "Config: $config_dir/config.lua"
