#!/bin/sh
set -eu
root=$(cd "$(dirname "$0")/../.." && pwd)
exec "$root/tests/fixture/build" "$@"
