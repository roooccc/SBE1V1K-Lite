#!/bin/sh
# Static regression tests for the ipq95xx RTL8261N 10G PHY driver port.
# Guards the copied Realtek driver files, Kbuild wiring, kernel config and
# the DTS no-reset-gpios/usxgmii constraints.
set -u

TOP=$(cd "$(dirname "$0")/../.." && pwd)
SRC=$TOP/target/linux/mediatek/files-6.6/drivers/net/phy/rtl8261n
DST=$TOP/target/linux/feeds/ipq95xx/files-6.6/drivers/net/phy/rtl8261n
PATCH=$TOP/target/linux/feeds/ipq95xx/patches-6.6/1629-net-phy-add-rtl8261n-driver.patch
CONFIG=$TOP/target/linux/feeds/ipq95xx/config-6.6
DTS=$TOP/target/linux/feeds/ipq95xx/files-6.6/arch/arm64/boot/dts/qcom/ipq9574-sbe1v1k.dts

total=0
fails=0
check() {
	name=$1
	shift
	total=$((total + 1))
	if "$@"; then
		echo "PASS: $name"
	else
		fails=$((fails + 1))
		echo "FAIL: $name"
	fi
}
has() { grep -qF -- "$2" "$1"; }
hasin() { printf '%s\n' "$1" | grep -qF -- "$2"; }

FILES='Kconfig
Makefile
error.h
type.h
phy_patch.c
phy_patch.h
phy_rtl826xb_patch.c
phy_rtl826xb_patch.h
rtk_osal.c
rtk_osal.h
rtk_phy.c
rtk_phylib.c
rtk_phylib.h
rtk_phylib_def.h
rtk_phylib_rtl826xb.c
rtk_phylib_rtl826xb.h
construct/conf_rtl8261n_c.c
construct/conf_rtl8264b.c'

check "driver file list count is 18" test "$(printf '%s\n' "$FILES" | grep -c .)" -eq 18
check "target driver tree has exactly 18 files" test "$(find "$DST" -type f 2>/dev/null | wc -l)" -eq 18

for rel in $FILES; do
	total=$((total + 1))
	if [ -f "$DST/$rel" ] && cmp -s "$SRC/$rel" "$DST/$rel"; then
		echo "PASS: file $rel matches mediatek source"
	else
		fails=$((fails + 1))
		echo "FAIL: file $rel missing or differs from mediatek source"
	fi
done

check "total driver source size 490473 bytes" test "$(find "$DST" -type f -exec wc -c {} + 2>/dev/null | awk '$2 != "total" { s += $1 } END { print s + 0 }')" -eq 490473

check "rtk_phy.c has RTL8261N PHY ID" sh -c 'grep -Eq "REALTEK_PHY_ID_RTL8261N[[:space:]]+0x001CCAF3" "$1"' sh "$DST/rtk_phy.c"
check "rtk_phy.c matches RTL8261N driver ID" has "$DST/rtk_phy.c" 'PHY_ID_MATCH_EXACT(REALTEK_PHY_ID_RTL8261N)'
check "rtk_phy.c writes 1000M vendor advertise 0xA412" has "$DST/rtk_phy.c" 'MDIO_MMD_VEND2, 0xA412'
check "rtk_phy.c reads 1000M partner status 0xA414" has "$DST/rtk_phy.c" 'phy_read_mmd(phydev, 31, 0xA414)'
check "config-6.6 enables CONFIG_RTL8261N_PHY=y" sh -c 'grep -qxF "CONFIG_RTL8261N_PHY=y" "$1"' sh "$CONFIG"
check "patch sources rtl8261n Kconfig" has "$PATCH" 'source "drivers/net/phy/rtl8261n/Kconfig"'
check "patch wires rtl8261n into PHY Makefile" has "$PATCH" 'obj-$(CONFIG_RTL8261N_PHY)	+= rtl8261n/'

if [ -f "$TOP/qca/src/linux-6.6/drivers/net/phy/Kconfig" ] && \
   [ -f "$TOP/qca/src/linux-6.6/drivers/net/phy/Makefile" ]; then
	check "patch applies cleanly to qca kernel tree" \
		sh -c 'cd "$1/qca/src/linux-6.6" && git apply --check "$2"' sh "$TOP" "$PATCH"
else
	echo "SKIP: qca kernel tree not checked out; patch application verified on build host"
fi

PHY_BLOCK=$(awk '
	/rtl8261n_0: ethernet-phy@0 \{$/ { inb = 1 }
	inb { print }
	inb && /^\t\};$/ { exit }
' "$DTS")
PORT_BLOCK=$(awk '
	/^\t\tport@5 \{$/ { inb = 1; buf = "" }
	inb { buf = buf $0 "\n" }
	inb && /^\t\t\};$/ {
		if (buf ~ /phy-handle = <&rtl8261n_0>/) print buf
		inb = 0
	}
' "$DTS")

check "DTS phy node keeps c45 compatible" hasin "$PHY_BLOCK" 'compatible = "ethernet-phy-ieee802.3-c45"'
check "DTS phy node has no reset-gpios property" sh -c '! printf "%s\n" "$1" | grep -Eq "^[[:space:]]*reset-gpios[[:space:]]*="' sh "$PHY_BLOCK"
check "DTS 10G port@5 binds rtl8261n handle" hasin "$PORT_BLOCK" 'phy-handle = <&rtl8261n_0>'
check "DTS 10G port@5 keeps usxgmii phy-mode" hasin "$PORT_BLOCK" 'phy-mode = "usxgmii"'

if [ "$fails" -eq 0 ]; then
	echo "rtl8261n driver static tests: $total PASS"
	exit 0
fi
echo "rtl8261n driver static tests: $((total - fails)) PASS / $fails FAIL"
exit 1
