#!/usr/bin/env bash
#  ▗▄▄▄▄▄▖
#  █  C  █   TLSbreak · TLS Challenge Lab
#  █ ━━━ █   by CryptoSchola
#  █  S  █   Personal licence: no sharing or resale (see docs/LICENSE)
#  ▝▀▀▀▀▀▘
#
set -u

BUNDLE_IN="${1:?usage: static_checks.sh <bundle.zip|bundle_dir> <full|light>}"
TIER="${2:?usage: static_checks.sh <bundle.zip|bundle_dir> <full|light>}"
case "$TIER" in full | light) ;; *)
    echo "tier must be full or light" >&2
    exit 2
    ;;
esac

FAILS=0
pass() { printf '  PASS  %s\n' "$1"; }
failc() {
    printf '  FAIL  %s\n' "$1"
    FAILS=$((FAILS + 1))
}
check() { # check <description> <command...>
    local d="$1"
    shift
    if "$@" >/dev/null 2>&1; then pass "$d"; else failc "$d"; fi
}

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

if [ -d "$BUNDLE_IN" ]; then
    B="$BUNDLE_IN"
else
    B="$WORK/bundle"
    mkdir -p "$B"
    if command -v unzip >/dev/null 2>&1; then
        unzip -q "$BUNDLE_IN" -d "$B" || {
            echo "unzip failed" >&2
            exit 2
        }
    else
        python3 -c 'import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$BUNDLE_IN" "$B" 2>/dev/null ||
            python -c 'import sys,zipfile; zipfile.ZipFile(sys.argv[1]).extractall(sys.argv[2])' "$BUNDLE_IN" "$B" || exit 2
    fi
fi
echo "== static checks: $BUNDLE_IN (tier=$TIER, bash $BASH_VERSION, $(uname -s))"

for f in README.txt run.sh; do
    check "ships $f" test -f "$B/$f"
done
# shellcheck disable=SC2016
check "run.sh is the only root launcher" sh -c '! ls "$1"/run_*.sh >/dev/null 2>&1' _ "$B"
for f in run_docker.sh run_browser.sh run_wireshark.sh solve_incomplete.sh \
    container_arpspoof.py install_host_deps.sh check_requirements.sh \
    Dockerfile.workstation Dockerfile.attacker; do
    check "ships support/$f" test -f "$B/support/$f"
done
for f in LICENSE THIRD_PARTY_NOTICES SECURITY.md; do
    check "ships docs/$f" test -f "$B/docs/$f"
done
ARCHES="$(cd "$B/images" 2>/dev/null && for a in amd64 arm64; do [ -d "$a" ] && printf '%s ' "$a"; done)"
if [ -n "$ARCHES" ]; then
    echo "        image arches: $ARCHES"
    for a in amd64 arm64; do
        for img in tls-lab-server tls-lab-client tls-lab-validator; do
            check "ships images/$a/$img.tar" test -s "$B/images/$a/$img.tar"
        done
    done
else
    for img in tls-lab-server tls-lab-client tls-lab-validator; do
        check "ships images/$img.tar" test -s "$B/images/$img.tar"
    done
fi
if [ "$TIER" = full ]; then
    check "ships manual.pdf (bundle root)" test -s "$B/manual.pdf"
    check "ships solutions/" test -d "$B/solutions"
    for m in A B C; do
        check "ships solutions/solutions-$m.pdf" test -s "$B/solutions/solutions-$m.pdf"
    done
    check "notebook rendered per mode (README_docker.md)" \
        sh -c "ls \"$B\"/solutions/[0-9]*/README_docker.md >/dev/null 2>&1"
    check "notebook rendered per mode (README_browser.md)" \
        sh -c "ls \"$B\"/solutions/[0-9]*/README_browser.md >/dev/null 2>&1"
    check "no leftover <!-- lane: markers in shipped notebook" \
        sh -c "! grep -rl '<!-- lane:' \"$B\"/solutions/[0-9]*/README*.md >/dev/null 2>&1"
    check "run_browser.sh LAB_TIER_DEFAULT=full" grep -q '^LAB_TIER_DEFAULT=full$' "$B/support/run_browser.sh"
else
    check "ships manual-light.pdf (bundle root)" test -s "$B/manual-light.pdf"
    check "no solutions/ in light" test ! -e "$B/solutions"
    check "run_browser.sh LAB_TIER_DEFAULT=light" grep -q '^LAB_TIER_DEFAULT=light$' "$B/support/run_browser.sh"
fi

for f in CLAUDE.md assets wordlists wordlist.txt challenges.sh Cargo.toml keys; do
    check "does not ship $f" test ! -e "$B/$f"
