#include "lumora/lumora_c_api.h"

#include <cstdlib>

#include "lumora/color_science.h"
#include "lumora/cube_lut.h"
#include "lumora/engine_version.h"
#include "lumora/image_processor.h"

extern "C" {

const char* lumora_engine_version(void) {
  return LUMORA_ENGINE_VERSION_STRING;
}

void lumora_apply_exposure_ev(float r, float g, float b, float ev_stops,
                              float* out_r, float* out_g, float* out_b) {
  const lumora::RgbColor result =
      lumora::ApplyExposureEv({r, g, b}, ev_stops);
  if (out_r) *out_r = result.r;
  if (out_g) *out_g = result.g;
  if (out_b) *out_b = result.b;
}

int lumora_parse_cube_lut_rgba(const char* cube_text, int* out_size,
                               float** out_rgba_data) {
  if (!cube_text || !out_size || !out_rgba_data) {
    return 0;
  }
  const lumora::LutParseResult parsed = lumora::ParseCubeLut3D(cube_text);
  if (!parsed.ok || !parsed.lut.IsValid()) {
    return 0;
  }
  const int n = parsed.lut.size;
  const size_t voxel_count = static_cast<size_t>(n) * n * n;
  float* rgba = static_cast<float*>(std::malloc(voxel_count * 4 * sizeof(float)));
  if (!rgba) {
    return 0;
  }
  for (size_t i = 0; i < voxel_count; ++i) {
    rgba[i * 4 + 0] = parsed.lut.table[i * 3 + 0];
    rgba[i * 4 + 1] = parsed.lut.table[i * 3 + 1];
    rgba[i * 4 + 2] = parsed.lut.table[i * 3 + 2];
    rgba[i * 4 + 3] = 1.0f;
  }
  *out_size = n;
  *out_rgba_data = rgba;
  return 1;
}

void lumora_free_lut_buffer(float* buffer) {
  std::free(buffer);
}

int lumora_process_rgba8(const uint8_t* src_rgba, uint8_t* dst_rgba, int width,
                         int height, const LumoraProcessParamsC* params,
                         const char* cube_text) {
  if (!src_rgba || !dst_rgba || !params) {
    return 0;
  }
  lumora::CubeLut3D lut;
  bool has_lut = false;
  if (cube_text != nullptr && cube_text[0] != '\0') {
    const lumora::LutParseResult parsed = lumora::ParseCubeLut3D(cube_text);
    if (parsed.ok) {
      lut = parsed.lut;
      has_lut = true;
    }
  }

  lumora::ImageProcessParams cpp_params;
  cpp_params.exposure_ev = params->exposure_ev;
  cpp_params.contrast = params->contrast;
  cpp_params.highlights = params->highlights;
  cpp_params.shadows = params->shadows;
  cpp_params.wb_kelvin = params->wb_kelvin;
  cpp_params.wb_tint = params->wb_tint;
  cpp_params.skin_protect = params->skin_protect;
  cpp_params.denoise_strength = params->denoise_strength;
  cpp_params.sharpen_amount = params->sharpen_amount;
  cpp_params.lut_intensity = params->lut_intensity;
  cpp_params.lut = has_lut ? &lut : nullptr;

  return lumora::ProcessRgba8Image(src_rgba, dst_rgba, width, height, cpp_params)
             ? 1
             : 0;
}

int lumora_compute_luma_histogram_rgba8(const uint8_t* src_rgba, int width,
                                        int height, int num_bins,
                                        float* out_bins) {
  return lumora::ComputeLumaHistogramRgba8(src_rgba, width, height, num_bins,
                                           out_bins)
             ? 1
             : 0;
}

int lumora_fuse_burst_rgba8(const uint8_t* const* frames, int num_frames,
                            uint8_t* dst_rgba, int width, int height,
                            int hdr_mode) {
  return lumora::FuseBurstRgba8(frames, num_frames, dst_rgba, width, height,
                                hdr_mode != 0)
             ? 1
             : 0;
}

}  // extern "C"
