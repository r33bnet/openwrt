# Cudy WR11000 — mainline OpenWrt port (bring-up)

Target `qualcommbe/ipq53xx`, kernel 6.18, profile **Cudy WR11000**
(`cudy_wr11000`, DT compatible `cudy,wr11000`).

> [!WARNING]
> Tested on one unit (see Status), built from Cudy's GPL release (QSDK 12.5 /
> OpenWrt 21.02, board "R65"), UART logs of stock firmware v2.5.234 (not
> kept in this repository), and the GL-BE9300/BE6500 ports in this tree. Use a serial console and back
> up the whole NAND (above all `0:ART`) before writing anything.

**Tree base.** Branch `cudy-wr11000` is OpenWrt main of 2027-01-01
(`80e89d38d9`, r39996, Linux 6.18.71, GCC 15.3.0) plus commits for the
qualcommbe/ipq53xx + GL-BE9300 work rebased from the flint3-be9300 tree,
this port, and the fixes the base needed. What was dropped because main
already has it, and what still needs porting, is listed in those commit
messages. The port was brought up on main of 2026-11-16 (Linux 6.18.60):
builds, TFTP boot, NAND install and a cold NAND boot, with the switch and
both Wi-Fi chips up (after patch 0467, open item 11). Other results below
were first obtained on Linux 6.18.39, and re-tested at r38519 (main of
2026-11-19, Linux 6.18.64): NAND install, UBI attach without ECC errors,
all three radios and an MLO client. On 2026-12-19 the branch was rebased
onto main of that day, its patches refreshed and those main now carries
dropped, and built as r39552 (`571bfe7348`): NAND sysupgrade, WAN and LAN
with DHCP, and a 6 GHz 320 MHz client were re-tested, together with the
throughput work in [Performance](#performance). On 2026-12-20 it was rebased
onto main of that day, whose EDMA Tx completion interrupt placement
replaced part of patch 0379, and built as r39619: NAND sysupgrade, WAN, LAN and Wi-Fi, the interrupt
placement and the `qca-typed` switch header were re-checked, with a clean
boot log. On 2026-12-22 it was rebased onto main of that day without
conflicts, together with the Rx ring memory fix below, and built as r39726:
a 23 h soak test with Wi-Fi and LAN clients ran without errors. On
2026-12-23 it was rebased onto main of that day without conflicts, with the
overlay moved to `rootfs_1` and the SPI-NAND switched to quad mode, and
built as r39772: a 19 h soak ran without flash or UBI errors. On
2026-12-30 it was rebased onto main of that day (one conflict: main dropped
`kmod-crypto-michael-mic` from ath12k), its patches refreshed for Linux
6.18.71, the QCN9224 moved to WLAN.WBE.1.6-01342 firmware with a smaller host
memory region (see Memory and Wi-Fi below), and built as
r40012: WAN and all three Wi-Fi APs, with MLO, came up with a clean boot log.
On 2027-01-01 it was rebased onto main of that day without conflicts and
built as r40072, with the feeds of the same day; this build has not been
booted yet. Main's new patch 0373 (SGMII MAC mode for 2500BASE-X) changes
the PCS setup of the 2.5G link between the SoC and the switch, which carries
all wired ports, so check WAN and LAN first.

## Hardware

| Block | Detail | Source |
|---|---|---|
| SoC | Qualcomm **IPQ5322** (IPQ5332 family), 4× Cortex-A53, 1.1 / 1.5 GHz (cpufreq, `schedutil`). The boot log line `changing to: 1100000 kHz` is only the starting speed; it reaches 1.5 GHz under load | boot log `CPU: IPQ5322`, `scaling_available_frequencies` |
| RAM | 512 MiB DDR4 | U-Boot `DRAM: 512 MiB` |
| Flash | 128 MiB SPI-NAND, GigaDevice GD5F1GM7REYIG, on QPIC | U-Boot / kernel log |
| Reference design | AP-MI01.6, machid `0x8060000`, Cudy board "R65" | `model = .../AP-MI01.6/R65` |
| Wi-Fi 2.4 GHz | on-SoC, ath12k AHB, board-id `0x16` | vendor DT `&wifi0` |
| Wi-Fi 5 + 6 GHz | 1× QCN9224 dual-MAC on PCIe1, board-id `0x1019` | boot log `amss_dualmac.bin` |
| Switch | **QCA8386** ("Manhattan"), 4× 2.5G PHY at MDIO 1–4, reset GPIO 51 | vendor DT, ssdk log |
| Ports | switch port 1 = WAN, ports 2–4 = LAN | vendor `board.d/01_network` |
| LEDs | internet green 32 / red 33, WPS 34, Wi-Fi 36, status 37 | vendor DT |
| Buttons | reset GPIO 30, WPS GPIO 35 (active low) | vendor DT |

### NAND layout (SMEM partition table)

| Offset | Name | Size | Content |
|---|---|---|---|
| 0x0000000–0x0a80000 | SBL1, MIBIB, BOOTCONFIG, QSEE, DEVCFG, TME, CDT (+ `_1` copies) | | boot chain |
| 0x0a80000 | 0:APPSBLENV | 1 MiB | U-Boot env (size 0x40000) |
| 0x0b80000 | 0:APPSBL / 0:APPSBL_1 | 1.5 MiB each | U-Boot |
| 0x0f00000 | **0:ART** | 1 MiB | radio calibration, unique per unit |
| 0x1000000 | **bdinfo** | 256 KiB | base MAC, 6 bytes at `0xde00` |
| 0x1040000 | **rootfs** | 52 MiB | UBI: `kernel`, `ubi_rootfs`, `rootfs_data` (stock); `kernel`, `rootfs` (OpenWrt) |
| 0x4460000 | rootfs_1 | 52 MiB | the other stock firmware slot; OpenWrt's `rootfs_data` |
| 0x7880000 | rundata, debug, backup | 1 MiB each | Cudy config |

The SBL swaps the names `rootfs` and `rootfs_1` when it boots the second
slot, so `rootfs` is always the slot U-Boot is about to boot. OpenWrt only
ever boots `rootfs`, as the stock firmware's own `ubi.mtd=rootfs` does.
U-Boot reads the slot sizes from this table, so `rootfs` cannot grow; OpenWrt
instead keeps its overlay (`rootfs_data`) in a UBI of its own on `rootfs_1`,
which gives a 42 MiB overlay instead of 13.6 MiB.

## What this port does, and why

**Ethernet — QCA8386 through DSA.** No existing device in this tree has this
switch, and mainline has no driver for it. The driver comes from the Linksys
SPNMX57 port (IPQ5018 + QCA8386,
[louij2/linksys-spnmx57-openwrt](https://github.com/louij2/linksys-spnmx57-openwrt)
@ `60746fd9b347`, OpenWrt PR #25902), where it works on hardware. It lives in
`target/linux/qualcommbe/files/drivers/net/dsa/qca/qca8386.c`, with:

- `0460` — Kconfig/Makefile hook (`CONFIG_NET_DSA_QCA8386`, enabled for ipq53xx)
- `0461`, `0462` — qca808x fixes for the PHY package in switch mode: UNIPHY1
  SerDes bring-up and switch-core memory hand-over. They apply on this tree's
  QCA8084 series 0301–0312, which is byte-identical to the series that port
  used.
- `0463` — marks the QCA8084 package bus clocks (AHB, MDIO, APB, switch core,
  ...) `CLK_IS_CRITICAL`. The switch waits for `qcom-ppe`, a module, so
  `clk_disable_unused()` used to gate them first; the switch then read ID
  `0xbe` and its driver gave up (first boot, 2026-11-16).

The switch's own clock controller (`qcom,qca8084-nsscc`) takes its 50 MHz XO
from the SoC CMN PLL (`IPQ5332_ETH_50MHZ_CLK`). It owns the package reset on
GPIO 51.

**One uplink instead of two.** Stock firmware links switch port 0 to PPE port
1 (LAN) *and* switch port 5 to PPE port 2 (WAN), each at 2.5G SGMII+. The DSA
driver only knows one CPU port so far. So here, WAN is an ordinary DSA user
port and LAN and WAN share the PPE port 1 ↔ switch port 0 link (`eth0`, the
conduit). PPE port 2 / `pcs1` stay off. This caps combined WAN+LAN traffic at
2.5 Gbit/s per direction.

**Boot path — 32-bit U-Boot, 64-bit kernel.** Stock runs a 32-bit kernel
from a 32-bit QSDK U-Boot 2016. That U-Boot can start an arm64 kernel: it
detects the `Image` header and calls `jump_kernel64()`. Two things in the
image recipe make it work:

- `fit-arm32-uboot` labels every FIT image `arch = "arm"`. U-Boot's
  `fit_image_check_arch()` rejects `"arm64"` outright.
- `KERNEL_LOADADDR := 0x42000000`. U-Boot loads the FIT to its fixed
  `0x41000000`, so decompressing to the target default `0x41000000` would
  overwrite the FIT mid-boot.

The FIT config is `config@mi01.6`, which is the name stock U-Boot asks for.
U-Boot reads the UBI volume `kernel` from `rootfs`. OpenWrt's `UbiFit` layout
names the squashfs volume `rootfs` (not `ubi_rootfs`), so the DTS appends
`root=/dev/ubiblock0_1`.

**Flash — single-mode page I/O, quad bus.** Two stable-tree changes to the
QPIC SPI-NAND driver between 6.18.39 and 6.18.60 left pages written by Linux
unreadable for stock U-Boot (ECC failures on the UBI headers, no NAND boot);
patch 0467 restores the old register sequence for this board. On top of that
the flash runs in quad I/O (`spi-tx-bus-width`/`spi-rx-bus-width = <4>`,
using upstream's QPIC quad-mode backport, generic 438-0x): reading a 52 MiB
slot takes 7.3 s instead of 14.1 s, and the overlay is mounted about 1.2 s
earlier in boot. Tested on 2026-12-23: every partition reads back
bit-identical to single mode, data written in quad mode reads back correctly
in single mode, and stock U-Boot boots kernels written in quad mode (CRC32 and
SHA-1 checks pass, after a reboot and a power-on reset).

**Memory.** Uses the vendor 512 MiB profile: Q6 35 MiB at `0x4a900000`, then
m3-dump, ETR, caldb, MLO at `0x4db00000`, and no `tzapp`. The QCN9224 host
region is 26 MiB (`0x01a00000`): WLAN.WBE.1.6-01342 uses 24.3 MiB of it
("using fixed PCI host DDR ... used 25468928"). The vendor 512 MiB profile
reserves 37 MiB, which linux-firmware's 1.6-01243 needs (32.3 MiB); the GL
ports give it 50 MiB, but they have 1 GiB of RAM. ramoops sits in the gap at `0x4da00000`,
so a crash log survives a reboot.

Both radios run ath12k's low-memory profile (`qcom,ath12k-fw-memory-mode =
<1>`, `LOW_512_M`): half the TX/RX descriptors, small monitor rings, at most
9 vdevs and 128 clients per chip - the same limits stock firmware uses
(`[512M]` in `QCA5332_i.ini`). Upstream ath12k hard-codes the default
profile for the integrated radio; patch 993 makes it follow the DT property
like PCI does. Before these changes Linux had 368 MiB and about 26 MiB
available after 2 h with three APs and an MLO client; at r38491 it has
381 MiB. At r40012, with the 26 MiB QCN9224 region, the kernel reports
`Memory: 397596K/524288K available` at boot, 11 MiB more than with the
37 MiB region (386356K).

ath12k (both radios) and EDMA took their Rx ring buffers from the shared
page fragment cache, where a buffer waiting in a ring keeps a whole 32 KiB
page allocated once the other fragments of that page are freed. Under
traffic the rings pinned close to 300 MiB, and after a few hours the OOM
killer took down `hostapd`, `netifd` and `dnsmasq`: no Wi-Fi, no DHCP, only
a static IP on a LAN port still worked. Patches 995 and 0470 allocate the
ring buffers from slab instead, and 996 and 0471 shrink the rings (ath12k
Rx refill 2048 entries in the low-memory profile, EDMA Rx 512 below
512 MiB of RAM). In a 25 h
soak test with Wi-Fi and LAN clients, free memory stayed at about 140 MiB
and kernel memory flat, with LAN and Wi-Fi throughput unchanged, so the
sysupgrade config no longer adds `zram-swap`. Without zram, a 23 h soak of
r39726 kept free memory between 143 and 157 MiB, with the untracked kernel
memory flat at 48–61 MiB (it had grown from about 190 to 280 MiB before the
fix).

**Wi-Fi.**

- Firmware: the IPQ5332 runs WLAN.WBE.1.6-01270 (`ath12k-firmware-ipq5332`:
  split `.mdt` images and the QSDK memory layout, with the BDF window at
  `0x4b500000`). The QCN9224 runs WLAN.WBE.1.6-01342 from Qualcomm's
  [ath12k-firmware](https://git.codelinaro.org/clo/ath-firmware/ath12k-firmware)
  repository (`ath12k-firmware-qcn9274-wbe16`, in place of linux-firmware's
  1.6-01243). The IPQ5332 build of 01342 does not run on this board yet: it
  needs its shared text PD image (`q6_fw4.mbn`) loaded and described to the
  RootPD, and even then its UserPD asserts in `platform_regulatory_auth.c`
  once the calibration data is downloaded, whatever calibration data it is
  given (the ART copy, a trimmed copy, or the plain BDF).
- `ipq-wifi-cudy_wr11000` holds `board-2.bin` containers keyed
  `bus=ahb,…,qmi-board-id=22` and `bus=pci,…,qmi-board-id=4121`. The BDFs are
  Cudy's own, from the stock firmware rootfs
  (`/lib/firmware/IPQ5332/WIFI_FW/bdwlan.b16` and `…/qcn9224/bdwlan.b1019`).
  The regdb is Cudy's too (`…/WIFI_FW/regdb.bin`). With it the firmware starts
  on `US` (country 840, domain 0x16, FCC DFS) and accepts country changes with
  status PASS; DFS works (5 GHz ch 116 at 160 MHz, tested 2026-11-16).
- Calibration comes from `0:ART`: `0x1000` for the IPQ5332, and
  `0x58800`/`0x27800` for the QCN9224. These offsets are from the vendor
  `ftm.conf` (`ap-mi01.6,1019,2,362496,…`) and match the GL-BE9300.

**MAC addresses.** `bdinfo` `0xde00` is the base. It goes to the conduit
through nvmem; LAN uses the base and WAN uses base + 1 (`board.d/02_network`).

## Prebuilt images

If you do not want to build, `docs/cudy-wr11000/` has the two images
below, built from this branch at `r40072` (2027-01-01). Neither has been
booted yet. The last release booted on hardware is `r40012` (2026-12-30, in
this branch's git history), as a NAND sysupgrade: Wi-Fi on all three radios
with MLO, WAN, and the smaller QCN9224 memory region all came up with a clean
boot log. Since then only OpenWrt main and the feeds have changed. Coming from
the `r39726` image or older, flash it twice to move the overlay to
`rootfs_1` (see [Install](#install)):

| File | Use | Built from | SHA-256 |
|---|---|---|---|
| `wr11000_initramfs.itb` | TFTP RAM boot, writes nothing. LAN with DHCP, SSH and LuCI over HTTP to flash the sysupgrade; **no Wi-Fi** | `configs/cudy-wr11000-initramfs.config` | `2b17e195e9678030c1bd0354a29072e5c8973600cfcd86bd7bbccd8016a10456` |
| `wr11000_sysupgrade.bin` | NAND install: full image with Wi-Fi and LuCI, plus the `btop`, `bmon`, `iftop`, `nmap`, `screen` and `speedtestcpp` tools. IPv4 only: no DHCPv6 client or server and no PPPoE (add `odhcp6c`, `odhcpd-ipv6only` and `ppp-mod-pppoe` to build your own) | `configs/cudy-wr11000-sysupgrade.config` | `68da5618acce183be0a13f0ce7f99ac10a49a828cf797372d2a217d209996f57` |

Check them first (`sha256sum wr11000_*`), then follow
[First boot](#first-boot-ram-only-nothing-written),
[Back up](#back-up-before-installing) and [Install](#install) with these
file names. These are development snapshots for one board, tested on one
unit; the warning at the top applies.

## Building

```sh
./scripts/feeds update -a && ./scripts/feeds install -a
make menuconfig   # Qualcomm Atheros 802.11be → ipq53xx → Cudy WR11000
make -j$(nproc)
```

To build the prebuilt images instead, start from a saved config:
`cp configs/cudy-wr11000-sysupgrade.config .config && make defconfig` (or
`cudy-wr11000-initramfs.config`).

After a toolchain change, such as a merge that moves the default GCC, run
`make clean` before building. `build_dir/target-*` is not versioned by
compiler, so CMake packages keep their old `CMakeCache.txt`. After the GCC 15
merge, ucode and procd then found the host libubox instead of the target
one and failed with `-Werror` on `uloop_timeout_remaining` being deprecated.

Output in `bin/targets/qualcommbe/ipq53xx/`:

- `…-cudy_wr11000-initramfs-uImage.itb` — RAM boot, writes nothing
- `…-cudy_wr11000-squashfs-sysupgrade.bin` — install from the initramfs
- `…-cudy_wr11000-squashfs-factory.ubi` — raw UBI image of the `rootfs` slot

## First boot (RAM only, nothing written)

UART is 115200 8N1. Type 'csp' during the 1s autoboot window:

```
setenv ipaddr 192.168.1.1
setenv serverip 192.168.1.2
tftpboot 0x50000000 openwrt-qualcommbe-ipq53xx-cudy_wr11000-initramfs-uImage.itb
bootm 0x50000000
```

With the prebuilt image, serve `wr11000_initramfs.itb` instead. It has no
Wi-Fi: move the cable to a LAN port once it is up, the PC gets a
`192.168.1.x` lease, and LuCI is at `http://192.168.1.1` (root, no
password). In the backup steps below `wifi down` then just prints an error.

Load to `0x50000000`, not the usual `0x44000000`. The kernel decompresses to
`0x42000000` and an initramfs kernel runs past `0x44000000`. Everything from
`0x4a100000` to `0x4a900000` is U-Boot/TZ/SMEM and must not be touched. Stock
U-Boot's own defaults are `192.168.1.119` / `192.168.1.88`. U-Boot's TFTP
works through the port the build calls `wan` (switch port 1).

Stock U-Boot unpacks at most `CONFIG_SYS_BOOTM_LEN` = 64 MiB. With Wi-Fi the
initramfs must be compressed: *Target Images → ramdisk → Compression → zstd*
(the default for this profile in a fresh `.config`). With `none` the unpacked
kernel no longer fits and U-Boot refuses it.

## Back up before installing

Boot the initramfs (nothing on NAND has changed yet), then pull every
partition from a Linux/macOS shell on the PC. Do **not** copy partitions to
`/tmp` on the router: that is RAM, the NAND is 128 MiB, and the router runs
out of memory and reboots. Streaming over SSH keeps nothing on the router.

```sh
R=root@192.168.1.1
mkdir -p wr11000-backup && cd wr11000-backup
ssh $R wifi down                       # frees a little RAM, stops log noise
ssh $R cat /proc/mtd > proc_mtd.txt
# /proc/mtd lines look like:  mtd17: 00100000 00020000 "0:art"
grep '^mtd' proc_mtd.txt | while read -r dev size erase name; do
	dev=${dev%:}
	name=$(echo "$name" | tr -d '"' | tr ':' '_')
	ssh -n $R "cat /dev/$dev" > "$name.bin"
	want=$(ssh -n $R "md5sum /dev/$dev" | cut -d' ' -f1)
	have=$(md5sum "$name.bin" | cut -d' ' -f1)
	bytes=$(wc -c < "$name.bin")
	if [ "$want" = "$have" ] && [ "$bytes" -eq $((0x$size)) ]; then
		echo "OK        $dev $name.bin ($bytes bytes)"
	else
		echo "MISMATCH  $dev $name.bin ($bytes bytes, want $((0x$size)))"
	fi
done
```

Every line must say `OK`. Re-run the loop if one does not (a flaky link can
truncate a stream). Keep `0_art.bin` and `bdinfo.bin` safe forever — they
cannot be recreated.

## Install

From the initramfs:

```sh
sysupgrade -n /tmp/openwrt-qualcommbe-ipq53xx-cudy_wr11000-squashfs-sysupgrade.bin
```

With the prebuilt image, either upload `wr11000_sysupgrade.bin` in LuCI
(*System → Backup / Flash Firmware → Flash image*, untick *Keep settings*),
or copy it over and flash it from SSH. The minimal initramfs has no SFTP
server, so use `scp -O`:

```sh
scp -O wr11000_sysupgrade.bin root@192.168.1.1:/tmp/
ssh root@192.168.1.1 sysupgrade -n /tmp/wr11000_sysupgrade.bin
```

After the reboot it runs from NAND with OpenWrt defaults: LAN
`192.168.1.1`, root without a password and Wi-Fi off until configured.

`platform.sh` first deletes the stock `ubi_rootfs` volume from `rootfs`,
then deletes every volume on `rootfs_1` (the stock firmware's second copy)
and any `rootfs_data` an older OpenWrt build left on `rootfs`, then runs the
usual `nand_do_upgrade`: `kernel` and `rootfs` go to `rootfs`, `rootfs_data`
to `rootfs_1`. A UBI that will not attach at all is reformatted. At boot,
`lib/preinit/25_cudy_wr11000_rootfs_1` attaches `rootfs_1`, but keeps it
only if it holds nothing but `rootfs_data` and `rootfs` has no overlay of its
own.

sysupgrade runs the `platform.sh` of the firmware that is running, not of the
new image. Upgrading from a build without this layout therefore keeps the
overlay on `rootfs` and the stock firmware on `rootfs_1`; run sysupgrade once
more from the new build (or install from the initramfs) to move it. Going
the other way, a build without this layout does not attach `rootfs_1`, so
use `sysupgrade -n` to downgrade.

To reach that overlay from the initramfs (for example to rescue a
`sysupgrade.tgz`), attach and mount it by name. The initramfs does not
attach `rootfs`, so `rootfs_1` becomes `ubi0` there:

```sh
ubiattach -m 20                         # mtd20 must be "rootfs_1" in /proc/mtd
mount -t ubifs ubi0:rootfs_data /mnt
```

**Back to stock:** write your `rootfs.bin` backup back to `rootfs`. That
is enough for stock to boot, as it always boots `rootfs`; write `rootfs_1.bin`
back to `rootfs_1` the same way to get the stock firmware's second copy back
too. TFTP-boot the initramfs first (the NAND system runs from
`rootfs`), and stream the image instead of copying it to `/tmp` - it is
52 MiB and `/tmp` is RAM. From the PC, next to the `wr11000-backup` folder:

```sh
ssh root@192.168.1.1 "ubiformat /dev/mtd19 -y -S $(wc -c < wr11000-backup/rootfs.bin) -f -" \
	< wr11000-backup/rootfs.bin
```

Use `ubiformat`, **never** `mtd write` or `dd`, for anything holding UBI.
Those program the dump's empty 0xFF pages as well; the pages then look
erased but carry ECC, and the first time UBI or UBIFS writes into one it is
programmed twice and fails ECC. On 2026-11-17 this broke both copies of the
UBI volume table after one run of stock firmware: stock U-Boot (`UBI init
error 22`), stock firmware and OpenWrt all failed to attach `rootfs`.
`ubiformat` erases each block and skips the empty pages at
its end. It also rewrites the EC headers, so an md5 of the partition no
longer matches the backup.

`wr11000-restore-stock.sh` / `.ps1` do the same with checks (RAM boot,
UBI header, partition size, then a clean `ubiattach` with no ECC errors and
the `ubi_rootfs` volume present). On Windows PowerShell use the `.ps1`:
`<` and `>` there corrupt binary data. Then power-cycle.

**`rootfs` does not attach** (ECC errors on the volume table, `UBI init
error 22` in U-Boot): TFTP-boot the initramfs, then either reformat the slot
and install OpenWrt -

```sh
ubiformat /dev/mtd19 -y      # mtd19 must be "rootfs" in /proc/mtd
sysupgrade -n /tmp/openwrt-qualcommbe-ipq53xx-cudy_wr11000-squashfs-sysupgrade.bin
```

\- or run the restore script above to go back to stock.

## Status

Tested on hardware (2026-11-16, unit with stock firmware v2.5.234; the
restore-and-reinstall cycle was re-run on 2026-11-17 at r38482, and boots
re-checked at r38486):

| Subsystem | State |
|---|---|
| Build, TFTP initramfs boot | working (initramfs must be zstd, U-Boot unpacks ≤ 64 MiB). `configs/cudy-wr11000-initramfs.config` builds a minimal xz one without Wi-Fi (LAN, DHCP, SSH, LuCI flash page) - booted and used to sysupgrade on 2026-11-17 |
| NAND sysupgrade and boot from NAND | working: from stock, removing `ubi_rootfs`, and from a `rootfs` slot that had been `ubiformat`-ed after a bad restore. The `platform.sh` fallback for a slot that will not attach has not been exercised yet |
| ath12k regulatory at boot | fixed (patch 992, r38486): each radio now logs one `no reg rules for alpha2 00 (phy N, status 0), keeping current regd` at ~21-23 s instead of a WARN at `wmi.c:7097`. The "00" is cfg80211's boot-time world hint: `iw reg get` shows `global` at 00 while the self-managed phy is already `US`, and netifd later sets `US`. Harmless. Since r39552 the firmware no longer sends that empty event and the line does not appear at all; the patch stays as a guard |
| QCA8386 / DSA: WAN + 3 LAN, 2.5G CPU link | working (lan1 re-tested at 2.5 Gbit/s at r39552), including cold boots from NAND (patches 0463, 0465, 0466). The `rcg didn't update its configuration` WARN on the CPU port tx clock is gone since r38486 |
| Wi-Fi 2.4 / 5 / 6 GHz, MLO AP | working, 5 GHz DFS at 160 MHz, 6 GHz at 320 MHz (country US). Re-checked at r38486: channel 100 / EHT160 ran its 60 s CAC and came up |
| U-Boot env in preinit | cosmetic, upstream: preinit prints `Cannot parse config file '/etc/fw_env.config'` and `Failed to find NVMEM device`. `10_indicate_preinit` runs `board.d` (and so `05_fw_defaults` -> `fw_printenv`) before `82_config_generate` has run `30_uboot-envtools`, and since upstream 220bdab34e `board_detect` reuses that early `/tmp/board.json`, so `owrt_*` env defaults are never applied on first boot on any board that sets up preinit networking from `board.d`. No effect here: the stock env is empty (U-Boot: "bad CRC, using default environment"). Not fixed locally |
| Wi-Fi MACs from bdinfo | working, same as stock |
| MLO client (STA) | working on 6 GHz alone, 5 + 6 GHz and 2.4 + 5 + 6 GHz, including reconnects (r38493). With links on both QCN9224 radios every station statistics call used to fail (`not found vif for vdev id 1`, `failed to pull fw stats: -71`, 1 s timeout); fixed by patch 994, which looks the vdev up across the chip |
| LEDs / buttons | LEDs working: every LED checked by hand at r38502. Buttons working: WPS (GPIO 35) and reset (GPIO 30) both deliver press and release events to `/etc/rc.button/` (checked with a `hotplug.d/button` logger). WPS pairing itself needs a full wpad; `wpad-basic-mbedtls` has no WPS |
| Quad SPI-NAND | working (2026-12-23): read-only comparison of all 24 partitions against single mode, quad-written data verified in single mode, and U-Boot boots quad-written kernels. A 19 h soak (2026-12-24) with the overlay on `rootfs_1` showed no ECC, bitflip or UBI errors and no bad blocks; ten 20 MiB overlay writes at its start and end read back identical after dropping the page cache |
| Overlay on `rootfs_1` | working (2026-12-23): installed from the initramfs with `sysupgrade -n`, from an older build in two steps (the first keeps the old layout, as designed), restored with `sysupgrade -r`, files persist across reboots, and a settings-keeping sysupgrade in the new layout works. `df` shows 42.1 MiB for `/overlay` (13.6 MiB before) |
| Return to stock | working with `wr11000-restore-stock.ps1` (`ubiformat`): VERIFIED, then stock attaches with no ECC errors and mounts its overlay. The `.sh` version is not tested yet. The old `mtd write` restore corrupted the UBI (see Install) |
| Switch tag / PPE Rx hashing | working (r39552): the switch uses the typed Atheros header (`qca-typed`, see [Performance](#performance)), so received traffic is hashed over all four EDMA Rx rings. WAN, LAN and DHCP re-tested |
| PPE flow offload | not supported, not needed: the offload code declines flows out of a `qca-typed` switch port (`ppe_offload: declined - odev=wan tagger 35 unsupported`) and Wi-Fi is never offloaded, so `flow_offloading_hw=1` does nothing (checked at r39552: same 2.04 / 2.21 Gbit/s routing with it on, no errors). Software flow offloading (`flow_offloading=1`) routes LAN <-> WAN at 2.0-2.2 Gbit/s (see [Performance](#performance)); keep it on and leave `flow_offloading_hw` off |
| Performance defaults | packet steering (`packet_steering 2`, `steering_flows 128`) by `uci-defaults/97-cudy-wr11000-defaults`, the PPE ports steered to CPUs 1-3, and the ath12k interrupts pinned (see [Performance](#performance)); no irqbalance. Verified at r39552 |

## Performance

Measured on 2026-12-19 (r39552), wired 10 GbE server to a 6 GHz 320 MHz
client (a Wi-Fi 7 phone):

- **Switch tag.** With QCA's 2-byte header the PPE cannot find the IP header
  behind the switch: every frame hashed to 0 and all received traffic
  landed on one EDMA Rx ring and CPU0. The switch now uses the typed
  header (`dsa-tag-protocol = "qca-typed"`: type 0xaaaa, then the 2-byte
  header). The PPE strips it and gives switch port N the virtual source
  port 64 + N, and the EDMA Rx path puts the header back for DSA (patches
  0468, 0469). All four Rx rings now carry traffic.
- **Interrupts.** The EDMA driver places Rx ring i and Tx completion ring i
  on CPU i (patch 0379 and main's 0372).
  `hotplug.d/ieee80211/42-ath12k-irq-affinity` spreads the ath12k datapath
  and copy-engine interrupts of both chips off CPU0, the 2.4 GHz monitor
  ring (always on, for RSSI and airtime) included;
  `/usr/libexec/platform/packet-steering.sh` steers the PPE ports to CPUs
  1-3. irqbalance is not used, as it would move these.
- **Result.** Wired to Wi-Fi went from 750 Mbit/s (CPU0 at 100%) to
  1.0-1.3 Gbit/s down and 2.0 Gbit/s up (the 2.5G wired limit). Download is
  now bound on the Wi-Fi side (ath12k / QCN9224 Tx and the link, no core
  saturated), not by Ethernet receive.
- **Routing.** A 2.5G laptop on lan1 to the server on the WAN side, with
  software flow offloading (`flow_offloading=1`), 4 TCP flows: 2.04 Gbit/s
  up and 2.21 Gbit/s down (line rate is about 2.35), busiest core 74%. At
  1 Gbit/s both directions ran at line rate with or without it, the busiest
  core at 22% with it and 67% without. The PPE hardware offload is not
  needed for this.

## Files added or changed for this device

```
target/linux/qualcommbe/dts/ipq5332-wr11000.dts                       new
target/linux/qualcommbe/files/drivers/net/dsa/qca/qca8386.c           new (SPNMX57 port)
target/linux/qualcommbe/patches-6.18/0460-net-dsa-qca-add-qca8386-driver.patch
target/linux/qualcommbe/patches-6.18/0461-net-phy-qca808x-bring-up-UNIPHY1-SerDes-in-switch-mode.patch
target/linux/qualcommbe/patches-6.18/0462-net-phy-qca808x-configure-switch-core-memories-in-switch-mode.patch
target/linux/qualcommbe/patches-6.18/0463-clk-qcom-nsscc-qca8k-keep-package-bus-clocks-on.patch
target/linux/qualcommbe/patches-6.18/0466-net-pcs-qcom-ipq9574-provide-uniphy-50MHz-clock-out-as-a-clock.patch
target/linux/qualcommbe/patches-6.18/0465-clk-qcom-nsscc-qca8k-wait-after-releasing-reset.patch
target/linux/qualcommbe/patches-6.18/0468-net-dsa-tag_qca-add-a-typed-four-byte-variant.patch   new
target/linux/qualcommbe/patches-6.18/0469-net-ethernet-qualcomm-ppe-parse-the-typed-Atheros-header.patch   new
target/linux/qualcommbe/patches-6.18/0470-net-ethernet-qualcomm-ppe-allocate-Rx-fill-buffers-from-slab.patch   new
target/linux/qualcommbe/patches-6.18/0471-net-ethernet-qualcomm-ppe-size-the-Rx-rings-by-system-memory.patch   new
target/linux/qualcommbe/ipq53xx/config-default                        CONFIG_NET_DSA_QCA8386=y
target/linux/generic/config-6.18                                      # CONFIG_NET_DSA_QCA8386 is not set
target/linux/qualcommbe/image/ipq53xx.mk                              Device/cudy_wr11000, Build/fit-arm32-uboot
target/linux/qualcommbe/ipq53xx/base-files/etc/board.d/01_leds
target/linux/qualcommbe/ipq53xx/base-files/etc/board.d/02_network
target/linux/qualcommbe/ipq53xx/base-files/etc/hotplug.d/firmware/12-ath12k-caldata
target/linux/qualcommbe/ipq53xx/base-files/etc/hotplug.d/ieee80211/41-cudy-wr11000-wifi-macs   new
target/linux/qualcommbe/ipq53xx/base-files/etc/uci-defaults/97-cudy-wr11000-defaults   new (packet steering)
target/linux/qualcommbe/ipq53xx/base-files/etc/hotplug.d/ieee80211/42-ath12k-irq-affinity   new
target/linux/qualcommbe/ipq53xx/base-files/usr/libexec/platform/packet-steering.sh   new
package/kernel/mac80211/patches/ath12k/991-wifi-ath12k-track-country-sent-to-firmware.patch   new
package/kernel/mac80211/patches/ath12k/992-wifi-ath12k-keep-regd-on-reg-event-without-rules.patch   new
package/kernel/mac80211/patches/ath12k/993-wifi-ath12k-select-AHB-memory-mode-like-PCI.patch   new
package/kernel/mac80211/patches/ath12k/994-wifi-ath12k-skip-rssi-chain-stats-for-unknown-vdevs.patch   new
package/kernel/mac80211/patches/ath12k/995-wifi-ath12k-allocate-Rx-ring-buffers-from-slab.patch   new
package/kernel/mac80211/patches/ath12k/996-wifi-ath12k-size-the-Rx-refill-ring-per-memory-profile.patch   new
target/linux/qualcommbe/ipq53xx/base-files/lib/upgrade/platform.sh     (BE6500 helper renamed remove_oem_ubi_rootfs; rootfs_data on rootfs_1)
target/linux/qualcommbe/ipq53xx/base-files/lib/preinit/25_cudy_wr11000_rootfs_1   new (attaches the overlay's UBI)
package/boot/uboot-tools/uboot-envtools/files/qualcommbe_ipq53xx
package/firmware/ipq-wifi/Makefile, src/board-cudy_wr11000.{ipq5332,qcn9274}
package/firmware/ath12k-firmware/                                      ath12k-firmware-qcn9274-wbe16 (QCN9224 WLAN.WBE.1.6-01342)
docs/cudy-wr11000/                                                     this file, backup/restore scripts, prebuilt images
```
