#import "LumoraEngineBridge.h"
#include "lumora/lumora_c_api.h"
#include <math.h>
#include <stdint.h>
#include <vector>

@implementation LumoraEngineBridge

+ (NSString *)engineVersion {
  const char *ver = lumora_engine_version();
  return ver ? [NSString stringWithUTF8String:ver] : @"unknown";
}

+ (nullable NSDictionary<NSString *, id> *)parseCubeLutRgba8:(NSString *)cubeText {
  const char *utf = [cubeText UTF8String];
  if (!utf) return nil;

  int lutSize = 0;
  float *rgbaFloat = NULL;
  if (!lumora_parse_cube_lut_rgba(utf, &lutSize, &rgbaFloat) || !rgbaFloat || lutSize < 2) {
    lumora_free_lut_buffer(rgbaFloat);
    return nil;
  }

  const size_t totalBytes = (size_t)lutSize * (size_t)lutSize * (size_t)lutSize * 4;
  NSMutableData *data = [NSMutableData dataWithLength:totalBytes];
  uint8_t *dst = (uint8_t *)data.mutableBytes;

  for (size_t i = 0; i < totalBytes; ++i) {
    float v = rgbaFloat[i];
    if (v < 0.0f) v = 0.0f;
    if (v > 1.0f) v = 1.0f;
    dst[i] = (uint8_t)lroundf(v * 255.0f);
  }

  lumora_free_lut_buffer(rgbaFloat);
  return @{
    @"size": @(lutSize),
    @"data": data,
  };
}

+ (nullable NSData *)processRgba8:(NSData *)srcRgba
                            width:(NSInteger)width
                           height:(NSInteger)height
                           params:(NSDictionary<NSString *, NSNumber *> *)params
                         cubeText:(nullable NSString *)cubeText {
  const size_t expected = (size_t)width * (size_t)height * 4;
  if (srcRgba.length < expected || width <= 0 || height <= 0) {
    return nil;
  }

  auto getF = ^float(NSString *key, float def) {
    NSNumber *n = params[key];
    return n ? n.floatValue : def;
  };

  LumoraProcessParamsC cParams{
    getF(@"exposureEv", 0.0f),
    getF(@"contrast", 0.0f),
    getF(@"highlights", 0.0f),
    getF(@"shadows", 0.0f),
    getF(@"wbKelvin", 5500.0f),
    getF(@"wbTint", 0.0f),
    getF(@"skinProtect", 0.5f),
    getF(@"denoiseStrength", 0.0f),
    getF(@"sharpenAmount", 0.0f),
    getF(@"lutIntensity", 0.0f),
  };

  NSMutableData *dst = [NSMutableData dataWithLength:expected];
  const char *cubeUtf = cubeText ? [cubeText UTF8String] : NULL;

  const int ok = lumora_process_rgba8(
    (const uint8_t *)srcRgba.bytes,
    (uint8_t *)dst.mutableBytes,
    (int)width,
    (int)height,
    &cParams,
    cubeUtf
  );
  return ok == 1 ? dst : nil;
}

+ (NSArray<NSNumber *> *)computeLumaHistogramRgba8:(NSData *)rgba
                                            width:(NSInteger)width
                                           height:(NSInteger)height
                                          numBins:(NSInteger)numBins {
  if (numBins <= 0 || width <= 0 || height <= 0) return @[];
  std::vector<float> bins((size_t)numBins, 0.0f);
  const int ok = lumora_compute_luma_histogram_rgba8(
    (const uint8_t *)rgba.bytes,
    (int)width,
    (int)height,
    (int)numBins,
    bins.data()
  );
  if (ok != 1) return @[];
  NSMutableArray<NSNumber *> *out = [NSMutableArray arrayWithCapacity:(NSUInteger)numBins];
  for (NSInteger i = 0; i < numBins; ++i) {
    [out addObject:@(bins[(size_t)i])];
  }
  return out;
}

@end
