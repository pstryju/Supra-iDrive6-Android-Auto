// SPDX-License-Identifier: PolyForm-Noncommercial-1.0.0
// Required Notice: Copyright (c) 2026 nanaisu - NBT-AAD
#ifndef NBT_PENDING_REQUEST_HPP
#define NBT_PENDING_REQUEST_HPP
#include <pthread.h>
namespace nbt {
// Desired state, not a stream of actions: open/close and projected/native must
// converge to the latest request without replaying stale states on later ticks.
class PendingRequest {
public:
    PendingRequest() : value_(0) { pthread_mutex_init(&mutex_, NULL); }
    ~PendingRequest() { pthread_mutex_destroy(&mutex_); }
    void post(int value) {
        pthread_mutex_lock(&mutex_);
        value_ = value;
        pthread_mutex_unlock(&mutex_);
    }
    int take() {
        pthread_mutex_lock(&mutex_);
        int value = value_;
        value_ = 0;
        pthread_mutex_unlock(&mutex_);
        return value;
    }
    void clear() { post(0); }
private:
    PendingRequest(const PendingRequest&);
    PendingRequest& operator=(const PendingRequest&);
    pthread_mutex_t mutex_;
    int value_;
};
}
#endif
