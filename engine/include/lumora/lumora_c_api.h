#pragma once

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct LumoraProcessParamsC {
  float exposure_ev;
  float contrast;
  float highlights;
  float shadows;
  float wb_kelvin;
  float wb_tint;
  float skin_protect;
  float denoise_strength;
  float sharpen_amount;
  float lut_intensity;
} LumoraProcessParamsC;

/// Returns the semantic version string of the shared C++ engine.
const char* lumora_engine_version(void);

/// Evaluates exposure compensation in linear space for a single RGB pixel.
void lumora_apply_exposure_ev(float r, float g, float b, float ev_stops,
                              float* out_r, float* out_g, float* out_b);

/// Parses a .cube 3D LUT into a newly allocated RGBA float buffer (4 floats per voxel).
/// Returns 1 on success, 0 on failure. Caller must free with lumora_free_lut_buffer().
int lumora_parse_cube_lut_rgba(const char* cube_text, int* out_size,
                               float** out_rgba_data);

/// Frees a LUT buffer allocated by lumora_parse_cube_lut_rgba().
void lumora_free_lut_buffer(float* buffer);

/// Processes an RGBA8 image buffer through the LUMORA C++17 IQ pipeline.
/// cube_text may be NULL if no 3D LUT is active. Returns 1 on success, 0 on failure.
int lumora_process_rgba8(const uint8_t* src_rgba, uint8_t* dst_rgba, int width,
                         int height, const LumoraProcessParamsC* params,
                         const char* cube_text);

/// Computes a normalized [0..1] luma histogram with `num_bins` bins from an RGBA8 buffer.
int lumora_compute_luma_histogram_rgba8(const uint8_t* src_rgba, int width,
                                        int height, int num_bins,
                                        float* out_bins);

/// Fuses multiple RGBA8 burst frames into dst_rgba.
/// If hdr_mode != 0, performs well-exposedness exposure fusion (bracketed EV).
/// If hdr_mode == 0, performs ghost-rejected temporal Night denoising.
int lumora_fuse_burst_rgba8(const uint8_t* const* frames, int num_frames,
                            uint8_t* dst_rgba, int width, int height,
                            int hdr_mode);

#ifdef __cplusplus
}
#endif
