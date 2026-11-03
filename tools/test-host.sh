#!/bin/sh
# Run in a writable copy of milestone-7 with Linux C++11 and OpenSSL development files.
set -eu
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT HUP INT TERM
cxx=${CXX:-g++}
build_run() {
    name=$1
    shift
    "$cxx" -std=gnu++11 -Wall -Wextra -Iinclude -Isrc "tests/$name.cpp" "$@" -pthread -o "$out/$name"
    "$out/$name"
}
build_run test_env
build_run test_pending_request
build_run test_session_owner
build_run test_usb_log
build_run test_usb_accessory src/usb_accessory.cpp src/usb_direct.cpp
build_run test_ccs_independent
build_run test_ccs_decoder
build_run test_ccs_push
build_run test_bcl_detect src/wireless_setup.cpp
build_run test_wpp src/wireless_setup.cpp
build_run test_car_config src/sdr_builder.cpp
build_run test_sdr src/sdr_builder.cpp
build_run test_sdr_drop src/sdr_builder.cpp
build_run test_audio_mixer src/audio_mixer.cpp src/pcm_utils.cpp
build_run test_audio_route src/audio_route.cpp
build_run test_neutral_resume
build_run test_kombi_nav_msg
build_run test_kombi_graph
build_run test_kombi_nav src/kombi_nav.cpp src/kombi_client.cpp
build_run test_lm_layer
build_run test_touch_frame
# These are parser/forwarder tests, not peer-learning tests. Linux UDP connect()
# can discard queued datagrams during initial peer learning, making the first
# split frame timing-dependent. Exercise datagram assembly without that switch.
NBT_TOUCH_CONNECT=0 build_run test_touch src/touch_probe.cpp
NBT_TOUCH_CONNECT=0 TOUCH_SPLIT=1 "$out/test_touch"
"$cxx" -std=gnu++11 -Iinclude -Isrc tests/test_session_fragments.cpp \
    src/aa_session.cpp src/aa_cryptor.cpp src/sdr_builder.cpp src/crash_handler.cpp \
    -pthread -lssl -lcrypto -o "$out/test_session_fragments"
"$out/test_session_fragments"
"$cxx" -std=gnu++11 -Iinclude -Isrc tests/test_session_lifecycle.cpp \
    src/aa_session.cpp src/aa_cryptor.cpp src/sdr_builder.cpp src/crash_handler.cpp \
    -pthread -lssl -lcrypto -o "$out/test_session_lifecycle"
for touch in 0 1; do
    if ! NBT_TOUCH_FWD=$touch "$out/test_session_lifecycle" > "$out/session.log" 2>&1; then
        cat "$out/session.log"
        exit 1
    fi
    printf 'NBT_TOUCH_FWD=%s: ' "$touch"
    tail -n 2 "$out/session.log"
done
