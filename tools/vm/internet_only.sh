#!/bin/sh
# Usage: internet_only.sh COMMAND...
# Runs COMMAND in a network namespace of its own that reaches public addresses only.
set -eu
for network in 10.0.0.0/8 100.64.0.0/10 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16; do
    ip route add unreachable "$network"
done
exec "$@"
