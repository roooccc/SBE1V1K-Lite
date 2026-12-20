#!/bin/sh
# Clean build-dir packages touched by release/patches/feeds/<feed> whenever
# that feed's patch content (or its pinned commit) changes. OpenWrt package
# build stamps do not track patches applied to feed source trees, so without
# this a new LuCI/package patch can silently stay out of the image.
#
# Called from release/build.sh before world. Set DRY_RUN=1 to only print the
# packages that would be cleaned.
set -eu
cd "$(dirname "$0")/.."
DRY_RUN=${DRY_RUN:-0}
say() { echo "[build] $*"; }
mkdir -p tmp

for feeddir in release/patches/feeds/*; do
	[ -d "$feeddir" ] || continue
	feed=${feeddir##*/}
	stamp="tmp/.sbe-feed-patches-$feed"
	pin=$(awk -v f="$feed" '$1 == f { print $3 }' release/pins/feeds.lock 2>/dev/null || true)
	id=$(
		{
			printf '%s\n' "$pin"
			for p in "$feeddir"/*.patch; do
				[ -f "$p" ] || continue
				printf '%s\n' "=== $(basename "$p")"
				cat "$p"
			done
		} | sha256sum | awk '{print $1}'
	)
	[ "$(cat "$stamp" 2>/dev/null || true)" != "$id" ] || continue

	pkgs=$(
		for p in "$feeddir"/*.patch; do
			[ -f "$p" ] || continue
			{ grep -hE '^\+\+\+ b/|^--- a/' "$p" || true; } |
				sed -E 's#^(\+\+\+ b/|--- a/)##; s#\t.*##' |
				while IFS= read -r rel; do
					[ -n "$rel" ] || continue
					case "$rel" in
						/dev/null|dev/null) continue ;;
					esac
					dir=$(dirname "$rel")
					while [ "$dir" != "." ] && [ "$dir" != "/" ] && [ -n "$dir" ]; do
						mf="feeds/$feed/$dir/Makefile"
						if [ -f "$mf" ]; then
							pkg=$(sed -n 's/^[[:space:]]*PKG_NAME[[:space:]]*:=[[:space:]]*//p' "$mf" | head -n1 | tr -d '\r')
							base=${dir##*/}
							for cand in "$pkg" "$base"; do
								[ -n "$cand" ] || continue
								if [ -e "package/feeds/$feed/$cand" ]; then
									echo "$cand"
									break
								fi
							done
							break
						fi
						dir=$(dirname "$dir")
					done
				done
		done | sort -u
	)

	for pkg in $pkgs; do
		if [ "$DRY_RUN" = 1 ]; then
			echo "would clean package/feeds/$feed/$pkg"
			continue
		fi
		# Nothing to clean on a fresh tree; skip the expensive make
		# metadata check for packages that have no build directory yet.
		if ! find build_dir/target-* -maxdepth 1 -type d -name "$pkg" -print -quit 2>/dev/null | grep -q .; then
			continue
		fi
		say "release/patches/feeds/$feed changed: cleaning package/feeds/$feed/$pkg"
		make "package/feeds/$feed/$pkg/clean" >/dev/null 2>&1 ||
			{ echo "[build] FAIL: clean package/feeds/$feed/$pkg after release patch change" >&2; exit 1; }
	done
	if [ "$DRY_RUN" != 1 ]; then
		echo "$id" > "$stamp"
	fi
done
exit 0
