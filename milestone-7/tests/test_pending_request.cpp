// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Required Notice: Copyright (c) 2026 nanaisu - NBT-AAD
#include "pending_request.hpp"
#include <assert.h>
#include <stdio.h>
static void* producer(void* p) {
    nbt::PendingRequest& r = *static_cast<nbt::PendingRequest*>(p);
    for (int i = 0; i < 10000; ++i) { r.post(1); r.post(2); }
    return NULL;
}
int main() {
    nbt::PendingRequest r;
    assert(r.take() == 0);
    r.post(1); r.post(2);
    assert(r.take() == 2); // no delayed open after a close
    assert(r.take() == 0);
    r.post(1); r.clear();
    assert(r.take() == 0); // a previous session must not request focus
    pthread_t t;
    assert(pthread_create(&t, NULL, producer, &r) == 0);
    for (int i = 0; i < 10000; ++i) {
        int v = r.take();
        assert(v >= 0 && v <= 2);
    }
    assert(pthread_join(t, NULL) == 0);
    r.post(2);
    assert(r.take() == 2);
    assert(r.take() == 0);
    puts("test_pending_request OK");
}
