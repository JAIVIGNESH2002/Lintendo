#!/bin/sh
set -eu
token="${1:?report token required}"
case "$token" in *[!a-zA-Z0-9-]*) exit 2 ;; esac
printf 'report:%s\n' "$token" > "/reports/$token.txt"
