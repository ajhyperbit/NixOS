#!/usr/bin/env bash

## Usage
usage() {
	printf "Usage:\t %s <host> <rebuild method>\n\n" "$0"
	printf "host:\t Requires a valid hostname from nixosConfigurations inside flake.nix\n"
	printf "rebuild method:\t Rebuild methods are either switch, boot, test, build, or dry-activate.\n"
	printf "Arguments put after the ones listed above will be used as arguments for nixos-rebuild command.\n\n"
	printf "More details on rebuild methods here: https://nixos.wiki/wiki/Nixos-rebuild\n"
}

if [ "$1" == "check" ]; then
	nix flake check
	exit 0
elif [ "$1" == "fmt" ] || [ "$1" == "format" ]; then
	nix fmt
	exit 0
fi

if [ $# -eq 1 ]; then # if help requested
	if [ "$1" = "-h" ]; then
		usage
		exit 1
	fi
	if [ "$1" = "--help" ]; then
		usage
		exit 1
	fi
	printf "Don't recognize %s exiting...\n\n" "$1"
	usage
	exit 2
fi

host=${1:-}
reswitch=${2:-}

host=${1:-}
reswitch=${2:-}

# Split off flags, everything else is forwarded to nh / nixos-rebuild
use_log=0
args=()
for a in "${@:3}"; do
	case "$a" in
	--log | --keep-log) use_log=1 ;;
	*) args+=("$a") ;;
	esac
done

user=$LOGNAME
#if [ -z "$user" ] then
#user=$(logname)
#fi
#LINK - https://unix.stackexchange.com/questions/479102/how-can-i-filter-read-only-file-systems-out-of-df-output#:~:text=df%20%2D%2Doutput%3Dpcent%2Ctarget%20%24(mount%20%2Dt%20ext4%20%7C%20grep%20rw%20%7C%20cut%20%2Dd%22%20%22%20%2Df1)
#storage=$(df --output=pcent,target $(mount -t ext4 | grep rw | cut -d" " -f1) | head -n -1)

if [ -z "$host" ] || [ -z "$reswitch" ]; then
	printf "Usage: %s <host> <rebuild method>\n" "$0"
	printf "  <host>: 'nixos' or 'nixtop'\n"
	printf "  <rebuild method>: 'switch', 'boot', 'test', or 'build'\n"
	printf "For more help, use -h or --help\n"
	exit 3
fi

path=$(pwd)

if [ "$path" != /home/"$user"/NixOS-Hyprland ]; then
	pushd ~/NixOS-Hyprland || exit
fi

#Code block for choices
choose() {
	local default="$1"
	local prompt="$2"
	local answer
	local command="$3"

	# shellcheck disable=SC2162
	read -p "$prompt" answer
	[ -z "$answer" ] && answer="$default"

	case "$answer" in
	[yY1]) #printf "answered yes!\n"
		eval "$command"
		;;
	[nN0])
		printf "Ok.\n"
		;;
	[qQ])
		printf "Exiting....\n"
		exit 5
		;;
	#REVIEW - Requires Testing
	#[sS]  ) printf "Running as sudo...\n"
	#    eval "sudo $command"
	#    ;;
	*)
		printf "%b" "Unexpected answer '$answer'!\n" >&2
		exit 3
		;;
	esac
}

choose "n" "Do you want to update flake.lock? [(Y)es/(N)o] (Default: No): " "source ~/NixOS-Hyprland/scripts/update-flake.sh"

printf "NixOS Rebuilding...\n"

set -o pipefail

needs_root=1
[ "$reswitch" = "build" ] && needs_root=0

keepalive() { while true; do
	sleep 50
	sudo -v
done; }

if command -v nh >/dev/null 2>&1; then
	if [ "$use_log" -eq 1 ]; then
		# script pty: keepalive has to live inside it to share nh's tty timestamp
		cmd=$(printf '%q ' nh os "$reswitch" -H "$host" "${args[@]}")
		if [ "$needs_root" -eq 1 ]; then
			# shellcheck disable=SC2016
			inner='sudo -v || exit 1; ( while true; do sleep 50; sudo -v; done ) & ka=$!; trap "kill $ka 2>/dev/null" EXIT; '"$cmd"
		else
			inner="$cmd"
		fi
		script -qefc "$inner" nixos-switch.log
	else
		# Real tty: normal timestamp applies and persists across runs
		if [ "$needs_root" -eq 1 ]; then
			sudo -v
			keepalive &
			KEEPALIVE_PID=$!
			trap 'kill $KEEPALIVE_PID 2>/dev/null' EXIT
		fi
		nh os "$reswitch" -H "$host" "${args[@]}"
	fi
else
	sudo -v
	keepalive &
	KEEPALIVE_PID=$!
	trap 'kill $KEEPALIVE_PID 2>/dev/null' EXIT

	if command -v nom >/dev/null 2>&1 && command -v unbuffer >/dev/null 2>&1; then
		sudo unbuffer nixos-rebuild "$reswitch" --upgrade --show-trace --flake .#"$host" --log-format internal-json |& tee nixos-switch.log | nom --json
	else
		sudo nix-shell -p nix-output-monitor.out expect.out --run "unbuffer nixos-rebuild $reswitch --upgrade --show-trace --flake .#$host --log-format internal-json |& nom --json"
	fi
fi

current_tag=$(nixos-rebuild list-generations | grep True | grep -Eo '[0-9]+' | head -1)

hostname=$(uname -n)

hash=$(git rev-parse --short HEAD)

if [[ $(git status --short) != '' ]]; then
	dirty='-dirty'
fi

if [ "$reswitch" != "test" ] && [ "$reswitch" != "build" ]; then
	#Pulled from https://github.com/NixOS/nixpkgs/blob/66aa98b29099c636622a9d9c18370f13701716f6/pkgs/os-specific/linux/nixos-rebuild/nixos-rebuild.sh#L596
	last_tag=$(git describe --tags --always)
	hash=$(git rev-parse --short HEAD)

	if [[ $(git status --short) != '' ]]; then
		dirty='-dirty'
	fi

	if [ "$last_tag" != "Gen-$hostname-$current_tag-$hash$dirty" ]; then
		# shellcheck disable=SC2086
		git tag Gen-$hostname-$current_tag-$hash$dirty

		printf "Last tag: %s\n" "$last_tag"

		# choose "y" "Do you want to push the tag Gen-"${hostname}"-"${current_tag}"-"${hash}${dirty}"? [(Y)es/(N)o/(Q)uit] (Default: Yes): " "git push origin tag Gen-$host-$current_tag-$hash$dirty"
	fi
fi

printf 'Gen-%s-%s-%s\n' "${hostname}" "${current_tag}" "${hash}${dirty}"

if [ "$path" != /home/"$user"/NixOS-Hyprland ]; then
	popd || exit
fi

exit 0