done
# shellcheck disable=SC2016
check "no internal instructor docs leak" sh -c \
    '! find "$1" -type f \( -name known-traps.md -o -name claude-md-details.md \
        -o -name variants.md -o -name challenges.md -o -name complex-challenges.md \
        -o -name wireshark-hints.md -o -name meta-challenges.md -o -name "podman-*.md" \
        -o -name porting-history.md -o -name "*.tex" \) | grep -q .' _ "$B"
# shellcheck disable=SC2016
check "no private key material (*_priv.bin, *.key.pem)" \
    sh -c '! find "$1" \( -name "*_priv.bin" -o -name "*.key.pem" \) | grep -q .' _ "$B"

for s in "$B"/*.sh "$B"/support/*.sh; do
    [ -f "$s" ] || continue
    n="$(basename "$s")"
    check "bash -n $n" bash -n "$s"
    # shellcheck disable=SC2016
    check "$n has no CRLF" sh -c '! LC_ALL=C grep -q "$(printf "\r")" "$1"' _ "$s"
done

META_LINE="$(grep -m1 '^CHALLENGE_META=(' "$B/run.sh" || true)"
# shellcheck disable=SC2016
check "CHALLENGE_META placeholder was substituted" sh -c 'test -n "$1" && ! printf %s "$1" | grep -q __CHALLENGE_META__' _ "$META_LINE"
NIDS="$(printf '%s' "$META_LINE" | sed 's/^CHALLENGE_META=(\(.*\))$/\1/' | tr ' ' '\n' | grep -c ':')"
echo "        menu has $NIDS challenges"
# shellcheck disable=SC2016
check "menu entries are id:level:tls" sh -c \
    'printf %s "$1" | sed "s/^CHALLENGE_META=(\(.*\))$/\1/" | tr " " "\n" | grep . | grep -vqE "^[a-z0-9_]+:([1-4]|meta):[a-z0-9]+$" && exit 1 || exit 0' _ "$META_LINE"
if [ "$TIER" = light ]; then
    # shellcheck disable=SC2016
    check "light menu has no meta_* challenge" sh -c '! printf %s "$1" | grep -q "meta_"' _ "$META_LINE"
    if [ -n "${LIGHT_LIST:-}" ] && [ -f "$LIGHT_LIST" ]; then
        want="$(grep -vE '^[[:space:]]*(#|$)' "$LIGHT_LIST" | sed 's/[[:space:]]//g' | sort)"
        got="$(printf '%s' "$META_LINE" | sed 's/^CHALLENGE_META=(\(.*\))$/\1/' | tr ' ' '\n' | grep . | cut -d: -f1 | sort)"
        check "light menu == \$LIGHT_LIST" test "$want" = "$got"
    fi
elif [ -n "${CHALLENGES_SH:-}" ] && [ -f "$CHALLENGES_SH" ]; then
    want="$(sed -n 's/^CHALLENGES=(\(.*\))$/\1/p' "$CHALLENGES_SH" | tr ' ' '\n' | grep . | sort)"
    got="$(printf '%s' "$META_LINE" | sed 's/^CHALLENGE_META=(\(.*\))$/\1/' | tr ' ' '\n' | grep . | cut -d: -f1 | sort)"
    check "full menu == challenges.sh CHALLENGES" test "$want" = "$got"
fi

for L in run.sh support/run_docker.sh; do
    # shellcheck disable=SC2016
    check "no __KEYGEN_PAYLOAD__ blob in $L" \
        sh -c '! grep -q "__KEYGEN_PAYLOAD" "$1"' _ "$B/$L"
    # shellcheck disable=SC2016
    check "$L has no base64-decode-and-exec of an embedded binary" \
        sh -c '! grep -Eq "base64 -d .*KEYGEN|chmod \\+x .*KEYGEN" "$1"' _ "$B/$L"
    check "$L rotates keys via the server image's --keygen mode" \
        grep -q -- '--keygen /out' "$B/$L"
done

for s in run.sh support/run_docker.sh support/run_browser.sh support/run_wireshark.sh support/solve_incomplete.sh; do
    [ -f "$B/$s" ] || continue
    if [ -x "$B/$s" ]; then
        echo "  INFO  $s is executable after extraction"
    else
        echo "  INFO  $s lost its exec bit after extraction — student must run: bash $s"
    fi
done

if command -v shellcheck >/dev/null 2>&1; then
    check "shellcheck -S error run.sh" shellcheck -S error -s bash "$B/run.sh"
    for s in support/run_docker.sh support/run_browser.sh support/run_wireshark.sh \
        support/solve_incomplete.sh support/install_host_deps.sh support/check_requirements.sh; do
        [ -f "$B/$s" ] || continue
        check "shellcheck -S error $s" shellcheck -S error -s bash "$B/$s"
    done
else
    echo "  SKIP  shellcheck not installed"
fi

echo "== $FAILS check(s) failed"
exit "$FAILS"
