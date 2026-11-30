// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Required Notice: Copyright (c) 2026 nanaisu - NBT-AAD (https://github.com/Sq00ky/Supra-iDrive6-Android-Auto)
// Host check (#364): the default control-port probe must never wait; nothing listens on 52790 here.
// Not in `make check`: it #includes the plugin source, whose bmw:: framework symbols stay unresolved. From milestone-7:
//   macOS: clang++ -std=gnu++98 -w tests/test_probe_noblock.cpp -o /tmp/probe -Wl,-undefined,dynamic_lookup && /tmp/probe
//   Linux: g++ -std=gnu++98 -w tests/test_probe_noblock.cpp -o /tmp/probe -Wl,--unresolved-symbols=ignore-all && /tmp/probe
// The previous controlPortBusy() fails the first assert (it waited 200 ms).
#include <string>
#include "../rhmiapp/nbt_aad_app.cpp"
#include <assert.h>
#include <stdio.h>
int main() {
    // Only a complete pong from the daemon endpoint counts. Keep this in a
    // separate socket so the non-blocking/cached probe below still starts cold.
    int rx = socket(AF_INET, SOCK_DGRAM, 0);
    int daemon = socket(AF_INET, SOCK_DGRAM, 0);
    int other = socket(AF_INET, SOCK_DGRAM, 0);
    assert(rx >= 0 && daemon >= 0 && other >= 0);
    assert(fcntl(rx, F_SETFL, fcntl(rx, F_GETFL) | O_NONBLOCK) == 0);
    struct sockaddr_in target;
    memset(&target, 0, sizeof(target));
    target.sin_family = AF_INET;
    target.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    assert(bind(rx, (struct sockaddr*)&target, sizeof(target)) == 0);
    socklen_t len = sizeof(target);
    assert(getsockname(rx, (struct sockaddr*)&target, &len) == 0);
    struct sockaddr_in source = target;
    source.sin_port = htons(kDaemonCtlPort);
    assert(bind(daemon, (struct sockaddr*)&source, sizeof(source)) == 0);
    const char* packets[] = { "pong", "pong-extra", "pon", "nope", "pong" };
    for (unsigned i = 0; i < sizeof(packets) / sizeof(packets[0]); ++i) {
        size_t size = strlen(packets[i]);
        int sender = i == 0 ? other : daemon;
        assert(sendto(sender, packets[i], size, 0, (struct sockaddr*)&target, sizeof(target)) == (ssize_t)size);
        fd_set ready;
        FD_ZERO(&ready);
        FD_SET(rx, &ready);
        struct timeval tv = { 1, 0 };
        assert(select(rx + 1, &ready, NULL, NULL, &tv) == 1);
        assert(drainControlPongs(rx) == (i == 4));
        assert(!drainControlPongs(rx));
    }
    close(rx);
    close(daemon);
    close(other);
    for (int i = 0; i < 5; ++i) {
        uint32_t t0 = nowMs();
        bool busy = controlPortBusy();
        uint32_t dt = nowMs() - t0;
        assert(!busy && dt < 20);
        t0 = nowMs();
        DaemonState d = readDaemonState();               // no state file on the host: the probe path
        dt = nowMs() - t0;
        assert(d.pid == 0 && dt < 20);
    }
    uint32_t t0 = nowMs();
    assert(!controlPortBusy(true));                      // driver-action path still waits for an answer
    assert(nowMs() - t0 >= 150);
    puts("probe ok");
    return 0;
}
