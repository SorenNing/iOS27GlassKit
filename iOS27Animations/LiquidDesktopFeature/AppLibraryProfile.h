#pragma once

// Compile only into diagnostic builds. No timers, disk I/O or Metal callbacks.
#ifdef I27LD_PROFILE_APP_LIBRARY
#include <os/log.h>
#include <os/signpost.h>

static inline os_log_t I27LDProfileLog() {
    static os_log_t const log = os_log_create("com.ning.ios2627anims.desktop", "AppLibraryPerformance");
    return log;
}

// The name must remain a string literal for Apple's signpost macros. C++ scope
// cleanup emits the matching end event on all returns, including early exits.
#define I27LD_PROFILE_SCOPE_AT(id, name, condition)                                      \
    struct I27LDProfileScope##id final {                                                \
        os_log_t log;                                                                    \
        os_signpost_id_t token = OS_SIGNPOST_ID_NULL;                                     \
        explicit I27LDProfileScope##id(bool enabled) : log(enabled ? I27LDProfileLog() : nullptr) { \
            if (log && os_signpost_enabled(log)) {                                       \
                token = os_signpost_id_generate(log);                                    \
                if (token != OS_SIGNPOST_ID_NULL && token != OS_SIGNPOST_ID_INVALID)      \
                    os_signpost_interval_begin(log, token, name);                        \
            }                                                                           \
        }                                                                               \
        ~I27LDProfileScope##id() {                                                       \
            if (token != OS_SIGNPOST_ID_NULL && token != OS_SIGNPOST_ID_INVALID)          \
                os_signpost_interval_end(log, token, name);                              \
        }                                                                               \
    } i27ldProfileScope##id(condition)
#define I27LD_PROFILE_SCOPE_EXPAND(id, name, condition) I27LD_PROFILE_SCOPE_AT(id, name, condition)
#define I27LD_PROFILE_SCOPE(name, condition) I27LD_PROFILE_SCOPE_EXPAND(__LINE__, name, condition)
#else
#define I27LD_PROFILE_SCOPE(name, condition) ((void)0)
#endif
