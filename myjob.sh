#!/usr/bin/env bash
# Source this file for the myjob command. Keep helpers and state in a subshell.
myjob() (
    local target_user=${USER_NAME:-${USER:-}} filter_cmd='' filter_gpu=''
    local watch_mode=0 show_all=0 user_set=0
    local reset='' header='' gpu='' cpu='' muted='' idle='' warning=''
    local IFS=$' \t\n'
    shopt -u nocasematch

    while (( $# )); do
        case $1 in
            -h|--help)
                printf '%s\n' \
                    'Usage: myjob [-w] [-a] [-c TEXT] [-i INDEX] [USER]' \
                    '  -w, --watch     Refresh every second (Ctrl+C to stop)' \
                    '  -a, --all       Include other users and idle GPUs' \
                    '  -c, --cmd TEXT  Match literal text in the full command' \
                    '  -i, --id INDEX  Restrict the GPU panel to one device'
                return 0
                ;;
            -w|--watch) watch_mode=1 ;;
            -a|--all) show_all=1 ;;
            -c|--cmd)
                case ${2-} in
                    ''|-w|--watch|-a|--all|-c|--cmd|-i|--id|-h|--help)
                        printf 'myjob: %s requires command text\n' "$1" >&2
                        return 2
                        ;;
                esac
                filter_cmd=$2
                shift
                ;;
            -i|--id)
                if [[ ! ${2-} =~ ^[0-9]+$ ]]; then
                    printf 'myjob: %s requires a non-negative GPU index\n' "$1" >&2
                    return 2
                fi
                filter_gpu=$2
                shift
                ;;
            -*) printf 'myjob: unknown option %s\n' "$1" >&2; return 2 ;;
            *)
                if (( user_set )) || [[ -z $1 ]]; then
                    printf 'myjob: expected one nonempty username\n' >&2
                    return 2
                fi
                target_user=$1
                user_set=1
                ;;
        esac
        shift
    done
    if [[ -z $target_user ]]; then
        target_user=$(id -un) || return 1
    fi

    if [[ -t 1 && -z ${NO_COLOR-} ]]; then
        reset=$'\033[0m'
        header=$'\033[1;37;44m'
        gpu=$'\033[1;33m'
        cpu=$'\033[1;36m'
        muted=$'\033[90m'
        idle=$'\033[1;32m'
        warning=$'\033[1;31m'
    fi

    _myjob_gpu_row() {
        printf '%s%-7s %-12s %3s %6s %8s %6s %9s %10s  %s%s\n' \
            "$@" "$reset"
    }

    _myjob_cpu_row() {
        printf '%s%-7s %-12s %3s %3s %10s %9s %-5s %6s %5s %10s  %s%s\n' \
            "$@" "$reset"
    }

    _myjob_frame() {
        local devices='' apps='' gpu_status='' snapshot=''
        local uuid index temp power util app_uuid pid vram
        local owner priority nice vsz rss state pcpu pmem time cmd color
        local row count=0 shown=0 busy pos flagged=''
        local -a order=()
        local -a scope=(-u "$target_user")
        local -A owners=() times=() commands=() rows=() on_gpu=() alerts=()

        # Query once per frame. No arguments are ever re-parsed as shell code.
        if ! devices=$(nvidia-smi \
            --query-gpu=uuid,index,temperature.gpu,power.draw,utilization.gpu \
            --format=csv,noheader,nounits 2>/dev/null) || [[ -z $devices ]]; then
            gpu_status='GPU unavailable (no device or nvidia-smi unavailable)'
        elif ! apps=$(nvidia-smi --query-compute-apps=gpu_uuid,pid,used_memory \
            --format=csv,noheader,nounits 2>/dev/null); then
            gpu_status='GPU process query unavailable'
        fi

        # Use a single sorted process snapshot for both panels.
        if (( show_all )); then scope=(-e); fi
        if ! snapshot=$(LC_NUMERIC=C ps "${scope[@]}" -ww --sort=-pcpu --no-headers \
            -o pid,user:64,pri,ni,vsz,rss,stat,pcpu,pmem,time,args); then
            printf 'myjob: cannot read process information\n' >&2
            return 1
        fi
        while read -r pid owner priority nice vsz rss state pcpu pmem time cmd; do
            [[ $pid =~ ^[1-9][0-9]*$ ]] || continue
            (( show_all )) || [[ $owner == "$target_user" ]] || continue
            [[ $cmd == *"$filter_cmd"* ]] || continue
            # Filter the full command first, then shorten only the displayed copy.
            cmd=${cmd//[[:cntrl:]]/?}
            if (( ${#cmd} > 54 )); then cmd=${cmd:0:51}...; fi
            order[count++]=$pid
            owners[$pid]=$owner
            commands[$pid]=$cmd
            times[$pid]=$time
            printf -v row '%s\t%s\t%s\t%s\t%s\t%s\t%s' \
                "$priority" "$nice" "$vsz" "$rss" "$state" "$pcpu" "$pmem"
            rows[$pid]=$row
        done <<< "$snapshot"

        printf '%sGPU Tasks%s\n' "$header" "$reset"
        _myjob_gpu_row '' PID USER GPU TEMP/C POWER/W UTIL% VRAM/MiB CPU-TIME COMMAND
        if [[ $gpu_status ]]; then
            printf '%s\n' "$gpu_status"
        else
            devices=${devices//[[:blank:]]/}
            apps=${apps//[[:blank:]]/}
            while IFS=, read -r uuid index temp power util; do
                [[ $uuid && $index =~ ^[0-9]+$ ]] || continue
                [[ -z $filter_gpu || $filter_gpu == "$index" ]] || continue
                busy=0
                while IFS=, read -r app_uuid pid vram; do
                    [[ $uuid == "$app_uuid" ]] || continue
                    busy=1
                    [[ $pid =~ ^[1-9][0-9]*$ && ${owners[$pid]+found} ]] || continue
                    color=$gpu
                    [[ ${owners[$pid]} == "$target_user" ]] || color=$muted
                    if [[ $temp =~ ^[0-9]+$ ]] && (( 10#$temp >= 80 )); then
                        color=$warning
                        alerts[$pid]=1
                    fi
                    _myjob_gpu_row "$color" "$pid" "${owners[$pid]}" "$index" \
                        "$temp" "$power" "$util" "$vram" "${times[$pid]}" "${commands[$pid]}"
                    on_gpu[$pid]=1
                    shown=1
                done <<< "$apps"
                if (( show_all && ! busy )) && [[ -z $filter_cmd ]]; then
                    _myjob_gpu_row "$idle" - - "$index" "$temp" "$power" "$util" 0 - '[IDLE]'
                    shown=1
                fi
            done <<< "$devices"
            (( shown )) || printf 'No matching GPU tasks\n'
        fi

        printf '\n%sCPU Tasks%s\n' "$header" "$reset"
        _myjob_cpu_row '' PID USER PR NI VIRT/KiB RES/KiB STAT %CPU %MEM CPU-TIME COMMAND
        for (( pos=0; pos<count; pos++ )); do
            pid=${order[pos]}
            (( pos < 15 )) || [[ ${on_gpu[$pid]+found} ]] || continue
            read -r priority nice vsz rss state pcpu pmem <<< "${rows[$pid]}"
            color=$cpu
            [[ ${owners[$pid]} == "$target_user" ]] || color=$muted
            if [[ $state == Z* ]] || {
                [[ $pcpu =~ ^[0-9]+([.][0-9]+)?$ ]] && (( 10#${pcpu%%.*} >= 2000 ))
            }; then
                color=$warning
                alerts[$pid]=1
            fi
            _myjob_cpu_row "$color" "$pid" "${owners[$pid]}" "$priority" "$nice" "$vsz" \
                "$rss" "$state" "$pcpu" "$pmem" "${times[$pid]}" "${commands[$pid]}"
            if [[ ${alerts[$pid]+found} ]]; then flagged+=" $pid"; fi
        done
        (( count )) || printf 'No matching CPU tasks\n'
        if [[ $flagged ]]; then
            printf '\n%sReview flagged PIDs:%s%s\n' "$warning" "$flagged" "$reset"
        fi
    }

    while :; do
        if (( watch_mode )) && [[ -t 1 ]]; then printf '\033[H\033[2J'; fi
        _myjob_frame || return 1
        (( watch_mode )) || break
        sleep 1 || return 1
    done
)

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    myjob "$@"
fi
