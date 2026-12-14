#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface LumoraEngineBridge : NSObject

+ (NSString *)engineVersion;

/// Parses a .cube 3D LUT via the shared C++17 engine.
/// Returns @{ @"size": @(n), @"data": NSData (rgba8 bytes) } or nil if invalid.
+ (nullable NSDictionary<NSString *, id> *)parseCubeLutRgba8:(NSString *)cubeText;

/// Processes an RGBA8 buffer through the shared C++17 IQ pipeline.
+ (nullable NSData *)processRgba8:(NSData *)srcRgba
                            width:(NSInteger)width
                           height:(NSInteger)height
                           params:(NSDictionary<NSString *, NSNumber *> *)params
                         cubeText:(nullable NSString *)cubeText;

/// Computes a normalized [0..1] luma histogram from an RGBA8 buffer.
+ (NSArray<NSNumber *> *)computeLumaHistogramRgba8:(NSData *)rgba
                                            width:(NSInteger)width
                                           height:(NSInteger)height
                                          numBins:(NSInteger)numBins;

@end

NS_ASSUME_NONNULL_END
