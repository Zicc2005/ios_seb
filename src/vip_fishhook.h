// Minimal Mach-O lazy/non-lazy symbol rebinding for iOS arm64 (fishhook-compatible).
#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

struct vip_rebinding {
    const char *name;
    void *replacement;
    void **replaced;
};

int vip_rebind_symbols(struct vip_rebinding rebindings[], size_t rebindings_nel);

#ifdef __cplusplus
}
#endif
