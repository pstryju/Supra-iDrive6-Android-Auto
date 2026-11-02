// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Required Notice: Copyright (c) 2026 nanaisu - NBT-AAD
#include "aa_session.hpp"
#include <assert.h>
#include <signal.h>
#include <stdio.h>
#include <unistd.h>
#include <sys/socket.h>
static volatile int received = 0;
static void navigation(uint16_t id, const uint8_t* body, size_t n, void*) {
    assert(id == 0x8006 && n == 2 && body[0] == 8 && body[1] == 1);
    __sync_fetch_and_add(&received, 1);
}
static void frame(int fd, unsigned flags, const unsigned char* data, size_t n) {
    unsigned char buf[32] = { 10, (unsigned char)flags, 0, (unsigned char)n };
    size_t off = 4;
    if (flags == 1) { buf[4] = buf[5] = buf[6] = 0; buf[7] = 4; off = 8; }
    for (size_t i = 0; i < n; ++i) buf[off + i] = data[i];
    assert(write(fd, buf, off + n) == (ssize_t)(off + n));
}
static void waitCount(int expected) {
    for (int i = 0; i < 200 && __sync_fetch_and_add(&received, 0) < expected; ++i) usleep(5000);
    assert(__sync_fetch_and_add(&received, 0) == expected);
}
int main() {
    signal(SIGPIPE, SIG_IGN);
    int sv[2]; assert(socketpair(AF_UNIX, SOCK_STREAM, 0, sv) == 0);
    nbt::AASession s;
    s.setNavStatusCallback(navigation);
    assert(s.start(sv[0]));
    unsigned char version[12];
    size_t got = 0;
    while (got < sizeof(version)) {
        ssize_t n = read(sv[1], version + got, sizeof(version) - got);
        assert(n > 0); got += n;
    }
    const unsigned char head[] = { 0x80, 6 }, tail[] = { 8, 1 }, whole[] = { 0x80, 6, 8, 1 };
    // Orphan MIDDLE must not manufacture a FIRST. BULK acts as a processing barrier.
    frame(sv[1], 0, head, 2); frame(sv[1], 2, tail, 2);
    frame(sv[1], 3, whole, 4); waitCount(1);
    // A real FIRST/LAST still delivers the complete message once.
    frame(sv[1], 1, head, 2); frame(sv[1], 2, tail, 2); waitCount(2);
    // An unfragmented replacement discards an unfinished message on that channel.
    frame(sv[1], 1, head, 2); frame(sv[1], 3, whole, 4);
    frame(sv[1], 2, tail, 2); frame(sv[1], 3, whole, 4); waitCount(4);
    s.stop(); close(sv[1]);
    assert(__sync_fetch_and_add(&received, 0) == 4);
    puts("test_session_fragments OK");
}
