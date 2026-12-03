// MinisDiagnostics.m — MIT. Diagnostic collector for Minis-built tweaks.
// Redaction is deliberate: NEVER include UDIDs, tokens, phone numbers or raw
// user content. The report is designed to be pasted into a model chat.

#import "MinisDiagnostics.h"
#import <UIKit/UIDevice.h>
#import <mach-o/arch.h>
#import <mach-o/fat.h>
#import <mach-o/loader.h>
#import <sys/sysctl.h>

static NSMutableArray<NSString *> *sLines = nil;
static NSLock *sLock = nil;

@implementation MinisDiagnostics

+ (void)initialize {
    if (self == [MinisDiagnostics class]) {
        sLines = [NSMutableArray array];
        sLock = [NSLock new];
    }
}

+ (void)log:(NSString *)format, ... {
    va_list args;
    va_start(args, format);
    NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSDateFormatter *fmt = [NSDateFormatter new];
    fmt.dateFormat = @"HH:mm:ss";
    NSString *stamped = [NSString stringWithFormat:@"[%@] %@", [fmt stringFromDate:[NSDate date]], line];
    [sLock lock];
    [sLines addObject:stamped];
    if (sLines.count > 200) [sLines removeObjectsInRange:NSMakeRange(0, sLines.count - 200)];
    [sLock unlock];
}

+ (NSString *)bootstrapName {
    NSString *executable = [[NSBundle mainBundle] executablePath] ?: @"";
    if ([executable containsString:@".jbroot-"] || [[NSFileManager defaultManager] fileExistsAtPath:@"/.jbroot"]) {
        return @"roothide";
    }
    if ([[NSFileManager defaultManager] fileExistsAtPath:@"/var/jb"]) return @"rootless";
    return @"unknown";
}

+ (NSString *)architecturesOf:(NSString *)path {
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data || data.length < 8) return @"missing";
    const uint8_t *bytes = data.bytes;
    uint32_t magic = CFSwapInt32LittleToHost(*(const uint32_t *)bytes);
    if (magic == FAT_MAGIC || magic == FAT_CIGAM) {
        const struct fat_header *fh = (const struct fat_header *)bytes;
        uint32_t n = CFSwapInt32BigToHost(fh->nfat_arch);
        NSMutableArray *archs = [NSMutableArray array];
        const struct fat_arch *a = (const struct fat_arch *)(bytes + sizeof(struct fat_header));
        for (uint32_t i = 0; i < n && i < 8; i++, a++) {
            cpu_type_t cpu = CFSwapInt32BigToHost(a->cputype);
            cpu_subtype_t sub = CFSwapInt32BigToHost(a->cpusubtype);
            NSString *name = (cpu == CPU_TYPE_ARM64)
                ? ((sub & CPU_SUBTYPE_MASK) == CPU_SUBTYPE_ARM64E ? @"arm64e" : @"arm64")
                : [NSString stringWithFormat:@"cpu_%d", cpu];
            [archs addObject:name];
        }
        return [archs componentsJoinedByString:@", "];
    }
    if (magic == MH_MAGIC_64 || magic == MH_CIGAM_64) {
        const struct mach_header_64 *mh = (const struct mach_header_64 *)bytes;
        cpu_subtype_t sub = CFSwapInt32LittleToHost(mh->cpusubtype);
        return ((sub & CPU_SUBTYPE_MASK) == CPU_SUBTYPE_ARM64E) ? @"arm64e (thin)" : @"arm64 (thin)";
    }
    return @"unknown";
}

+ (NSString *)collectReportForTweak:(NSString *)tweakName version:(NSString *)version {
    UIDevice *dev = [UIDevice currentDevice];
    // NOTE: adjust these two paths if you install the dylib/bundle to different locations.
    // roothide remaps /Library and /var/jb transparently, so these absolute paths work.
    NSString *dylib = [NSString stringWithFormat:@"/var/jb/usr/lib/TweakInject/%@.dylib", tweakName];
    NSString *pane = [NSString stringWithFormat:@"/Library/PreferenceBundles/%@Prefs.bundle/%@Prefs", tweakName, tweakName];

    NSMutableString *r = [NSMutableString string];
    [r appendFormat:@"=== Minis tweak diagnostics ===\n"];
    [r appendFormat:@"tweak: %@ %@\n", tweakName, version];
    [r appendFormat:@"device: %@ / iOS %@\n", [dev model], [dev systemVersion]];
    [r appendFormat:@"bootstrap: %@\n", [self bootstrapName]];
    [r appendFormat:@"dylib slices: %@\n", [self architecturesOf:dylib]];
    [r appendFormat:@"pane slices: %@\n", [self architecturesOf:pane]];
    [r appendFormat:@"pane exists: %@\n", [[NSFileManager defaultManager] fileExistsAtPath:pane] ? @"yes" : @"no"];
    [r appendFormat:@"note: A12+ Settings needs arm64e pane slice\n\n"];
    [r appendFormat:@"--- last log lines ---\n"];
    [sLock lock];
    NSArray *snapshot = [sLines copy];
    [sLock unlock];
    if (snapshot.count == 0) {
        [r appendString:@"(no log lines yet)\n"];
    } else {
        for (NSString *line in snapshot) [r appendFormat:@"%@\n", line];
    }
    [r appendFormat:@"\n--- end ---\n"];
    return r;
}

+ (NSURL *)writeReportToDisk:(NSString *)report tweakName:(NSString *)tweakName {
    NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:@"MinisDiagnostics"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSString *name = [NSString stringWithFormat:@"%@-diagnostics.txt", tweakName];
    NSURL *url = [NSURL fileURLWithPath:[dir stringByAppendingPathComponent:name]];
    [report writeToURL:url atomically:YES encoding:NSUTF8StringEncoding error:nil];
    return url;
}

@end
