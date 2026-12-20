#!/bin/sh
# Packet steering for the Qualcomm IPQ53xx PPE ports (qcom_ppe / EDMA).
#
# Run the generic steering logic first, so Wi-Fi and everything else is
# configured as usual, then steer the PPE ports to every core except CPU0.
#
# CPU0 also takes the EDMA Rx ring of unhashed traffic and most of the
# Wi-Fi copy engine interrupts. Before the switch used the typed Atheros
# header (dsa-tag-protocol "qca-typed"), the PPE could not hash anything
# behind it and all received traffic arrived on that one ring; with RPS
# off, CPU0 then took the Rx interrupt, the bridge, the Wi-Fi Tx and its
# completions, and a wired to Wi-Fi download stalled at ~750 Mbit/s with
# CPU0 at 100%. Steering eth0 to CPUs 1-3 leaves CPU0 the interrupt and
# NAPI poll only. With the hash working it is still slightly ahead
# (8 flows to a 6 GHz 320 MHz client on the Cudy WR11000: 1.09 against
# 1.00 Gbit/s), and it keeps CPU0 free whatever the flows hash to.
#
# The generic logic cannot do this: with no threaded NAPI on these devices
# it takes the single-device path and writes one single-CPU mask across
# every rx-* queue. Other devices are left as the generic logic configured
# them.

steering_flows="$(uci -q get network.@globals[0].steering_flows)"
[ "${steering_flows:-0}" -gt 0 ] && opts="-l $steering_flows"

/usr/libexec/network/packet-steering.uc $opts "$1"

ncpus="$(grep -c '^processor' /proc/cpuinfo)"
mask=0
[ "$ncpus" -gt 1 ] && mask="$(printf '%x' $(( (1 << ncpus) - 2 )))"

for dev in /sys/class/net/*; do
	[ -d "$dev/device" ] || continue
	case "$(basename "$(readlink -f "$dev/device")")" in
	*.ethernet)
		for q in "$dev"/queues/rx-*; do
			[ -f "$q/rps_cpus" ] && echo "$mask" > "$q/rps_cpus"
		done
		;;
	esac
done

exit 0
