#!/usr/bin/env bash
# Tests of synthesize.sh's body route (QA994): the entry taken from a pull request's `## CHANGELOG` section leaves
# out an attribution footer written after it: a `> [!note]` block whose next line is `> Authored by … for …`, a
# "🤖 Generated with [Claude Code](…)" line, and a line that is only a claude.ai session URL. Assembly copies the
# entry into CHANGELOG.md, so a footer placed after the heading used to land in the release history (operations, 30
# entries). Anything else stays: a note that is not an attribution, and the entry's own text. Runs synthesize.sh
# against a gh stand-in (tests/shim/gh); needs bash, jq and awk only.
set -u

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
script="${here}/../synthesize.sh"
failed=0

report() { # status name [detail]
  printf '%-6s %s%s\n' "$1" "$2" "${3:+ — $3}"
  [ "$1" = PASS ] || failed=$((failed + 1))
}

entry_of() { # body [comments-json]: prints the resolved entry, or exits non-zero
  local out work
  work="$(mktemp -d)"
  out="${work}/output"
  (
    cd "${work}" || exit 70
    PATH="${here}/shim:${PATH}" SHIM_BODY="$1" SHIM_COMMENTS="${2:-[]}" PR=7 REQUIRE_ENTRY=true GITHUB_OUTPUT="${out}" \
      bash "${script}" >/dev/null 2>"${work}/stderr"
  ) || { cat "${work}/stderr" >&2; rm -rf "${work}"; return 1; }
  awk '/^entry<</ { on = 1; next } /^__SYNTHESIZE_CHANGELOG_ENTRY__$/ { on = 0 } on' "${out}"
  rm -rf "${work}"
}

expect() { # name body expected-entry [comments-json]: the body's `\n` escapes become newlines
  local got body
  body="$(printf '%b' "$2")"
  if ! got="$(entry_of "${body}" "${4:-[]}")"; then
    report FAIL "$1" "synthesize.sh failed"
  elif [ "${got}" = "$3" ]; then
    report PASS "$1"
  else
    report FAIL "$1" "got: $(printf '%s' "${got}" | tr '\n' '|')"
  fi
}

entry=$'### Fixed\n\n- A fix the reader cares about.'
note=$'> [!note]\n> Authored by Claude Code (FINISHER) for jmpicnic'
generated=$'🤖 Generated with [Claude Code](https://claude.com/claude-code)'
session=$'https://claude.ai/code/session_01D33BZgJuomaGehXdpciMfe'

expect "a full footer after the entry is left out" \
  "## What\n\nwhy\n\n## CHANGELOG\n\n${entry}\n\n${note}\n\n${generated}\n\n${session}\n" "${entry}"
expect "a footer glued to the entry's last line is left out" \
  "## CHANGELOG\n\n${entry}\n${note}\n${generated}\n${session}" "${entry}"
expect "a Generated line and a session URL without a note are left out" \
  "## CHANGELOG\n\n${entry}\n${generated}\n${session}\n" "${entry}"
expect "a note with only its Authored-by line is left out" \
  "## CHANGELOG\n\n${entry}\n\n${note}\n" "${entry}"
comment="## CHANGELOG"$'\n\n'"${entry}"$'\n\n'"${note}"$'\n\n'"${generated}"
expect "a footer from a later author comment is left out" \
  "## CHANGELOG\n\n- old" "${entry}" \
  "$(jq -n --arg b "${comment}" '[{author: {login: "author"}, body: $b}]')"
expect "an upper-case [!NOTE] attribution is left out (GitHub reads alert markers case-insensitively)" \
  "## CHANGELOG\n\n${entry}\n\n> [!NOTE]\n> Authored by Claude Code (STEWARD) for jmpicnic\n" "${entry}"
other_note=$'> [!note]\n> Read the migration guide first.'
expect "a note that is no attribution stays" \
  "## CHANGELOG\n\n${entry}\n\n${other_note}" "${entry}"$'\n\n'"${other_note}"
expect "a footer above the CHANGELOG heading does not touch the entry" \
  "## What\n\n${note}\n\n${generated}\n\n${session}\n\n## CHANGELOG\n\n${entry}" "${entry}"
expect "an entry that mentions Claude Code in its text stays whole" \
  "## CHANGELOG\n\n### Fixed\n\n- Generated with care: a link to https://claude.ai/code/session_x in prose stays." \
  $'### Fixed\n\n- Generated with care: a link to https://claude.ai/code/session_x in prose stays.'

[ "${failed}" -eq 0 ]
