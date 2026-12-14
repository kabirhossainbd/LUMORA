#include "lumora/image_processor.h"

#include <algorithm>
#include <cmath>
#include <vector>

namespace lumora {
namespace {

float Clamp01(float v) { return std::clamp(v, 0.0f, 1.0f); }

float Luminance(const RgbColor& c) {
  return 0.2126f * c.r + 0.7152f * c.g + 0.0722f * c.b;
}

float SmoothStep(float edge0, float edge1, float x) {
  const float t = Clamp01((x - edge0) / (edge1 - edge0));
  return t * t * (3.0f - 2.0f * t);
}

void ApplyBilateralDenoise3x3(const std::vector<float>& src,
                               std::vector<float>& dst, int width, int height,
                               float strength) {
  const float sigma_r = 0.04f + strength * 0.16f;
  const float inv_two_sigma_r2 = 1.0f / (2.0f * sigma_r * sigma_r);
  dst.resize(src.size());

  for (int y = 0; y < height; ++y) {
    for (int x = 0; x < width; ++x) {
      const size_t center_idx = (static_cast<size_t>(y) * width + x) * 3;
      const float cr = src[center_idx + 0];
      const float cg = src[center_idx + 1];
      const float cb = src[center_idx + 2];

      float sum_r = 0.0f;
      float sum_g = 0.0f;
      float sum_b = 0.0f;
      float w_sum = 0.0f;

      for (int dy = -1; dy <= 1; ++dy) {
        const int ny = std::clamp(y + dy, 0, height - 1);
        for (int dx = -1; dx <= 1; ++dx) {
          const int nx = std::clamp(x + dx, 0, width - 1);
          const size_t n_idx = (static_cast<size_t>(ny) * width + nx) * 3;
          const float nr = src[n_idx + 0];
          const float ng = src[n_idx + 1];
          const float nb = src[n_idx + 2];

          const float dr = nr - cr;
          const float dg = ng - cg;
          const float db = nb - cb;
          const float dist2 = dr * dr + dg * dg + db * db;
          const float spatial_w = (dx == 0 && dy == 0) ? 1.0f : ((dx == 0 || dy == 0) ? 0.65f : 0.45f);
          const float w = spatial_w * std::exp(-dist2 * inv_two_sigma_r2);

          sum_r += nr * w;
          sum_g += ng * w;
          sum_b += nb * w;
          w_sum += w;
        }
      }

      const float inv_w = (w_sum > 1e-6f) ? (1.0f / w_sum) : 1.0f;
      dst[center_idx + 0] = cr + (sum_r * inv_w - cr) * strength;
      dst[center_idx + 1] = cg + (sum_g * inv_w - cg) * strength;
      dst[center_idx + 2] = cb + (sum_b * inv_w - cb) * strength;
    }
  }
}

void ApplyUnsharpMask3x3(const std::vector<float>& src, std::vector<float>& dst,
                          int width, int height, float amount) {
  dst.resize(src.size());
  const float gain = amount * 1.25f;

  for (int y = 0; y < height; ++y) {
    for (int x = 0; x < width; ++x) {
      const size_t idx = (static_cast<size_t>(y) * width + x) * 3;
      float blur_r = 0.0f;
      float blur_g = 0.0f;
      float blur_b = 0.0f;

      for (int dy = -1; dy <= 1; ++dy) {
        const int ny = std::clamp(y + dy, 0, height - 1);
        for (int dx = -1; dx <= 1; ++dx) {
          const int nx = std::clamp(x + dx, 0, width - 1);
          const size_t n_idx = (static_cast<size_t>(ny) * width + nx) * 3;
          blur_r += src[n_idx + 0];
          blur_g += src[n_idx + 1];
          blur_b += src[n_idx + 2];
        }
      }

      blur_r /= 9.0f;
      blur_g /= 9.0f;
      blur_b /= 9.0f;

      dst[idx + 0] = Clamp01(src[idx + 0] + (src[idx + 0] - blur_r) * gain);
      dst[idx + 1] = Clamp01(src[idx + 1] + (src[idx + 1] - blur_g) * gain);
      dst[idx + 2] = Clamp01(src[idx + 2] + (src[idx + 2] - blur_b) * gain);
    }
  }
}

}  // namespace

float ComputeSkinToneWeight(const RgbColor& srgb_color) {
  // Heuristic skin-tone locus in normalized sRGB: R > G > B with warm R-G separation.
  const float r = Clamp01(srgb_color.r);
  const float g = Clamp01(srgb_color.g);
  const float b = Clamp01(srgb_color.b);
  const float max_c = std::max({r, g, b});
  const float min_c = std::min({r, g, b});
  if (max_c < 0.15f || (max_c - min_c) < 0.04f) {
    return 0.0f;
  }
  const float rg_sep = SmoothStep(0.02f, 0.14f, r - g);
  const float gb_sep = SmoothStep(0.01f, 0.12f, g - b);
  const float not_over = 1.0f - SmoothStep(0.92f, 1.0f, max_c);
  return Clamp01(rg_sep * gb_sep * not_over);
}

RgbColor ApplyToneAndRecovery(const RgbColor& linear_color,
                              const ImageProcessParams& params) {
  RgbColor c = ApplyExposureEv(linear_color, params.exposure_ev);

  // Neutral daylight 5500K reference gains normalization.
  if (std::fabs(params.wb_kelvin - 5500.0f) > 50.0f ||
      std::fabs(params.wb_tint) > 0.01f) {
    const RgbColor ref = ComputeWhiteBalanceGains(5500.0f, 0.0f);
    const RgbColor target = ComputeWhiteBalanceGains(params.wb_kelvin, params.wb_tint);
    c.r *= target.r / std::max(ref.r, 1e-4f);
    c.g *= target.g / std::max(ref.g, 1e-4f);
    c.b *= target.b / std::max(ref.b, 1e-4f);
  }

  // Highlight & shadow recovery in linear luminance.
  const float lum = std::max(Luminance(c), 1e-5f);
  float target_lum = lum;

  if (std::fabs(params.shadows) > 1e-4f) {
    const float shadow_mask = 1.0f - SmoothStep(0.02f, 0.35f, lum);
    const float shadow_scale = std::pow(2.0f, params.shadows * 1.2f * shadow_mask);
    target_lum *= shadow_scale;
  }

  if (std::fabs(params.highlights) > 1e-4f) {
    const float high_mask = SmoothStep(0.35f, 1.2f, lum);
    const float high_scale = std::pow(2.0f, params.highlights * 1.2f * high_mask);
    target_lum *= high_scale;
  }

  // Soft shoulder highlight roll-off to preserve detail above 0.85 linear.
  if (target_lum > 0.85f) {
    const float over = target_lum - 0.85f;
    target_lum = 0.85f + over / (1.0f + over * 1.2f);
  }

  const float lum_ratio = target_lum / lum;
  c.r *= lum_ratio;
  c.g *= lum_ratio;
  c.b *= lum_ratio;

  // Convert to display sRGB for perceptual S-curve contrast.
  RgbColor srgb = LinearToSrgb(c);
  if (std::fabs(params.contrast) > 1e-4f) {
    const float k = 1.0f + params.contrast * 0.75f;
    auto curve = [k](float x) -> float {
      const float centered = x - 0.5f;
      return Clamp01(0.5f + centered * k);
    };
    srgb = {curve(srgb.r), curve(srgb.g), curve(srgb.b)};
  }

  return {Clamp01(srgb.r), Clamp01(srgb.g), Clamp01(srgb.b)};
}

bool ProcessRgba8Image(const uint8_t* src_rgba, uint8_t* dst_rgba, int width,
                       int height, const ImageProcessParams& params) {
  if (!src_rgba || !dst_rgba || width <= 0 || height <= 0) {
    return false;
  }
  const size_t pixel_count = static_cast<size_t>(width) * height;
  std::vector<float> work(pixel_count * 3);

  for (size_t i = 0; i < pixel_count; ++i) {
    const RgbColor in_srgb{
        src_rgba[i * 4 + 0] / 255.0f,
        src_rgba[i * 4 + 1] / 255.0f,
        src_rgba[i * 4 + 2] / 255.0f,
    };
    const RgbColor linear = SrgbToLinear(in_srgb);
    RgbColor graded = ApplyToneAndRecovery(linear, params);

    if (params.lut != nullptr && params.lut->IsValid() &&
        params.lut_intensity > 0.001f) {
      const RgbColor lut_out = EvaluateLutTetrahedral(*params.lut, graded);
      const float skin_w =
          ComputeSkinToneWeight(graded) * std::clamp(params.skin_protect, 0.0f, 1.0f);
      const float effective_mix =
          std::clamp(params.lut_intensity, 0.0f, 1.0f) * (1.0f - 0.65f * skin_w);
      graded.r = graded.r + (lut_out.r - graded.r) * effective_mix;
      graded.g = graded.g + (lut_out.g - graded.g) * effective_mix;
      graded.b = graded.b + (lut_out.b - graded.b) * effective_mix;
    }

    work[i * 3 + 0] = Clamp01(graded.r);
    work[i * 3 + 1] = Clamp01(graded.g);
    work[i * 3 + 2] = Clamp01(graded.b);
  }

  std::vector<float> temp;
  if (params.denoise_strength > 0.01f) {
    ApplyBilateralDenoise3x3(work, temp, width, height,
                             std::clamp(params.denoise_strength, 0.0f, 1.0f));
    work.swap(temp);
  }
  if (params.sharpen_amount > 0.01f) {
    ApplyUnsharpMask3x3(work, temp, width, height,
                        std::clamp(params.sharpen_amount, 0.0f, 1.0f));
    work.swap(temp);
  }

  for (size_t i = 0; i < pixel_count; ++i) {
    dst_rgba[i * 4 + 0] =
        static_cast<uint8_t>(std::lround(Clamp01(work[i * 3 + 0]) * 255.0f));
    dst_rgba[i * 4 + 1] =
        static_cast<uint8_t>(std::lround(Clamp01(work[i * 3 + 1]) * 255.0f));
    dst_rgba[i * 4 + 2] =
        static_cast<uint8_t>(std::lround(Clamp01(work[i * 3 + 2]) * 255.0f));
    dst_rgba[i * 4 + 3] = src_rgba[i * 4 + 3];
  }
  return true;
}

bool ComputeLumaHistogramRgba8(const uint8_t* src_rgba, int width, int height,
                               int num_bins, float* out_bins) {
  if (!src_rgba || !out_bins || width <= 0 || height <= 0 || num_bins <= 0) {
    return false;
  }
  std::fill(out_bins, out_bins + num_bins, 0.0f);
  const size_t pixel_count = static_cast<size_t>(width) * height;
  for (size_t i = 0; i < pixel_count; ++i) {
    const float r = src_rgba[i * 4 + 0] / 255.0f;
    const float g = src_rgba[i * 4 + 1] / 255.0f;
    const float b = src_rgba[i * 4 + 2] / 255.0f;
    const float luma = Clamp01(0.2126f * r + 0.7152f * g + 0.0722f * b);
    const int bin = std::min(num_bins - 1, static_cast<int>(luma * num_bins));
    out_bins[bin] += 1.0f;
  }
  float max_val = 0.0f;
  for (int b = 0; b < num_bins; ++b) {
    if (out_bins[b] > max_val) max_val = out_bins[b];
  }
  if (max_val > 0.0f) {
    for (int b = 0; b < num_bins; ++b) {
      out_bins[b] /= max_val;
    }
  }
  return true;
}

}  // namespace lumora
