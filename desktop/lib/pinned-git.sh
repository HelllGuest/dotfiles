# shellcheck shell=bash
# pinned-git.sh — check out one exact upstream commit (theme-packs.sh, wallpaper.sh).
# Source it; needs git.

# pinned_checkout URL PIN DEST: fetch commit PIN of URL into DEST (a git dir
# created on first use) and check it out detached. Refuses anything but a
# 40-hex PIN and fails when HEAD does not end up at PIN.
pinned_checkout() {
  local url=$1 pin=$2 dest=$3 cur=""
  if [[ ! $pin =~ ^[0-9a-f]{40}$ ]]; then
    echo "error: refusing unpinned upstream repo: $url" >&2
    return 1
  fi
  mkdir -p "$dest"
  if [[ ! -d $dest/.git ]]; then
    git -C "$dest" init -q
    git -C "$dest" remote add origin "$url"
  else
    git -C "$dest" remote set-url origin "$url"
  fi
  cur="$(git -C "$dest" rev-parse HEAD 2>/dev/null || true)"
  if [[ $cur != "$pin" ]]; then
    echo "→ Fetching $(basename "$dest") @ ${pin:0:12}..."
    git -C "$dest" fetch --depth=1 origin "$pin"
    git -C "$dest" checkout -q --detach FETCH_HEAD
  fi
  cur="$(git -C "$dest" rev-parse HEAD 2>/dev/null || true)"
  if [[ $cur != "$pin" ]]; then
    echo "error: commit pin mismatch for $url (got ${cur:-none}, want $pin)" >&2
    return 1
  fi
}
