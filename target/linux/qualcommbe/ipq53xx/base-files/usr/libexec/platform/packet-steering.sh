#!/bin/sh
# Packet steering for the Qualcomm IPQ53xx PPE ports (qcom_ppe / EDMA).
#
# Run the generic steering logic first, so Wi-Fi and everything else is
# configured as usual, then steer the PPE ports to every core except CPU0.
#
# The driver spreads the PPE hash over four EDMA Rx rings, one per core,
# but behind the DSA switch everything received arrives on the first ring
# (rxdesc_12, CPU0): the PPE queue counters show it all in queue 0. With
# RPS off, CPU0 then takes the Rx interrupt, the bridge, the Wi-Fi Tx and
# its completions, and a wired to Wi-Fi download stalls at ~750 Mbit/s with
# CPU0 at 100%. Steering eth0 to CPUs 1-3 leaves CPU0 the interrupt and
# NAPI poll only; measured on the Cudy WR11000 to a 6 GHz 320 MHz client,
# the download rose to 1.2 Gbit/s with the load spread over all cores.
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
