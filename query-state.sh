#!/bin/sh
set -eu

state=$(hyprctl --batch -j "monitors;workspaces;clients" | jq -sc '{monitors:.[0],workspaces:.[1],clients:.[2]}')

original=$(readlink -f "$HOME/.local/state/omarchy/current/background" 2>/dev/null || true)
background=""

if [ -n "$original" ] && [ -f "$original" ]; then
  background=$original
  if command -v magick >/dev/null 2>&1; then
    size=$(printf '%s' "$state" | jq -r '[(.monitors | map(.width) | max) // 1920, (.monitors | map(.height) | max) // 1080] | "\(.[0])x\(.[1])"')
    dir="${XDG_CACHE_HOME:-$HOME/.cache}/abhip05-mission-control"
    key=$(printf '%s %s' "$(stat -c '%n %Y %s' "$original")" "$size" | md5sum | cut -d' ' -f1)
    copy="$dir/$key.jpg"
    # The wallpaper can be private, so the cache is readable by this user only.
    # chmod also tightens a cache made by version 1.0.0 with default permissions.
    umask 077
    if mkdir -p "$dir" 2>/dev/null && chmod 700 "$dir" 2>/dev/null; then
      if [ ! -f "$copy" ]; then
        rm -f "$dir"/*.jpg "$dir"/*.part
        if magick "$original[0]" -resize "${size}^" -quality 88 "jpg:$copy.part" 2>/dev/null; then
          mv "$copy.part" "$copy"
        else
          rm -f "$copy.part"
        fi
      fi
      if [ -f "$copy" ] && chmod 600 "$copy" 2>/dev/null; then
        background=$copy
      fi
    fi
  fi
fi

printf '%s' "$state" | jq -c --arg background "$background" '. + {background: $background}'
