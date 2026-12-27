#!/usr/bin/env bash
# All process/device queries and refresh delays use local fixtures.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
exec 3>/dev/null

USER_NAME=alice
USER=demo
scenario=normal
ps() {
    printf 'ps %s\n' "${*:1:2}" >&3
    [[ $* == *--sort=-pcpu* ]] || return 1
    [[ $scenario != ps_error ]] || return 1
    if [[ $scenario == many ]]; then
        local i
        for (( i=1; i<=17; i++ )); do
            printf '%s alice 19 0 100 50 S %s 1.0 00:00:01 job%s\n' "$i" "$(( 18-i ))" "$i"
        done
        return 0
    fi
    printf '%s\n' \
        '3142 alice 19 0 8849200 3214000 Rl 320.5 4.8 01:18:22 python train.py --epochs 40' \
        '6821 bob 19 0 5184200 2048000 Sl 125.2 3.1 00:41:09 python eval.py --set night' \
        '7180 alice 19 0 302400 68400 S 2.8 0.1 00:00:08 python plot.py' \
        '7410 demo 19 0 102400 51200 S 0.2 0.1 00:00:04 bash'
    if [[ $scenario == literals ]]; then
        printf '%s\n' \
            '901 alice 19 0 100 50 S 0.1 0.0 00:00:01 task [a].* \path --device' \
            "902 alice 19 0 100 50 S 0.1 0.0 00:00:01 task a;b 'quoted' tail" \
            '903 alice 19 0 100 50 S 0.1 0.0 00:00:01 task a123' \
            '904 alice 19 0 100 50 S 0.1 0.0 00:00:01 abcdefghijklmnopqrstuvwxyz0123456789abcdefghijklmnopqrstuvwxyz end-marker'
    elif [[ $scenario == alerts ]]; then
        printf '%s\n' \
            '811 alice 19 0 100 50 R 2000.0 2.0 00:00:01 cpu_task' \
            '812 alice 19 0 100 50 Z 0.0 0.0 00:00:01 defunct_task'
    fi
}

nvidia-smi() {
    [[ $scenario != missing ]] || return 1
    case $1 in
        --query-gpu=*)
            [[ $scenario != empty ]] || return 0
            printf '%s\n' 'GPU-a, 0, 67, 183.25, 86' \
                'GPU-b, 1, 82, 247.80, 98' 'GPU-c, 2, 36, 15.80, 0'
            ;;
        --query-compute-apps=*)
            case $scenario in
                query_error) return 1 ;;
                idle) return 0 ;;
                stale) printf '%s\n' 'GPU-a, 666, 512' ;;
                many) printf '%s\n' 'GPU-a, 17, 32' 'GPU-b, 17, 32' ;;
                *) printf '%s\n' 'GPU-a, 3142, 6144' 'GPU-b, 6821, 12288' ;;
            esac
            ;;
        *) return 1 ;;
    esac
}

ticks=0
sleep() {
    [[ $1 == 1 ]] || return 1
    (( ++ticks < 2 ))
}

# shellcheck source=myjob.sh
source ./myjob.sh
if [[ ${1-} == --demo ]]; then
    myjob -a
    exit 0
fi

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
contains() { [[ $output == *"$1"* ]] || fail "missing $1 in: $output"; }
excludes() { [[ $output != *"$1"* ]] || fail "unexpected $1 in: $output"; }
invalid() {
    local status=0
    myjob "$@" >/dev/null 2>&1 || status=$?
    [[ $status == 2 ]] || fail "invalid options accepted: $*"
}

[[ $USER_NAME == alice ]] || fail 'sourcing changed USER_NAME'
output=$(myjob)
contains 'python train.py'
contains 'python plot.py'
excludes 'bob'
excludes '[IDLE]'
excludes 'Review flagged'
output=$(USER_NAME='' myjob)
contains 'demo'
excludes 'alice'
output=$(myjob bob)
contains 'eval.py'
excludes 'alice'
output=$(myjob --all)
contains '[IDLE]'
contains 'Review flagged PIDs: 6821'
excludes 'kill '
[[ $(myjob 3>&1 >/dev/null) == 'ps -u alice' ]] || fail 'wrong default query'
[[ $(myjob -a 3>&1 >/dev/null) == 'ps -e -ww' ]] || fail 'wrong global query'
output=$(myjob -a --id 0)
excludes '12288'
contains '6144'
contains 'eval.py'
output=$(myjob -a -c 'plot.py')
contains 'No matching GPU tasks'
excludes '[IDLE]'
output=$(myjob -a -i 9)
contains 'No matching GPU tasks'
output=$(myjob -c 'PYTHON')
contains 'No matching CPU tasks'
contains 'No matching GPU tasks'

scenario=literals
output=$(myjob --cmd '[a].* \path')
contains 'task [a].*'
excludes 'task a123'
output=$(myjob -c '--device')
contains 'task [a].*'
output=$(myjob -c 'end-marker')
contains '...'
excludes 'end-marker'
status=0
output=$(myjob --watch -c "a;b 'quoted'") || status=$?
[[ $status == 1 ]] || fail 'watch did not stop at the mocked sleep'
contains "task a;b 'quoted'"
[[ $output == *'CPU Tasks'*'CPU Tasks'* ]] || fail 'watch failed to refresh'
excludes 'train.py'

for scenario in missing empty; do
    output=$(myjob -a)
    contains 'GPU unavailable'
    contains 'train.py'
    excludes '[IDLE]'
done
scenario=query_error
output=$(myjob -a)
contains 'GPU process query unavailable'
excludes '[IDLE]'
scenario=idle
output=$(myjob -a)
[[ $output == *'[IDLE]'*'[IDLE]'*'[IDLE]'* ]] || fail 'missing idle GPU'
scenario=stale
output=$(myjob -a -i 0)
contains 'No matching GPU tasks'
excludes '[IDLE]'
scenario=many
output=$(myjob -a)
contains 'job15'
excludes 'job16'
[[ $output == *'job17'*'job17'*'job17'* ]] || fail 'missing shared GPU job'
excludes '17 17'
scenario=alerts
output=$(myjob)
contains 'Review flagged PIDs: 811 812'
scenario=ps_error
if myjob >/dev/null 2>&1; then fail 'process query failed silently'; fi

invalid -c
invalid --cmd ''
invalid -c -a
invalid --id
invalid -i -1
invalid -i 0,2
invalid --unknown
invalid alice bob
scenario=normal
myjob --help >/dev/null
unset USER_NAME
pid=unchanged
myjob -a >/dev/null
[[ $pid == unchanged && ! ${USER_NAME+set} ]] || fail 'caller state changed'
if declare -F _myjob_frame >/dev/null; then fail 'helper leaked'; fi
printf 'PowerMonitor checks passed\n'
