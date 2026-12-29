# shellcheck shell=bash
# shellcheck disable=SC2154 # GPU_IDS is prepended by nvidia-toggle.nix
#
# nvidia: move the passthrough GPU between vfio-pci (VMs) and the host drivers.
# Wrapped by writeShellApplication (set -euo pipefail) in nvidia-toggle.nix.

LOCK=/run/nvidia-toggle.lock
UNIT=nvidia-disconnect
KILL_GRACE=10
# Never signalled by --allow-term/--allow-kill: killing these ends the session.
PROTECTED_RE='^(Hyprland|Xwayland|systemd.*)$'
NVIDIA_MODULES=(nvidia_drm nvidia_modeset nvidia_uvm nvidia)

SELF=$(readlink -f "$0")
ORIG_ARGS=("$@")

usage() {
	cat <<EOF
Usage:
  nvidia --status
  nvidia --connect
  nvidia --disconnect [-h|--hold | -d|--daemon] [--allow-term | --allow-kill] [--timeout SEC]
  nvidia --help

  --status       Show which driver owns each function of the card.
  --connect      Give the card to the host (nvidia + snd_hda_intel).
  --disconnect   Give the card back to vfio-pci for VMs. Fails at once,
                 listing them, if any process still has the card open.

Disconnect options:
  -h, --hold     Wait in this terminal until nothing has the card open,
                 then disconnect.
  -d, --daemon   Same wait, as the background unit $UNIT
                 (follow with: journalctl -u $UNIT -f).
  --allow-term   With --hold/--daemon: SIGTERM the processes holding the card.
  --allow-kill   Like --allow-term, then SIGKILL whatever is left after ${KILL_GRACE}s.
  --timeout SEC  Give up after SEC seconds (default 60), list the holders, exit 1.

Hyprland, Xwayland, systemd and PID 1 are never signalled.
EOF
}

die() {
	echo "nvidia: $*" >&2
	exit 1
}

usage_error() {
	echo "nvidia: $*" >&2
	echo "Try 'nvidia --help'." >&2
	exit 2
}

info() { echo "nvidia: $*"; }

# --- devices -----------------------------------------------------------------

DEVICES=()
find_devices() {
	local d id want
	for d in /sys/bus/pci/devices/*; do
		id="$(<"$d/vendor")"
		id="${id#0x}:$(<"$d/device")"
		id="${id/:0x/:}"
		for want in $GPU_IDS; do
			if [[ $id == "$want" ]]; then
				DEVICES+=("$d")
			fi
		done
	done
	((${#DEVICES[@]})) || die "no PCI device matches $GPU_IDS"
}

current_driver() {
	if [[ -e $1/driver ]]; then
		basename "$(readlink -f "$1/driver")"
	else
		echo none
	fi
}

host_driver() {
	local class
	class=$(<"$1/class")
	case $class in
	0x03*) echo nvidia ;;
	0x0403*) echo snd_hda_intel ;;
	*) die "${1##*/}: don't know a host driver for PCI class $class" ;;
	esac
}

