// Minis dual-architecture smoke test tweak.
// Intentionally performs no hooks and makes no runtime changes.
#import <Foundation/Foundation.h>

__attribute__((constructor)) static void MinisDualArchSmokeInit(void) {
    @autoreleasepool {
        NSLog(@"[MinisDualArchSmoke] loaded");
    }
}
