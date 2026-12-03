// MinisDiagnostics.h — drop-in diagnostic module for tweaks built by Minis/GitHub.
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface MinisDiagnostics : NSObject
+ (NSString *)collectReportForTweak:(NSString *)tweakName version:(NSString *)version;
+ (NSURL *)writeReportToDisk:(NSString *)report tweakName:(NSString *)tweakName;
+ (void)log:(NSString *)format, ... NS_FORMAT_FUNCTION(1,2);
@end

NS_ASSUME_NONNULL_END
