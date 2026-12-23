REQUIRE_IMAGE_METADATA=1
RAMFS_COPY_BIN='dumpimage fitblk fit_check_sign'

remove_oem_ubi_rootfs() {
	local mtdnum
	local ubidev
	local ubivol

	mtdnum=$(find_mtd_index "$CI_UBIPART")
	if [ -z "$mtdnum" ]; then
		echo "Unable to find UBI MTD partition $CI_UBIPART"
		return 1
	fi

	ubidev=$(nand_find_ubi "$CI_UBIPART")
	if [ -z "$ubidev" ]; then
		# A UBI that will not attach (e.g. both volume tables fail
		# ECC) has no ubi_rootfs to remove. Do not abort here:
		# nand_do_upgrade ubiformats an unattachable partition and
		# carries on, but only if it gets to run.
		ubiattach --mtdn="$mtdnum" || {
			echo "Cannot attach $CI_UBIPART, leaving it to nand_do_upgrade"
			return 0
		}
		ubidev=$(nand_find_ubi "$CI_UBIPART")
	fi

	[ -n "$ubidev" ] || return 0

	ubivol=$(nand_find_volume "$ubidev" ubi_rootfs)
	[ -z "$ubivol" ] || {
		echo "Removing legacy ubi_rootfs volume"
		ubirmvol "/dev/$ubidev" --name=ubi_rootfs || return 1
	}
}

# Cudy WR11000: rootfs_data lives on rootfs_1, the stock firmware's second
# slot, which OpenWrt never boots; rootfs keeps only kernel and rootfs.
# Clear rootfs_1 of the stock firmware, and drop the rootfs_data that
# older builds kept on rootfs, so that exactly one rootfs_data is left.
# lib/preinit/25_cudy_wr11000_rootfs_1 attaches rootfs_1 at boot.
wr11000_prepare_rootfs_1() {
	local ubidev
	local ubivol
	local name

	ubidev=$(nand_find_ubi rootfs)
	if [ -n "$ubidev" ]; then
		ubivol=$(nand_find_volume "$ubidev" rootfs_data)
		[ -z "$ubivol" ] || {
			echo "Removing rootfs_data from rootfs, it moves to rootfs_1"
			ubirmvol "/dev/$ubidev" --name=rootfs_data || return 1
		}
	fi

	# Attaches rootfs_1, and ubiformats it if it will not attach.
	ubidev=$(nand_attach_ubi rootfs_1) || return 1
	for ubivol in /sys/class/ubi/"$ubidev"_*; do
		[ -e "$ubivol/name" ] || continue
		name=$(cat "$ubivol/name")
		# nand_do_upgrade recreates rootfs_data itself.
		[ "$name" = rootfs_data ] && continue
		echo "Removing $name from rootfs_1"
		ubirmvol "/dev/$ubidev" --name="$name" || return 1
	done
}

platform_do_upgrade() {
	case "$(board_name)" in
	cudy,wr11000)
		# Stock QSDK firmware leaves an "ubi_rootfs" volume behind that
		# would eat the space nand_do_upgrade needs for rootfs_data.
		CI_UBIPART="rootfs"
		CI_DATA_UBIPART="rootfs_1"
		remove_oem_ubi_rootfs || return 1
		wr11000_prepare_rootfs_1 || return 1
		nand_do_upgrade "$1"
		;;
	gl.inet,gl-be6500)
		CI_UBIPART="rootfs"
		remove_oem_ubi_rootfs || return 1
		nand_do_upgrade "$1"
		;;
	gl.inet,gl-be9300)
		CI_KERNPART="0:HLOS"
		CI_ROOTPART="rootfs"
		glinet_emmc_do_upgrade "$1" || exit 1
		;;
	ubnt,u7-pro-xgs)
		CI_KERNPART="kernel0"
		fit_do_upgrade "$1"
		;;
	*)
		echo "Sysupgrade is not supported on your board yet."
		return 1
		;;
	esac
}

platform_check_image() {
	[ "$#" -gt 1 ] && return 1

	case "$(board_name)" in
	cudy,wr11000|\
	gl.inet,gl-be6500)
		return 0
		;;
	gl.inet,gl-be9300)
		glinet_emmc_check_image "$1"
		;;
	ubnt,u7-pro-xgs)
		fit_check_image "$1"
		;;
	*)
		echo "Sysupgrade is not supported on your board yet."
		return 1
		;;
	esac
}

platform_copy_config() {
	case "$(board_name)" in
	gl.inet,gl-be9300|\
	ubnt,u7-pro-xgs)
		emmc_copy_config
		;;
	esac
}
