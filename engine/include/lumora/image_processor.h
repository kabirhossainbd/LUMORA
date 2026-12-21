#pragma once

#include <cstdint>
#include <vector>

#include "lumora/color_science.h"
#include "lumora/cube_lut.h"

namespace lumora {

struct ImageProcessParams {
  float exposure_ev = 0.0f;       // [-4.0, +4.0] stops
  float contrast = 0.0f;          // [-1.0, +1.0]
  float highlights = 0.0f;        // [-1.0, +1.0] (negative recovers highlights)
  float shadows = 0.0f;           // [-1.0, +1.0] (positive lifts shadows)
  float wb_kelvin = 5500.0f;      // [2000, 12000]
  float wb_tint = 0.0f;           // [-1.0, +1.0]
  float skin_protect = 0.5f;      // [0.0, 1.0]
  float denoise_strength = 0.0f;  // [0.0, 1.0]
  float sharpen_amount = 0.0f;    // [0.0, 1.0]
  float lut_intensity = 0.0f;     // [0.0, 1.0]
  const CubeLut3D* lut = nullptr;
};

/// Evaluates tone curve, highlight/shadow recovery, and contrast in linear/display space.
RgbColor ApplyToneAndRecovery(const RgbColor& linear_color,
                              const ImageProcessParams& params);

/// Computes a smooth skin-tone mask weight [0..1] in sRGB space to protect
/// natural skin hues from excessive saturation/LUT shifts.
float ComputeSkinToneWeight(const RgbColor& srgb_color);

/// Processes an interleaved RGBA8 image buffer in-place or into dst_rgba.
/// Preserves alpha channel.
bool ProcessRgba8Image(const uint8_t* src_rgba, uint8_t* dst_rgba, int width,
                       int height, const ImageProcessParams& params);

/// Computes a normalized [0..1] luma histogram with `num_bins` bins from an RGBA8 buffer.
bool ComputeLumaHistogramRgba8(const uint8_t* src_rgba, int width, int height,
                               int num_bins, float* out_bins);

/// Fuses multiple RGBA8 burst frames (temporal Night denoise or HDR exposure fusion).
bool FuseBurstRgba8(const uint8_t* const* frames, int num_frames,
                    uint8_t* dst_rgba, int width, int height, bool hdr_mode);

}  // namespace lumora
