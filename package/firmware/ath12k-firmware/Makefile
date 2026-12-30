
include $(TOPDIR)/rules.mk

PKG_NAME:=ath12k-firmware
PKG_SOURCE_DATE:=2026-01-21

PKG_RELEASE:=1



PKG_LICENSE_FILES:=LICENSE.qca_firmware


include $(INCLUDE_DIR)/package.mk

RSTRIP:=:
STRIP:=:

define Package/ath12k-firmware-default
  SECTION:=firmware
  CATEGORY:=Firmware
  URL:=$(PKG_SOURCE_URL)
  DEPENDS:=
endef


define Package/ath12k-firmware-ipq5332
$(Package/ath12k-firmware-default)
  TITLE:=IPQ5332 ath12k firmware
endef

define Build/Compile

endef


define Package/ath12k-firmware-ipq5332/install
	$(INSTALL_DIR) $(1)/lib/firmware/ath12k/IPQ5332/hw1.0/
	$(INSTALL_DATA) \
		$(PKG_BUILD_DIR)/IPQ5332/hw1.0/* \
		$(1)/lib/firmware/ath12k/IPQ5332/hw1.0/
	$(INSTALL_DATA) \
		$(PKG_BUILD_DIR)/QCN9274/hw2.0/regdb.bin \
		$(1)/lib/firmware/ath12k/IPQ5332/hw1.0/regdb.bin
	$(INSTALL_DIR) $(1)/lib/firmware/ath12k/QCN9274/hw2.0/
	$(INSTALL_DATA) \
		$(PKG_BUILD_DIR)/QCN9274/hw2.0/regdb.bin \
		$(1)/lib/firmware/ath12k/QCN9274/hw2.0/
endef

# WLAN.WBE.1.6-01342-QCAHKSWPL_SILICONZ-1 from
# https://git.codelinaro.org/clo/ath-firmware/ath12k-firmware (cbf06a29ed),
# newer than the 1.6-01243 that linux-firmware ships. Replaces
# ath12k-firmware-qcn9274; the board file still comes from ipq-wifi.
define Package/ath12k-firmware-qcn9274-wbe16
$(Package/ath12k-firmware-default)
  TITLE:=QCN9274 ath12k firmware (WLAN.WBE.1.6-01342)
  CONFLICTS:=ath12k-firmware-qcn9274
endef

define Package/ath12k-firmware-qcn9274-wbe16/install
	$(INSTALL_DIR) $(1)/lib/firmware/ath12k/QCN9274/hw2.0/
	$(INSTALL_DATA) \
		$(PKG_BUILD_DIR)/QCN9274/hw2.0/WBE.1.6/firmware-2.bin \
		$(PKG_BUILD_DIR)/QCN9274/hw2.0/WBE.1.6/Notice.txt \
		$(1)/lib/firmware/ath12k/QCN9274/hw2.0/
endef



$(eval $(call BuildPackage,ath12k-firmware-ipq5332))
$(eval $(call BuildPackage,ath12k-firmware-qcn9274-wbe16))
