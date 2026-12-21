include $(TOPDIR)/rules.mk

PKG_NAME:=sbe-bt
PKG_VERSION:=1.0
PKG_RELEASE:=1

PKG_LICENSE:=GPL-2.0-or-later
PKG_MAINTAINER:=SBE1V1K-Lite

include $(INCLUDE_DIR)/package.mk

define Package/sbe-bt
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=SBE1V1K Bluetooth LE (EFR32MG21 CPC + BlueZ HCI)
  DEPENDS:=+kmod-bluetooth +libcpc +cpcd +cpc-hci-bridge +bluez-utils
  PKGARCH:=all
endef

define Package/sbe-bt/description
  Brings up the on-board Silicon Labs EFR32MG21 multiprotocol RCP over
  /dev/ttyMSM2 (CPC), bridges its BLE controller to BlueZ and attaches hci0.
endef

define Build/Prepare
endef

define Build/Compile
endef

define Package/sbe-bt/install
	$(INSTALL_DIR) $(1)/etc
	$(INSTALL_CONF) ./files/etc/cpcd.conf $(1)/etc/cpcd.conf
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/sbe-bt $(1)/etc/init.d/sbe-bt
	$(INSTALL_DIR) $(1)/etc/rc.d
	ln -sf ../init.d/sbe-bt $(1)/etc/rc.d/S96sbe-bt
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/usr/sbin/sbe-bt-pair $(1)/usr/sbin/sbe-bt-pair
	$(INSTALL_BIN) ./files/usr/sbin/sbe-bt-stack $(1)/usr/sbin/sbe-bt-stack
	$(INSTALL_DIR) $(1)/lib/upgrade/keep.d
	$(INSTALL_DATA) ./files/lib/upgrade/keep.d/sbe-bt $(1)/lib/upgrade/keep.d/sbe-bt
endef

$(eval $(call BuildPackage,sbe-bt))
