#!/bin/sh
set -eu

if [ "${1:-}" = state ]; then
  hyprctl --batch -j "monitors;workspaces;clients" |
    jq -esc 'select(length == 3 and all(.[]; type == "array")) | {monitors:.[0],workspaces:.[1],clients:.[2]}'
  exit
fi

original=$(readlink -f "$HOME/.local/state/omarchy/current/background" 2>/dev/null || true)
# A keepLoaded 1.0 service still invokes this script without arguments until restart.
if [ "$#" -eq 0 ]; then
  hyprctl --batch -j "monitors;workspaces;clients" |
    jq -esc --arg background "$original" 'select(length == 3) | {monitors:.[0],workspaces:.[1],clients:.[2],background:$background}'
  exit
fi
[ "$1" = wallpaper ] || exit 2
background=""
dir="${XDG_CACHE_HOME:-$HOME/.cache}/abhip05-mission-control"

# The wallpaper can be private, so the cache is readable by this user only.
umask 077

# Use the cache folder only if it is a real folder (not a link) that this user
# owns, and make it 700. That also hides a cache made by version 1.0.0, even on
# runs that don't use the cache.
cache_ready() {
  [ -d "$dir" ] && [ ! -L "$dir" ] && [ -O "$dir" ] && chmod 700 "$dir" 2>/dev/null
}
if [ -d "$dir" ]; then
  cache_ready || true
fi

if [ -n "$original" ] && [ -f "$original" ]; then
  background=$original
  if command -v magick >/dev/null 2>&1; then
    size=${2:?missing display size}
    key=$(printf '%s %s' "$(stat -c '%n %Y %s' "$original")" "$size" | md5sum | cut -d' ' -f1)
    copy="$dir/$key.jpg"
    mkdir -p "$dir" 2>/dev/null || true
    if cache_ready; then
      if [ ! -f "$copy" ] || [ -L "$copy" ]; then
        rm -f "$dir"/*.jpg "$dir"/*.part
        if magick "$original[0]" -resize "${size}^" -quality 88 "jpg:$copy.part" 2>/dev/null; then
          mv "$copy.part" "$copy"
        else
          rm -f "$copy.part"
        fi
      fi
      if [ -f "$copy" ] && [ ! -L "$copy" ] && chmod 600 "$copy" 2>/dev/null; then
        background=$copy
      fi
    fi
  fi
fi

printf '%s' "$background"
