include $(TOPDIR)/rules.mk

PKG_NAME:=sbe-bt
PKG_VERSION:=1.4
PKG_RELEASE:=2

PKG_LICENSE:=GPL-2.0-or-later
PKG_MAINTAINER:=SBE1V1K-Lite

include $(INCLUDE_DIR)/package.mk

define Package/sbe-bt
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=SBE1V1K Bluetooth LE (EFR32MG21 CPC + BlueZ HCI)
  DEPENDS:=+kmod-bluetooth +libcpc +cpcd +cpc-hci-bridge +bluez-daemon +bluez-utils +dbus +lrzsz
endef

define Package/sbe-bt/description
  Brings up the on-board Silicon Labs EFR32MG21 multiprotocol RCP over
  /dev/ttyMSM2 (CPC), bridges its BLE controller to BlueZ (bluetoothd/dbus)
  and attaches hci0. Controlled by /etc/config/sbe_bt option enabled.
  Includes /usr/sbin/sbe-bt-flash and /usr/sbin/sbe-bt-handshake for updating the RCP
  firmware over UART using the lrzsz sx sender.
endef

define Build/Prepare
	$(INSTALL_DIR) $(PKG_BUILD_DIR)
	$(CP) ./sbe-bt-handshake.c $(PKG_BUILD_DIR)/
endef

define Build/Compile
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_LDFLAGS) \
		$(PKG_BUILD_DIR)/sbe-bt-handshake.c -o $(PKG_BUILD_DIR)/sbe-bt-handshake
endef

define Package/sbe-bt/install
	$(INSTALL_DIR) $(1)/etc
	$(INSTALL_CONF) ./files/etc/cpcd.conf $(1)/etc/cpcd.conf
	$(INSTALL_DIR) $(1)/etc/config
	$(INSTALL_CONF) ./files/etc/config/sbe_bt $(1)/etc/config/sbe_bt
	$(INSTALL_DIR) $(1)/etc/init.d
	$(INSTALL_BIN) ./files/etc/init.d/sbe-bt $(1)/etc/init.d/sbe-bt
	$(INSTALL_DIR) $(1)/etc/rc.d
	ln -sf ../init.d/sbe-bt $(1)/etc/rc.d/S96sbe-bt
	$(INSTALL_DIR) $(1)/etc/uci-defaults
	$(INSTALL_BIN) ./files/etc/uci-defaults/99-sbe-bt $(1)/etc/uci-defaults/99-sbe-bt
	$(INSTALL_DIR) $(1)/usr/sbin
	$(INSTALL_BIN) ./files/usr/sbin/sbe-bt-pair $(1)/usr/sbin/sbe-bt-pair
	$(INSTALL_BIN) ./files/usr/sbin/sbe-bt-stack $(1)/usr/sbin/sbe-bt-stack
	$(INSTALL_BIN) ./files/usr/sbin/sbe-bt-flash $(1)/usr/sbin/sbe-bt-flash
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/sbe-bt-handshake $(1)/usr/sbin/sbe-bt-handshake
	$(INSTALL_DIR) $(1)/usr/share/sbe-bt
	$(INSTALL_DATA) ./files/usr/share/sbe-bt/sbe1v1k-rcp.gbl $(1)/usr/share/sbe-bt/sbe1v1k-rcp.gbl
	$(INSTALL_DIR) $(1)/lib/upgrade/keep.d
	$(INSTALL_DATA) ./files/lib/upgrade/keep.d/sbe-bt $(1)/lib/upgrade/keep.d/sbe-bt
endef

$(eval $(call BuildPackage,sbe-bt))
