#!/usr/bin/env bash
# verify-cache.sh CACHE_URL PUBLIC_KEY ROOT...
#
# Checks that what the cache serves is what this machine built. For every path
# in the closures of ROOT..., the cache (or cache.nixos.org, for what cachix
# leaves to it) must serve a NAR with the local hash, and the cache's own paths
# must be signed with PUBLIC_KEY. `cachix push` skips a path the cache already
# holds, so its success alone would not notice one that someone else put there.
set -euo pipefail

if [ $# -lt 3 ]; then
  echo "usage: verify-cache.sh CACHE_URL PUBLIC_KEY ROOT..." >&2
  exit 2
fi
export CACHE_URL="$1" PUBLIC_KEY="$2"
shift 2

# Without the empty substituters, Nix looks for a path STORE lacks in every
# cache the machine is configured with. On the runner some of those are
# unreachable by design, and each miss waited for their timeouts.
nar_hash() { # STORE PATH; prints nothing if the store lacks the path
  nix path-info --json --json-format 1 --option substituters "" --store "$1" "$2" 2>/dev/null | jq -r '.[] | .narHash // empty' || true
}

check_path() {
  local path="$1" want got
  want=$(nar_hash daemon "$path")
  if [ -z "$want" ]; then
    echo "UNREADABLE $path"; return
  fi
  got=$(nar_hash "$CACHE_URL" "$path")
  if [ -n "$got" ]; then
    if [ "$got" != "$want" ]; then
      echo "DIFFERS $path: local $want, cache $got"; return
    fi
    if ! nix store verify --no-contents --sigs-needed 1 --store "$CACHE_URL" \
      --trusted-public-keys "$PUBLIC_KEY" "$path" 2>/dev/null; then
      echo "UNSIGNED $path"
      return
    fi
    echo "cache $path"
    return
  fi
  got=$(nar_hash https://cache.nixos.org "$path")
  if [ -z "$got" ]; then
    echo "MISSING $path"; return
  fi
  if [ "$got" != "$want" ]; then
    echo "DIFFERS $path: local $want, cache.nixos.org $got"; return
  fi
  echo "nixos $path"
}
export -f nar_hash check_path

# Nix remembers for weeks what a cache served. Without a lookup cache of its
# own, this check passed on paths deleted from the cache (2026-12-22).
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export XDG_CACHE_HOME="$work/cache"
report="$work/report"
paths=$(nix path-info -r "$@" | sort -u)
# shellcheck disable=SC2016  # expanded by the inner bash
xargs -P 16 -I{} bash -c 'check_path "$1"' _ {} <<<"$paths" >"$report"

total=$(wc -l <<<"$paths")
ours=$(grep -c '^cache ' "$report" || true)
nixos=$(grep -c '^nixos ' "$report" || true)
echo "$total paths: $ours from $CACHE_URL, $nixos from cache.nixos.org"
if [ $((ours + nixos)) -ne "$total" ] || [ "$ours" -eq 0 ]; then
  grep -vE '^(cache|nixos) ' "$report" >&2 || true
  echo "verify-cache: the cache does not serve what this machine built" >&2
  exit 1
fi
