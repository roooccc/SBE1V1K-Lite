#!/bin/sh
# Mock-host test for the smart-home chunked upload CGI (auth, path, protocol, failures).
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
SRC="$TOP/package/silabs/sbe-smarthome/files/www/cgi-bin/sbe-smarthome-upload"
W=$(mktemp -d)
trap 'rm -rf "$W"' EXIT

PASS=0
FAIL=0
TOTAL=0
check() {
	name=$1
	shift
	TOTAL=$((TOTAL + 1))
	if "$@"; then
		PASS=$((PASS + 1))
	else
		FAIL=$((FAIL + 1))
		echo "FAIL: $name"
	fi
}
has() { case "$1" in *"$2"*) return 0 ;; *) return 1 ;; esac; }
lacks() { ! has "$@"; }
eq() { [ "$1" = "$2" ]; }
status_is() { has "$STATUS" "$1"; }
body_has() { has "$BODY" "$1"; }
body_lacks() { lacks "$BODY" "$1"; }

mkdir -p "$W/bin" "$W/data"

cat > "$W/bin/ubus" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_UBUS_LOG"
[ "${MOCK_UBUS_MODE:-ok}" = "expired" ] && exit 1
case "$*" in
	*"session access"*"\"ubus_rpc_session\":\"$MOCK_GOOD_SID\""*"\"scope\":\"access-group\""*"\"object\":\"luci-app-sbe-toolbox\""*"\"function\":\"write\""*)
		if [ "${MOCK_UBUS_MODE:-ok}" = "deny" ]; then
			printf '{\n\t"access": false\n}\n'
		else
			printf '{\n\t"access": true\n}\n'
		fi
		;;
	*)
		printf '{\n\t"access": false\n}\n'
		;;
esac
EOF

cat > "$W/bin/jsonfilter" <<'EOF'
#!/bin/sh
grep -q '"access": true' && echo true || echo false
EOF

cat > "$W/bin/df" <<'EOF'
#!/bin/sh
printf 'Filesystem 1M-blocks Used Available Use%% Mounted on\n/dev/mmcblk0p42 4000 100 %s 3%% /srv/sbe-data\n' "${MOCK_DF_AVAIL:-3900}"
EOF

cat > "$W/bin/sbe-smarthome-ctl" <<'EOF'
#!/bin/sh
printf '%s\n' "$*" >> "$MOCK_CTL_LOG"
echo started
EOF

chmod +x "$W/bin/ubus" "$W/bin/jsonfilter" "$W/bin/df" "$W/bin/sbe-smarthome-ctl"

make_cgi() {
	out=$1
	sed -e "s#/srv/sbe-data#$W/data#g" \
	    -e "s#/proc/mounts#$W/mounts#g" \
	    -e "s#/usr/sbin/sbe-smarthome-ctl#$W/bin/sbe-smarthome-ctl#g" \
	    "$SRC" > "$out"
	chmod +x "$out"
}
make_cgi "$W/upload.sh"
sed 's/^MAX_PACK_MB=2048$/MAX_PACK_MB=0/' "$W/upload.sh" > "$W/upload-max0.sh"
sed 's#cat "$CHUNK_TMP" > "$PACK"#false#' "$W/upload.sh" > "$W/upload-wfail0.sh"
sed 's#cat "$CHUNK_TMP" >> "$PACK"#false#' "$W/upload.sh" > "$W/upload-wfail1.sh"
sed 's/if \[ "\$new" != \$((cur + clen)) \]; then/if true; then/' "$W/upload.sh" > "$W/upload-mismatch.sh"
chmod +x "$W/upload-max0.sh" "$W/upload-wfail0.sh" "$W/upload-wfail1.sh" "$W/upload-mismatch.sh"

SID=0123456789abcdef0123456789abcdef
SID2=fedcba9876543210fedcba9876543210
FID_A=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
FID_B=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
BAD15=aaaaaaaaaaaaaaa
BAD65=${FID_A}${FID_A}a
TAB=$(printf '\t')
export MOCK_GOOD_SID="$SID" MOCK_UBUS_LOG="$W/ubus.log" MOCK_CTL_LOG="$W/ctl.log"
export PATH="$W/bin:$PATH"

