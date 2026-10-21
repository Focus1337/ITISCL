#!/usr/bin/env bash

fail() {
    printf '%s\n' "$1" >&2
    exit 1
}

directory=.
mask='*'
number=
while (( $# > 0 )); do
    case $1 in
        --path|--mask|--number)
            (( $# >= 2 )) || fail "Не задано значение для $1."
            case $1 in
                --path) directory=$2 ;;
                --mask) mask=$2 ;;
                --number)
                    [[ $2 =~ ^[0-9]+$ && $2 == *[1-9]* ]] ||
                        fail 'Лимит процессов должен быть положительным целым числом.'
                    number=${2#"${2%%[!0]*}"}
                    ;;
            esac
            shift 2
            ;;
        --) shift; break ;;
        -*) fail "Неизвестная опция: $1" ;;
        *) break ;;
    esac
done

(( $# == 1 )) || fail 'Использование: massexec.sh [--path каталог] [--mask маска] [--number число] команда'
[[ -d $directory ]] || fail "Каталог не найден: $directory"
[[ -n $mask ]] || fail 'Маска должна быть непустой.'
IFS= read -r -d '' directory < <(realpath -ez -- "$directory") || exit 1

worker=$1
if [[ $worker != */* ]]; then
    worker=$(type -P -- "$worker") || fail "Команда не найдена: $1"
fi
[[ -f $worker && -x $worker ]] || fail "Команда не является исполняемым файлом: $1"
if [[ -z $number ]]; then number=$(nproc) || exit 1; fi

shopt -s nullglob dotglob
entries=("${directory%/}"/*)
entry_count=${#entries[@]}
if (( entry_count == 0 )); then exit 0; fi
# Значение длиннее числа записей заведомо не ограничивает параллелизм.
if (( ${#number} > ${#entry_count} )); then number=$entry_count; fi

declare -A pending=()
status=0

reap_worker() {
    local finished pid
    if wait -n -p finished "${!pending[@]}" 2>/dev/null; then
        unset 'pending[$finished]'
    elif [[ -n ${finished-} ]]; then
        unset 'pending[$finished]'
        status=1
    else
        # Быстрые процессы могли завершиться до вызова wait -n.
        for pid in "${!pending[@]}"; do
            wait "$pid" || status=1
            unset 'pending[$pid]'
        done
    fi
}

for file in "${entries[@]}"; do
    [[ -f $file && ! -L $file && ${file##*/} == $mask ]] || continue
    if (( ${#pending[@]} >= number )); then reap_worker; fi
    "$worker" "$file" &
    pending[$!]=1
done
for pid in "${!pending[@]}"; do
    wait "$pid" || status=1
done
exit "$status"
