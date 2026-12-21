include $(TOPDIR)/rules.mk

PKG_NAME:=cpc-hci-bridge
PKG_VERSION:=gsdk-4.2.3
PKG_RELEASE:=1

PKG_LICENSE:=Zlib
PKG_LICENSE_FILES:=src/LICENSE
PKG_MAINTAINER:=SBE1V1K-Lite

include $(INCLUDE_DIR)/package.mk

define Package/cpc-hci-bridge
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Silicon Labs CPC to BlueZ HCI bridge
  URL:=https://github.com/SiliconLabs/gecko_sdk
  DEPENDS:=+libcpc
endef

define Build/Prepare
	mkdir -p $(PKG_BUILD_DIR)
	$(CP) ./src/. $(PKG_BUILD_DIR)/
endef

define Build/Compile
	$(TARGET_CC) $(TARGET_CFLAGS) $(TARGET_CPPFLAGS) -D_GNU_SOURCE \
		-I$(STAGING_DIR)/usr/include \
		-o $(PKG_BUILD_DIR)/cpc_hci_bridge $(PKG_BUILD_DIR)/main.c \
		-L$(STAGING_DIR)/usr/lib -lcpc -lutil -lpthread $(TARGET_LDFLAGS)
endef

define Package/cpc-hci-bridge/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_BUILD_DIR)/cpc_hci_bridge $(1)/usr/bin/cpc_hci_bridge
endef

$(eval $(call BuildPackage,cpc-hci-bridge))
