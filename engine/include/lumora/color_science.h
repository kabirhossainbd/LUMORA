#pragma once

#include <array>

namespace lumora {

enum class ColorSpace {
  LinearSrgb = 0,
  Srgb = 1,
  DisplayP3 = 2,
  Rec709 = 3,
};

struct RgbColor {
  float r = 0.0f;
  float g = 0.0f;
  float b = 0.0f;
};

/// Applies IEC 61966-2-1 sRGB EOTF (sRGB -> Linear).
float SrgbToLinearChannel(float value);

/// Applies IEC 61966-2-1 sRGB OETF (Linear -> sRGB).
float LinearToSrgbChannel(float value);

/// Converts an RGB triplet from sRGB to Linear sRGB.
RgbColor SrgbToLinear(const RgbColor& color);

/// Converts an RGB triplet from Linear sRGB to sRGB.
RgbColor LinearToSrgb(const RgbColor& color);

/// Applies exposure compensation in stops (EV) in linear light.
RgbColor ApplyExposureEv(const RgbColor& linear_color, float ev_stops);

/// Applies a 3x3 row-major color matrix to an RGB triplet.
RgbColor ApplyColorMatrix3x3(const RgbColor& color, const std::array<float, 9>& matrix);

/// Computes approximate linear RGB white-balance multipliers from Kelvin temperature [2000..12000] and tint [-1..1].
RgbColor ComputeWhiteBalanceGains(float kelvin, float tint);

}  // namespace lumora