# all | none | some: how many functions are bound to the given driver kind.
state() {
	local want=$1 d n=0 drv
	for d in "${DEVICES[@]}"; do
		drv=$(current_driver "$d")
		if [[ $want == vfio ]]; then
			[[ $drv == vfio-pci ]] && n=$((n + 1))
		else
			[[ $drv == "$(host_driver "$d")" ]] && n=$((n + 1))
		fi
	done
	if ((n == ${#DEVICES[@]})); then
		echo all
	elif ((n == 0)); then
		echo none
	else
		echo some
	fi
}

# Bind every function whose override is set: unbinding is done by the caller.
probe_unbound() {
	local d
	for d in "${DEVICES[@]}"; do
		if [[ ! -e $d/driver ]]; then
			echo "${d##*/}" >/sys/bus/pci/drivers_probe || true
		fi
	done
	udevadm settle --timeout=10 || true
}

set_override_and_unbind() {
	local d=$1 drv=$2
	echo "$drv" >"$d/driver_override"
	if [[ -e $d/driver ]]; then
		echo "${d##*/}" >"$d/driver/unbind"
	fi
}

verify() {
	local want=$1 d drv expected ok=1
	for d in "${DEVICES[@]}"; do
		drv=$(current_driver "$d")
		if [[ $want == vfio ]]; then expected=vfio-pci; else expected=$(host_driver "$d"); fi
		if [[ $drv != "$expected" ]]; then
			echo "nvidia: ${d##*/} is on '$drv', expected '$expected'" >&2
			ok=0
		fi
	done
	((ok))
}

# --- holders -----------------------------------------------------------------

# Device nodes that keep the nvidia driver busy: the global /dev/nvidia* nodes
# and this card's own DRM nodes.
holder_nodes() {
	local d n
	shopt -s nullglob
	for n in /dev/nvidia*; do
		[[ -c $n ]] && echo "$n"
	done
	for d in "${DEVICES[@]}"; do
		for n in "$d"/drm/card* "$d"/drm/renderD*; do
			[[ -c /dev/dri/${n##*/} ]] && echo "/dev/dri/${n##*/}"
		done
	done
	shopt -u nullglob
}

# PIDs (one per line) with any holder node open.
holder_pids() {
	local nodes
	mapfile -t nodes < <(holder_nodes)
	((${#nodes[@]})) || return 0
	# fuser prints PIDs on stdout and everything else on stderr.
	{ fuser "${nodes[@]}" 2>/dev/null || true; } | tr -s ' \t' '\n' | sed '/^$/d' | sort -un
}

list_holders() {
	local pids=("$@")
	echo "Processes holding the NVIDIA card:" >&2
	ps -o pid=,user=,comm=,args= -p "$(
		IFS=,
		echo "${pids[*]}"
	)" | sed 's/^/  /' >&2 || true
}

is_protected() {
	local pid=$1 comm
	((pid == 1)) && return 0
	comm=$(ps -o comm= -p "$pid" 2>/dev/null) || return 1
	[[ $comm =~ $PROTECTED_RE ]]
}

signal_holders() {
	local sig=$1 pid comm
	local pids
	mapfile -t pids < <(holder_pids)
	for pid in "${pids[@]}"; do
		comm=$(ps -o comm= -p "$pid" 2>/dev/null) || continue
		if is_protected "$pid"; then
			info "won't signal protected process $pid ($comm)"
			continue
		fi
		info "sending SIG$sig to $pid ($comm)"
		kill -s "$sig" "$pid" 2>/dev/null || true
	done
}

# --- commands ----------------------------------------------------------------

cmd_status() {
	local d drv
	for d in "${DEVICES[@]}"; do
		drv=$(current_driver "$d")
		printf '%s  %s:%s  %s\n' "${d##*/}" "$(sed 's/^0x//' "$d/vendor")" \
			"$(sed 's/^0x//' "$d/device")" "$drv"
	done
	if [[ $(state vfio) == all ]]; then
		echo "state: disconnected (vfio-pci, available to VMs)"
	elif [[ $(state host) == all ]]; then
		echo "state: connected (host drivers)"
	else
		echo "state: mixed; run 'nvidia --connect' or 'nvidia --disconnect'"
	fi
	if systemctl is-active --quiet "$UNIT" 2>/dev/null; then
		echo "pending: $UNIT is waiting to disconnect (journalctl -u $UNIT -f)"
	fi
}

take_lock() {
	exec 9>"$LOCK"
	flock -n 9 || die "another 'nvidia --connect/--disconnect' is running"
}

cmd_connect() {
	take_lock
	if [[ $(state host) == all ]]; then
		info "already connected to the host"
		return 0
	fi
	if systemctl is-active --quiet "$UNIT" 2>/dev/null; then
		die "$UNIT is waiting to disconnect; stop it first: systemctl stop $UNIT"
	fi

	local d group
	for d in "${DEVICES[@]}"; do
		if [[ $(current_driver "$d") == vfio-pci && -e $d/iommu_group ]]; then
			group=$(basename "$(readlink -f "$d/iommu_group")")
			if [[ -e /dev/vfio/$group ]] && fuser -s "/dev/vfio/$group" 2>/dev/null; then
				die "the card is in use by a VM (/dev/vfio/$group is open); shut the VM down first"
			fi
		fi
	done

	for d in "${DEVICES[@]}"; do
		set_override_and_unbind "$d" "$(host_driver "$d")"
	done
	modprobe nvidia_drm
	modprobe nvidia_uvm || echo "nvidia: warning: could not load nvidia_uvm (CUDA)" >&2
	modprobe snd_hda_intel
	probe_unbound

	verify host || die "connect did not complete; see 'nvidia --status'"
	info "connected to the host (check with: nvidia-smi)"
}

do_disconnect() {
	local d
	modprobe vfio-pci
	for d in "${DEVICES[@]}"; do
		set_override_and_unbind "$d" vfio-pci
	done
	probe_unbound
	verify vfio || die "disconnect did not complete; see 'nvidia --status'"

	if ! modprobe -r -a "${NVIDIA_MODULES[@]}" 2>/dev/null; then
		echo "nvidia: warning: could not unload every NVIDIA module (card is on vfio-pci regardless)" >&2
	fi
	info "disconnected: the card is on vfio-pci and available to VMs"
}

cmd_disconnect() {
	if [[ $(state vfio) == all ]]; then
		info "already disconnected (vfio-pci)"
		return 0
	fi

	if [[ $mode == daemon ]]; then
		local pids
		mapfile -t pids < <(holder_pids)
		if ((${#pids[@]} == 0)); then
			mode=""
		else
			if systemctl is-active --quiet "$UNIT" 2>/dev/null; then
				die "$UNIT is already waiting to disconnect (journalctl -u $UNIT -f)"
			fi
			local args=(--disconnect --hold --timeout "$timeout")
			[[ $allow == term ]] && args+=(--allow-term)
			[[ $allow == kill ]] && args+=(--allow-kill)
			systemd-run --quiet --collect --unit="$UNIT" \
				--description="Disconnect NVIDIA GPU from the host" -- "$SELF" "${args[@]}"
			info "${#pids[@]} process(es) hold the card; $UNIT will disconnect it once they're gone (timeout ${timeout}s)"
			info "follow with: journalctl -u $UNIT -f    check with: nvidia --status"
			return 0
		fi
	fi

	take_lock

	local pids
	mapfile -t pids < <(holder_pids)
	if ((${#pids[@]})); then
		if [[ -z $mode ]]; then
			list_holders "${pids[@]}"
			die "card is in use; close those, or use --hold / --daemon"
		fi

		list_holders "${pids[@]}"
		info "waiting up to ${timeout}s for them to close..."
		local deadline=$((SECONDS + timeout)) term_at=-1 killed=0
		if [[ -n $allow ]]; then
			signal_holders TERM
			term_at=$SECONDS
		fi
		while :; do
			mapfile -t pids < <(holder_pids)
			((${#pids[@]})) || break
			if [[ $allow == kill ]] && ((! killed && term_at >= 0 && SECONDS - term_at >= KILL_GRACE)); then
				signal_holders KILL
				killed=1
			fi
			if ((SECONDS >= deadline)); then
				list_holders "${pids[@]}"
				die "timed out after ${timeout}s; card is still in use"
			fi
			sleep 1
		done
		info "card is free"
	fi

	do_disconnect
}

# --- arguments ---------------------------------------------------------------

cmd="" mode="" allow="" timeout=60 timeout_set=0

set_cmd() {
	[[ -z $cmd || $cmd == "$1" ]] || usage_error "pick one of --connect, --disconnect, --status"
	cmd=$1
}

set_mode() {
	[[ -z $mode || $mode == "$1" ]] || usage_error "--hold and --daemon can't be combined"
	mode=$1
}

set_timeout() {
	[[ $1 =~ ^[0-9]+$ ]] || usage_error "--timeout needs a number of seconds, got '$1'"
	timeout=$1
	timeout_set=1
}

while (($#)); do
	case $1 in
	--connect | connect) set_cmd connect ;;
	--disconnect | disconnect) set_cmd disconnect ;;
	--status | status) set_cmd status ;;
	--help | help)
		usage
		exit 0
		;;
	-h | --hold) set_mode hold ;;
	-d | --daemon) set_mode daemon ;;
	--allow-term) [[ $allow == kill ]] || allow=term ;;
	--allow-kill) allow="kill" ;;
	--timeout)
		(($# >= 2)) || usage_error "--timeout needs a value"
		set_timeout "$2"
		shift
		;;
	--timeout=*) set_timeout "${1#--timeout=}" ;;
	*) usage_error "unknown argument '$1'" ;;
	esac
	shift
done

[[ -n $cmd ]] || {
	usage >&2
	exit 2
}
if [[ $cmd != disconnect ]] && [[ -n $mode || -n $allow || $timeout_set == 1 ]]; then
	usage_error "--hold, --daemon, --allow-*, --timeout only apply to --disconnect"
fi
if [[ -n $allow || $timeout_set == 1 ]] && [[ -z $mode ]]; then
	usage_error "--allow-term, --allow-kill and --timeout need --hold or --daemon"
fi

if [[ $cmd != status && $EUID -ne 0 ]]; then
	exec sudo -- "$SELF" "${ORIG_ARGS[@]}"
fi

find_devices
case $cmd in
status) cmd_status ;;
connect) cmd_connect ;;
disconnect) cmd_disconnect ;;
esac
