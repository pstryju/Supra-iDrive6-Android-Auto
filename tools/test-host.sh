#!/bin/sh
# Run in a writable copy of milestone-7 with Linux C++11 and OpenSSL development files.
set -eu
# Use the upstream test manifest, including the develop regression tests.
exec make -C tests check "$@"