: > "$W/empty"
printf 'hello' > "$W/hello"
printf 'world' > "$W/world"
mkdir -p "$W/tar-ok" "$W/tar-bad"
printf '{"marker":"sbe-smarthome"}\n' > "$W/tar-ok/manifest.json"
printf '{"marker":"other"}\n' > "$W/tar-bad/manifest.json"
tar -C "$W/tar-ok" -cf "$W/ok.tar" manifest.json
tar -C "$W/tar-bad" -cf "$W/bad.tar" manifest.json

reset_state() {
	rm -rf "$W/data"
	mkdir -p "$W/data"
	: > "$W/ubus.log"
	: > "$W/ctl.log"
	printf '/dev/mmcblk0p42 %s ext4 rw 0 0\n' "$W/data" > "$W/mounts"
}

call() {
	script=$1
	cookie=$2
	query=$3
	body=${4:-$W/empty}
	umode=${5:-ok}
	davail=${6:-3900}
	MOCK_UBUS_MODE="$umode" MOCK_DF_AVAIL="$davail" HTTP_COOKIE="$cookie" QUERY_STRING="$query" \
		sh "$script" < "$body" > "$W/out" 2>"$W/err"
	STATUS=$(sed -n '1p' "$W/out" | tr -d '\r')
	BODY=$(tr -d '\r' < "$W/out")
}

# 1. Authentication: query sid ignored, malformed/conflicting cookies rejected.
reset_state
call "$W/upload.sh" "" "action=probe&sid=$SID&fid=$FID_A"
check "query sid is ignored without cookie" status_is 403
check "query sid does not reach ubus" test ! -s "$W/ubus.log"

for badcookie in \
	"sysauth_http=0123456789abcdef0123456789abcde" \
	"sysauth_http=0123456789abcdef0123456789abcdef0" \
	"sysauth_http=zz${SID}zz" \
	"sysauth_http=0123456789abcdef0123456789abcdeg" \
	"sysauth_http=$SID junk" \
	"sysauth_http=${SID}${TAB}junk" \
	"sysauth_http=$SID; sysauth_https=$SID2"; do
	: > "$W/ubus.log"
	call "$W/upload.sh" "$badcookie" "action=probe&fid=$FID_A"
	check "malformed cookie rejected: $badcookie" status_is 403
	check "malformed cookie no ubus: $badcookie" test ! -s "$W/ubus.log"
done

for goodcookie in \
	"sysauth_http=$SID" \
	"sysauth_https=$SID" \
	"sysauth=$SID" \
	"  sysauth_http=$SID  " \
	"foo=bar; sysauth_http=$SID; baz=1"; do
	reset_state
	call "$W/upload.sh" "$goodcookie" "action=probe&fid=$FID_A"
	check "valid cookie accepted: $goodcookie" body_has '"ok":true'
	check "valid cookie probe offset 0: $goodcookie" body_has '"offset":0'
done
check "ACL call includes access-group" has "$(cat "$W/ubus.log")" 'access-group'
check "ACL call includes toolbox group" has "$(cat "$W/ubus.log")" 'luci-app-sbe-toolbox'
check "ACL call includes write function" has "$(cat "$W/ubus.log")" 'function'
check "ACL call includes sid" has "$(cat "$W/ubus.log")" "$SID"

reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=probe&fid=$FID_A" "$W/empty" expired
check "expired/unknown session is 403" status_is 403
check "expired session no ctl" test ! -s "$W/ctl.log"
call "$W/upload.sh" "sysauth_http=$SID" "action=probe&fid=$FID_A" "$W/empty" deny
check "ACL deny is 403" status_is 403
check "ACL deny no ctl" test ! -s "$W/ctl.log"

# 2. Mount and free-space guards.
reset_state
: > "$W/mounts"
call "$W/upload.sh" "sysauth_http=$SID" "action=probe&fid=$FID_A"
check "missing P42 mount is 409" status_is 409

reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=0" "$W/hello" ok 100
check "low P42 free space is 507" status_is 507
check "low space leaves no PACK" test ! -e "$W/data/.upload/sbe-smarthome-pack.tar"
check "low space leaves no FID" test ! -e "$W/data/.upload/.upload-fid"
check "low space no ctl" test ! -s "$W/ctl.log"

