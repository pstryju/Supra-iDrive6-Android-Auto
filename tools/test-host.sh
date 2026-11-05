#!/bin/sh
# Run in a writable copy of milestone-7 with Linux C++11 and OpenSSL development files.
set -eu
# Use the upstream test manifest, including the develop regression tests.
# Parser tests must not discard queued UDP datagrams during peer learning.
export NBT_TOUCH_CONNECT=0
exec make -C tests check "$@"
