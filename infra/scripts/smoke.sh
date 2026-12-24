#!/bin/bash
set -euo pipefail
origin=$1
mode=$2
[[ $origin =~ ^https://[a-z0-9.-]+$ ]]
[[ $mode == staging || $mode == public ]]
check() {
    local path=$1 expected=$2 actual
    shift 2
    actual=$(curl --silent --show-error --max-time 15 --output /dev/null --write-out '%{http_code}' "$@" "$origin$path")
    printf '%s %s\n' "$path" "$actual"
    [[ $actual == "$expected" ]]
}
for i in {1..12}; do
    if check /api/v1/ready 200; then break; fi
    if (( i == 12 )); then exit 1; fi
    sleep 5
done
check /api/v1/health 200
check /api/v1/system/version 401
check /api/v1/auth/refresh 403 -X POST -H 'Origin: https://untrusted.invalid'
if [[ $mode == public ]]; then
    check /api/v1/auth/refresh 401 -X POST -H "Origin: $origin"
    check / 200
    check /auth/login 200
    html=$(curl --fail --silent --max-time 15 "$origin/auth/login")
    [[ $html == *'<app-root'* ]]
    if [[ -f web/release.txt ]]; then
        actual=$(curl --fail --silent --max-time 15 "$origin/release.txt")
        [[ $actual == "$(cat web/release.txt)" ]]
    fi
fi
