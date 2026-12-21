include $(TOPDIR)/rules.mk

PKG_NAME:=cpcd
PKG_VERSION:=4.9.1
PKG_RELEASE:=1

PKG_SOURCE:=cpc-daemon-$(PKG_VERSION).tar.gz
PKG_SOURCE_URL:=https://codeload.github.com/SiliconLabs/cpc-daemon/tar.gz/refs/tags/v$(PKG_VERSION)
PKG_HASH:=70bb3be6a7e05a447d0827813b238905de3f639547a9a3b2f82be9dd01c29129
PKG_BUILD_DIR:=$(BUILD_DIR)/cpc-daemon-$(PKG_VERSION)

PKG_LICENSE:=MSLA
PKG_LICENSE_FILES:=LICENSE
PKG_MAINTAINER:=SBE1V1K-Lite

# cpc-daemon refuses to build inside its source directory.
CMAKE_INSTALL:=1
CMAKE_BINARY_SUBDIR:=openwrt-build
# 4.9.x defaults to libgpiod; keep the sysfs GPIO interface (no libgpiod in Lite)
CMAKE_OPTIONS += -DUSE_LEGACY_GPIO_SYSFS=ON

include $(INCLUDE_DIR)/package.mk
include $(INCLUDE_DIR)/cmake.mk

define Package/libcpc
  SECTION:=libs
  CATEGORY:=Libraries
  TITLE:=Silicon Labs Co-Processor Communication library
  URL:=https://github.com/SiliconLabs/cpc-daemon
  DEPENDS:=+libmbedtls
endef

define Package/cpcd
  SECTION:=utils
  CATEGORY:=Utilities
  TITLE:=Silicon Labs Co-Processor Communication daemon
  URL:=https://github.com/SiliconLabs/cpc-daemon
  DEPENDS:=+libcpc +libmbedtls
endef

define Build/InstallDev
	$(INSTALL_DIR) $(1)/usr/include
	$(INSTALL_DATA) $(PKG_INSTALL_DIR)/usr/include/sl_cpc.h $(1)/usr/include/
	$(INSTALL_DIR) $(1)/usr/lib
	$(CP) $(PKG_INSTALL_DIR)/usr/lib/libcpc.so* $(1)/usr/lib/
endef

define Package/libcpc/install
	$(INSTALL_DIR) $(1)/usr/lib
	$(CP) $(PKG_INSTALL_DIR)/usr/lib/libcpc.so.* $(1)/usr/lib/
endef

define Package/cpcd/install
	$(INSTALL_DIR) $(1)/usr/bin
	$(INSTALL_BIN) $(PKG_INSTALL_DIR)/usr/bin/cpcd $(1)/usr/bin/
endef

$(eval $(call BuildPackage,libcpc))
$(eval $(call BuildPackage,cpcd))
