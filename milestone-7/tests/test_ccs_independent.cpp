// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Required Notice: Copyright (c) 2026 nanaisu - NBT-AAD
#include "car/ccs_decoder.hpp"
#include <assert.h>
#include <stdio.h>

int main() {
    nbt::car::CcsDecoder dec;
    nbt::car::CcsEvent out[16];
    unsigned char older[] = { 1, 0, 0, 1, 0, 0, 1 };
    unsigned char newer[] = { 1, 0, 0, 0, 0, 0, 0 };
    assert(dec.feed(0xe5, 1, 0xc20, 0xc, older, sizeof(older), out, 16) == 1);
    assert(out[0].down == 1);
    assert(dec.feed(0xe5, 3, 0xc47, 0xc, newer, sizeof(newer), out, 16) == 1);
    assert(out[0].down == 1);
    older[3] = 0;
    assert(dec.feed(0xe5, 1, 0xc20, 0xc, older, sizeof(older), out, 16) == 1);
    assert(out[0].down == 0);
    // The old controller release must not swallow the new controller's release.
    newer[0] = 0;
    assert(dec.feed(0xe5, 3, 0xc4f, 0xc, newer, sizeof(newer), out, 16) == 1);
    assert(out[0].down == 0);
    assert(dec.feed(0xe5, 3, 0xc47, 0xc, newer, sizeof(newer), out, 16) == 0);
    puts("test_ccs_independent OK");
}
