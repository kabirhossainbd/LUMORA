#include "lumora/color_science.h"

#include <algorithm>
#include <cmath>

namespace lumora {

float SrgbToLinearChannel(float value) {
  if (value <= 0.04045f) {
    return value / 12.92f;
  }
  return std::pow((value + 0.055f) / 1.055f, 2.4f);
}

float LinearToSrgbChannel(float value) {
  const float clamped = std::max(0.0f, value);
  if (clamped <= 0.0031308f) {
    return clamped * 12.92f;
  }
  return 1.055f * std::pow(clamped, 1.0f / 2.4f) - 0.055f;
}

RgbColor SrgbToLinear(const RgbColor& color) {
  return {
      SrgbToLinearChannel(color.r),
      SrgbToLinearChannel(color.g),
      SrgbToLinearChannel(color.b),
  };
}

RgbColor LinearToSrgb(const RgbColor& color) {
  return {
      LinearToSrgbChannel(color.r),
      LinearToSrgbChannel(color.g),
      LinearToSrgbChannel(color.b),
  };
}

RgbColor ApplyExposureEv(const RgbColor& linear_color, float ev_stops) {
  const float multiplier = std::pow(2.0f, ev_stops);
  return {
      linear_color.r * multiplier,
      linear_color.g * multiplier,
      linear_color.b * multiplier,
  };
}

RgbColor ApplyColorMatrix3x3(const RgbColor& color,
                             const std::array<float, 9>& matrix) {
  return {
      matrix[0] * color.r + matrix[1] * color.g + matrix[2] * color.b,
      matrix[3] * color.r + matrix[4] * color.g + matrix[5] * color.b,
      matrix[6] * color.r + matrix[7] * color.g + matrix[8] * color.b,
  };
}

RgbColor ComputeWhiteBalanceGains(float kelvin, float tint) {
  // Clamp to practical photographic range.
  const float k = std::clamp(kelvin, 2000.0f, 12000.0f) / 100.0f;
  const float t = std::clamp(tint, -1.0f, 1.0f);

  float r = 255.0f;
  float g = 255.0f;
  float b = 255.0f;

  // Tanner Helland approximation for Planckian locus RGB.
  if (k <= 66.0f) {
    r = 255.0f;
    g = 99.4708025861f * std::log(k) - 161.1195681661f;
    b = (k <= 19.0f) ? 0.0f : (138.5177312231f * std::log(k - 10.0f) - 305.0447927307f);
  } else {
    r = 329.698727446f * std::pow(k - 60.0f, -0.1332047592f);
    g = 288.1221695283f * std::pow(k - 60.0f, -0.0755148492f);
    b = 255.0f;
  }

  r = std::clamp(r / 255.0f, 0.05f, 1.0f);
  g = std::clamp(g / 255.0f, 0.05f, 1.0f);
  b = std::clamp(b / 255.0f, 0.05f, 1.0f);

  // Normalize relative to green and apply green-magenta tint shift.
  const float inv_r = g / r;
  const float inv_g = 1.0f + (t * 0.15f);
  const float inv_b = g / b;

  return {inv_r, inv_g, inv_b};
}

}  // namespace lumora
