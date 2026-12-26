#!/bin/sh
# AUDIT-F8 guard: luci feed patches must stay readable hunks, not minified
# whole-file rewrites, and must keep the ieee80211r dependency fix.
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
P="$TOP/release/patches/feeds/luci"
FAIL=0
CHECKS=0

fail() {
	echo "FAIL $*"
	FAIL=$((FAIL + 1))
}

check_patch() {
	CHECKS=$((CHECKS + 1))
}

[ -d "$P" ] || { echo "FAIL missing $P"; exit 1; }

for f in "$P"/*.patch; do
	[ -f "$f" ] || continue
	name=${f##*/}
	check_patch
	if ! awk -v n="$name" '
		length($0) > 600 {
			printf "FAIL %s:%d line length %d > 600\n", n, NR, length($0)
			bad = 1
		}
		END { exit bad }
	' "$f"; then
		FAIL=$((FAIL + 1))
	fi

	check_patch
	if ! awk -v n="$name" '
		/^@@ / {
			oldc = 0
			newc = 0
			if ($2 ~ /^-1,/) {
				split($2, a, ",")
				oldc = a[2] + 0
			}
			if ($3 ~ /^\+1,/) {
				split($3, b, ",")
				newc = b[2] + 0
			}
			if (oldc >= 100 && newc >= 10) {
				printf "FAIL %s:%d whole-file rewrite hunk %s %s\n", n, NR, $2, $3
				bad = 1
			}
		}
		END { exit bad }
	' "$f"; then
		FAIL=$((FAIL + 1))
	fi
done

# Added-line whitespace: only '+' lines (excluding the '+++' file header);
# '-' deleted lines and ' ' context lines are not checked, because a unified
# diff context line for tab-indented upstream code inherently starts " \t".
for f in "$P"/*.patch; do
	[ -f "$f" ] || continue
	check_patch
	if ! awk -v n="${f##*/}" '
		/^\+\+\+ / { next }
		/^\+/ {
			line = substr($0, 2)
			if (line ~ /[ \t]$/) {
				printf "FAIL %s:%d trailing whitespace in added line\n", n, NR
				bad = 1
			}
			if (line ~ /^ +\t/) {
				printf "FAIL %s:%d space before tab in added line\n", n, NR
				bad = 1
			}
		}
		END { exit bad }
	' "$f"; then
		FAIL=$((FAIL + 1))
	fi
done

# Array holes: check only the added side ('+' lines, excluding '+++'), and
# match both ',,' and ', ,' (the upstream readable format uses spaces). The
# deleted '-' line for the old ieee80211r hole legitimately contains ', ,'.
for f in "$P"/0004-*.patch "$P"/0005-*.patch "$P"/0008-*.patch; do
	[ -f "$f" ] || continue
	check_patch
	if ! awk -v n="${f##*/}" '
		/^\+\+\+ / { next }
		/^\+/ {
			if ($0 ~ /,[[:space:]]*,/) {
				printf "FAIL %s:%d array hole in added line: %s\n", n, NR, substr($0, 1, 120)
				bad = 1
			}
		}
		END { exit bad }
	' "$f"; then
		FAIL=$((FAIL + 1))
	fi
done

P4=$(ls "$P"/0004-*.patch 2>/dev/null | head -n 1)
if [ -z "$P4" ]; then
	fail "0004 patch not found"
else
	check_patch
	grep -qF "encryption: ['wpa2', 'wpa3', 'wpa3-mixed', 'wpa3-192']" "$P4" ||
		fail "0004 lost the fixed ieee80211r encryption list"
	check_patch
	grep -qF 'filter(value => value !== undefined)' "$P4" ||
		fail "0004 lost add_dependency_permutations undefined filter"
fi

if [ "$FAIL" != 0 ]; then
	echo "luci patch hygiene: $FAIL FAIL (checks $CHECKS)"
	exit 1
fi
echo "luci patch hygiene: $CHECKS PASS"
exit 0
