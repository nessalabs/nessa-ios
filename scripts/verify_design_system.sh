#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
failures=0
# shellcheck source=scripts/search.sh
source "$(dirname "${BASH_SOURCE[0]}")/search.sh"

PRESENTATION="$ROOT/Sources/NessaFeatures/Presentation"
DS="$ROOT/Sources/NessaDesignSystem"

if search -n "Color\\(hex:|Color\\(red:|Color\\.white|Color\\.black|\\.font\\(\\.system|cornerRadius: [0-9]" "$PRESENTATION"; then
  echo "Design-system violation: feature presentation must use NessaDesignSystem tokens/components for colors, type, and radii" >&2
  failures=$((failures + 1))
fi

# Sizes too: only 0 and 1 may be written out. A Swift argument has a space after its colon, which
# leaves out the styles of an embedded page.
SIZES="size|minimum|maximum|width|height|minWidth|maxWidth|minHeight|maxHeight|lineWidth|spacing|radius|padding"
if search -n -g '*.swift' \
  "\\b($SIZES): -?([2-9]|[0-9]{2,}|[0-9]*\\.[0-9])|\\.padding\\((\\.[a-z]+, )?[0-9]|(Spacing|Style|Radius)\\.[a-zA-Z]+ [+-] [0-9]" \
  "$PRESENTATION"; then
  echo "Design-system violation: feature presentation must name its sizes in NessaDesignSystem" >&2
  failures=$((failures + 1))
fi

if ! search -q "NessaColor|NessaType|NessaSpacing|NessaRadius|NessaCard|NessaPrimaryButton|NessaMainButton" "$PRESENTATION"; then
  echo "Design-system violation: presentation layer is not using the shared design system" >&2
  failures=$((failures + 1))
fi

# Reject forced `.preferredColorScheme(.dark)` in production presentation code (outside #Preview blocks and comments).
dark_override_hits="$(
  find "$PRESENTATION" -name '*.swift' -type f -print0 | xargs -0 awk '
    FNR == 1 { in_preview = 0 }
    /^[[:space:]]*#Preview/ { in_preview = 1 }
    /^}/ { in_preview = 0 }
    !in_preview && !/^[[:space:]]*\/\// && /\.preferredColorScheme\(\.dark\)/ {
      printf "%s:%d:%s\n", FILENAME, FNR, $0
    }
  '
)"
if [[ -n "$dark_override_hits" ]]; then
  echo "$dark_override_hits" >&2
  echo "Design-system violation: forced .preferredColorScheme(.dark) is forbidden in Presentation outside #Preview" >&2
  failures=$((failures + 1))
fi

# Enforce NessaDesignSystem internal layer order:
# Tokens -> Primitives -> Composites -> Layouts
PRIMITIVES_RE="\\b(NessaIconButton|NessaMainButton|NessaSegments|NessaListRow|NessaCard|NessaField|NessaProgressRing|NessaAgentAvatar|NessaAvatarStack|NessaGroupTitle|NessaCountLabel|NessaEmptyPlace|NessaLoadingPlace|NessaLetterTile)\\b"
COMPOSITES_RE="\\b(NessaBottomBar|NessaProjectTabs|NessaEdgeRail|NessaActionButtons|NessaAction|NessaFilterMenu|NessaFilterSection|NessaTabStrip|NessaSidebarFrame|NessaSidebarRow|NessaSidebarHeading|NessaPropertyList|NessaPropertyRow|NessaPropertyItem|NessaSheetFrame|NessaFoldingGroup|NessaOptionList|NessaAnswerBar)\\b"
LAYOUTS_RE="\\b(NessaScreenFrame|NessaScreenPlacement|NessaPhoneShell|NessaWorkspaceShell|NessaWorkspaceLayout|NessaClosedDuoShell|NessaListColumn|NessaDetailColumn|NessaColumnChrome|NessaLeadingBarItem|nessaPanel)\\b"

if [[ -d "$DS/Tokens" ]] && search -n "$PRIMITIVES_RE|$COMPOSITES_RE|$LAYOUTS_RE" "$DS/Tokens"; then
  echo "Design-system layer violation: Tokens/ must not reference Primitives, Composites, or Layouts" >&2
  failures=$((failures + 1))
fi

if [[ -d "$DS/Primitives" ]] && search -n "$COMPOSITES_RE|$LAYOUTS_RE" "$DS/Primitives"; then
  echo "Design-system layer violation: Primitives/ must not reference Composites or Layouts" >&2
  failures=$((failures + 1))
fi

if [[ -d "$DS/Composites" ]] && search -n "$LAYOUTS_RE" "$DS/Composites"; then
  echo "Design-system layer violation: Composites/ must not reference Layouts" >&2
  failures=$((failures + 1))
fi

if [[ "$failures" -gt 0 ]]; then
  exit 1
fi

echo "Design-system verifier passed"
