// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Required Notice: Copyright (c) 2026 nanaisu - NBT-AAD
#include "nbt_env.hpp"
#include "audio/config.hpp"
#include <assert.h>
#include <stdio.h>

int main() {
    unsetenv("NBT_AUDIO_MODE");
    const char* names[] = { "NBT_WIRELESS", "NBT_KNOB", "NBT_AUDIO_BT" };
    const char* off[] = { "0", "off", "no", "false" };
    const char* on[] = { "1", "on", "yes", "true" };
    const char* fallback[] = { "", "invalid", "10", "OFF" };
    assert(nbt::envFlag(NULL) == -1);
    for (size_t i = 0; i < sizeof(names) / sizeof(names[0]); ++i) {
        unsetenv(names[i]);
        assert(nbt::envFlag(names[i]) == -1);
        for (size_t j = 0; j < sizeof(off) / sizeof(off[0]); ++j) {
            setenv(names[i], off[j], 1);
            assert(nbt::envFlag(names[i]) == 0);
        }
        for (size_t j = 0; j < sizeof(on) / sizeof(on[0]); ++j) {
            setenv(names[i], on[j], 1);
            assert(nbt::envFlag(names[i]) == 1);
        }
        for (size_t j = 0; j < sizeof(fallback) / sizeof(fallback[0]); ++j) {
            setenv(names[i], fallback[j], 1);
            assert(nbt::envFlag(names[i]) == -1);
        }
        setenv(names[i], "false", 1);
        assert(!nbt::wirelessEnabled() || i != 0);
        assert(!nbt::knobEnabled() || i != 1);
        assert(!nbt::btAudioEnabled() || i != 2);
        unsetenv(names[i]);
    }
    assert(nbt::wirelessEnabled() && nbt::knobEnabled());
    assert(nbt::audioMode() == nbt::AUDIO_MODE_BT);
    setenv("NBT_AUDIO_BT", "yes", 1);
    assert(nbt::btAudioEnabled());
    setenv("NBT_AUDIO_MODE", "browser", 1);
    assert(nbt::browserAudioEnabled()); // explicit mode wins over the legacy flag
    setenv("NBT_AUDIO_MODE", "a2i", 1);
    assert(nbt::audioMode() == nbt::AUDIO_MODE_A2I);
    setenv("NBT_AUDIO_MODE", "bt", 1);
    assert(nbt::btAudioEnabled());
    unsetenv("NBT_AUDIO_MODE");
    setenv("NBT_AUDIO_BT", "off", 1);
    assert(nbt::audioMode() == nbt::AUDIO_MODE_A2I);
    unsetenv("NBT_AUDIO_BT");
    puts("test_env OK");
}