# 3. Symlink guards leave sentinels untouched.
ln -s "$W/empty" "$W/linkprobe" 2>/dev/null || true
if [ -L "$W/linkprobe" ]; then
	HAVE_SYMLINK=1
else
	HAVE_SYMLINK=0
fi
rm -f "$W/linkprobe"
if [ "$HAVE_SYMLINK" -eq 1 ]; then
	reset_state
	mkdir -p "$W/sentinel-dir"
	printf 'keep\n' > "$W/sentinel-dir/marker"
	ln -s "$W/sentinel-dir" "$W/data/.upload"
	call "$W/upload.sh" "sysauth_http=$SID" "action=probe&fid=$FID_A"
	check "symlink upload dir rejected" status_is 500
	check "symlink upload dir sentinel intact" grep -q keep "$W/sentinel-dir/marker"
	check "symlink upload dir no pack written" test ! -e "$W/sentinel-dir/sbe-smarthome-pack.tar"
	rm -rf "$W/sentinel-dir"

	reset_state
	mkdir -p "$W/data/.upload"
	printf 'sentinel\n' > "$W/sentinel-file"
	ln -s "$W/sentinel-file" "$W/data/.upload/sbe-smarthome-pack.tar"
	call "$W/upload.sh" "sysauth_http=$SID" "action=probe&fid=$FID_A"
	check "symlink PACK rejected" status_is 409
	check "symlink PACK sentinel intact" eq "$(cat "$W/sentinel-file")" sentinel

	reset_state
	mkdir -p "$W/data/.upload"
	printf 'sentinel\n' > "$W/sentinel-fid"
	ln -s "$W/sentinel-fid" "$W/data/.upload/.upload-fid"
	call "$W/upload.sh" "sysauth_http=$SID" "action=probe&fid=$FID_A"
	check "symlink FID rejected" status_is 409
	check "symlink FID sentinel intact" eq "$(cat "$W/sentinel-fid")" sentinel
else
	echo "SKIP: symlink guard tests unsupported on this host"
fi

# 4. Normal flow and resume after interruption.
reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=probe&fid=$FID_A"
check "probe empty state returns offset 0" body_has '"offset":0'
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=0" "$W/hello"
check "first chunk returns offset 5" body_has '"offset":5'
call "$W/upload.sh" "sysauth_http=$SID" "action=probe&fid=$FID_A"
check "probe after interruption returns offset 5" body_has '"offset":5'
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=5" "$W/world"
check "resumed chunk returns offset 10" body_has '"offset":10'
check "pack content is not duplicated" eq "$(cat "$W/data/.upload/sbe-smarthome-pack.tar")" helloworld
if [ "$HAVE_SYMLINK" -eq 1 ]; then
	check "upload dir mode is 700" eq "$(stat -c %a "$W/data/.upload" 2>/dev/null || echo unknown)" 700
else
	echo "SKIP: POSIX mode assertion unsupported on this host"
fi
check "no chunk temp residue" eq "$(find "$W/data/.upload" -name '.chunk.*' | wc -l | tr -d ' ')" 0

reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=0" "$W/ok.tar"
call "$W/upload.sh" "sysauth_http=$SID" "action=finish&fid=$FID_A"
check "finish valid pack returns started" body_has '"status":"started"'
check "finish calls ctl deploy_offline" has "$(cat "$W/ctl.log")" 'deploy_offline hub'
check "finish passes port 6053" has "$(cat "$W/ctl.log")" '6053'
check "finish removes FID" test ! -e "$W/data/.upload/.upload-fid"

reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=0" "$W/bad.tar"
call "$W/upload.sh" "sysauth_http=$SID" "action=finish&fid=$FID_A"
check "invalid manifest returns 400" status_is 400
check "invalid manifest deletes PACK" test ! -e "$W/data/.upload/sbe-smarthome-pack.tar"
check "invalid manifest does not call ctl" test ! -s "$W/ctl.log"

# 5. Chunk offset state matrix.
reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=5" "$W/world"
check "offset>0 with missing PACK is 409" status_is 409
check "offset>0 missing PACK creates nothing" test ! -e "$W/data/.upload/sbe-smarthome-pack.tar"

reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_B&offset=0" "$W/hello"
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=5" "$W/world"
check "offset>0 with another fid is 409" status_is 409
check "another fid PACK is untouched" eq "$(cat "$W/data/.upload/sbe-smarthome-pack.tar")" hello

reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=0" "$W/hello"
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=2" "$W/world"
check "wrong offset returns resync" body_has '"resync":true'
check "wrong offset resync reports current size" body_has '"offset":5'
check "wrong offset PACK untouched" eq "$(cat "$W/data/.upload/sbe-smarthome-pack.tar")" hello

for badfid in "../x" "$BAD15" "$BAD65" "${FID_A}/" "$FID_A%" "$FID_A%20" "$FID_A junk"; do
	reset_state
	call "$W/upload.sh" "sysauth_http=$SID" "action=probe&fid=$badfid"
	check "invalid fid rejected: $badfid" status_is 400
done

reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_B&offset=0" "$W/hello"
call "$W/upload.sh" "sysauth_http=$SID" "action=probe&fid=$FID_A"
check "probe different fid returns offset 0" body_has '"offset":0'
check "probe different fid resets pack" test ! -e "$W/data/.upload/sbe-smarthome-pack.tar"

# 6. Size cap, write failures, concurrency-size mismatch.
reset_state
call "$W/upload-max0.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=0" "$W/hello"
check "max pack size exceeded at offset 0 is 413" status_is 413
check "max pack offset 0 cleans PACK" test ! -e "$W/data/.upload/sbe-smarthome-pack.tar"
check "max pack offset 0 cleans FID" test ! -e "$W/data/.upload/.upload-fid"
check "max pack offset 0 cleans chunk temp" eq "$(find "$W/data/.upload" -name '.chunk.*' | wc -l | tr -d ' ')" 0

reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=0" "$W/hello"
call "$W/upload-max0.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=5" "$W/world"
check "max pack exceeded on append is 413" status_is 413
check "max pack append cleans PACK" test ! -e "$W/data/.upload/sbe-smarthome-pack.tar"
check "max pack append cleans FID" test ! -e "$W/data/.upload/.upload-fid"
call "$W/upload.sh" "sysauth_http=$SID" "action=probe&fid=$FID_A"
check "probe after 413 returns offset 0" body_has '"offset":0'

reset_state
call "$W/upload-wfail0.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=0" "$W/hello"
check "offset 0 write failure is 507" status_is 507
check "offset 0 write failure cleans PACK" test ! -e "$W/data/.upload/sbe-smarthome-pack.tar"
check "offset 0 write failure cleans FID" test ! -e "$W/data/.upload/.upload-fid"
check "offset 0 write failure cleans chunk temp" eq "$(find "$W/data/.upload" -name '.chunk.*' | wc -l | tr -d ' ')" 0

reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=0" "$W/hello"
call "$W/upload-wfail1.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=5" "$W/world"
check "append write failure is 507" status_is 507
check "append write failure cleans PACK" test ! -e "$W/data/.upload/sbe-smarthome-pack.tar"
check "append write failure cleans FID" test ! -e "$W/data/.upload/.upload-fid"
check "append write failure cleans chunk temp" eq "$(find "$W/data/.upload" -name '.chunk.*' | wc -l | tr -d ' ')" 0

reset_state
call "$W/upload.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=0" "$W/hello"
call "$W/upload-mismatch.sh" "sysauth_http=$SID" "action=chunk&fid=$FID_A&offset=5" "$W/world"
check "post-append size mismatch is 409" status_is 409
check "post-append size mismatch cleans PACK" test ! -e "$W/data/.upload/sbe-smarthome-pack.tar"
check "post-append size mismatch cleans FID" test ! -e "$W/data/.upload/.upload-fid"
check "post-append mismatch cleans chunk temp" eq "$(find "$W/data/.upload" -name '.chunk.*' | wc -l | tr -d ' ')" 0

if [ "$FAIL" -eq 0 ]; then
	echo "smarthome upload tests: $TOTAL PASS"
	exit 0
fi
echo "smarthome upload tests: $((TOTAL - FAIL)) PASS / $FAIL FAIL"
exit 1
