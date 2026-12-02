# Shared by the source verifiers: every check they make is a search, so a search that could not
# run must stop them rather than read as "nothing found". Source it, then call `search` like rg.

if ! command -v rg >/dev/null 2>&1; then
  echo "$(basename "$0") needs ripgrep (rg) on PATH; nothing was checked." >&2
  exit 2
fi

# Exit 0 is a match and 1 is no match; anything else is the search failing, which stops the
# verifier with exit 2.
search() {
  local status=0
  rg "$@" || status=$?
  if [[ "$status" -gt 1 ]]; then
    echo "$(basename "$0"): the search failed (rg exit $status); nothing was decided." >&2
    exit 2
  fi
  return "$status"
}
