# shellcheck shell=bash
# bash completion for the `nvidia` command (nvidia-toggle.sh).
# Commands first; the wait options only after --disconnect, and
# --allow-term/--allow-kill/--timeout only once --hold or --daemon is given.

_nvidia() {
	local cur prev cmd="" mode="" allow="" timeout="" w opts=""
	cur=${COMP_WORDS[COMP_CWORD]}
	prev=${COMP_WORDS[COMP_CWORD - 1]}

	for w in "${COMP_WORDS[@]:1:COMP_CWORD-1}"; do
		case $w in
		--connect | connect | --disconnect | disconnect | --status | status | --help | help) cmd=${w#--} ;;
		-h | --hold | -d | --daemon) mode=1 ;;
		--allow-term | --allow-kill) allow=1 ;;
		--timeout | --timeout=*) timeout=1 ;;
		esac
	done

	if [[ $prev == --timeout ]]; then
		mapfile -t COMPREPLY < <(compgen -W "30 60 120 300" -- "$cur")
		return
	fi

	case $cmd in
	"") opts="--status --connect --disconnect --help" ;;
	disconnect)
		if [[ -z $mode ]]; then
			opts="-h --hold -d --daemon"
		else
			[[ -z $allow ]] && opts+=" --allow-term --allow-kill"
			[[ -z $timeout ]] && opts+=" --timeout"
		fi
		;;
	esac

	mapfile -t COMPREPLY < <(compgen -W "$opts" -- "$cur")
}

complete -F _nvidia nvidia
