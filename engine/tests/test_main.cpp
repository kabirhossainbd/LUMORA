#include <chrono>
#include <cmath>
#include <cstring>
#include <iostream>
#include <string>
#include <vector>

#include "lumora/color_science.h"
#include "lumora/cube_lut.h"
#include "lumora/engine_version.h"
#include "lumora/image_processor.h"
#include "lumora/lumora_c_api.h"

namespace {

int g_failures = 0;

void ExpectTrue(bool condition, const char* expr, int line) {
  if (!condition) {
    std::cerr << "FAIL [line " << line << "]: " << expr << "\n";
    ++g_failures;
  }
}

void ExpectNear(float actual, float expected, float eps, const char* label,
                int line) {
  if (std::fabs(actual - expected) > eps) {
    std::cerr << "FAIL [line " << line << "] " << label << ": actual=" << actual
              << " expected=" << expected << " eps=" << eps << "\n";
    ++g_failures;
  }
}

#define EXPECT_TRUE(cond) ExpectTrue((cond), #cond, __LINE__)
#define EXPECT_NEAR(a, e, eps) ExpectNear((a), (e), (eps), #a, __LINE__)

void TestCApiAndVersion() {
  EXPECT_TRUE(std::strcmp(lumora_engine_version(), LUMORA_ENGINE_VERSION_STRING) == 0);
  float r = 0.0f, g = 0.0f, b = 0.0f;
  lumora_apply_exposure_ev(0.25f, 0.5f, 0.125f, 1.0f, &r, &g, &b);
  EXPECT_NEAR(r, 0.5f, 1e-5f);
  EXPECT_NEAR(g, 1.0f, 1e-5f);
  EXPECT_NEAR(b, 0.25f, 1e-5f);
}

void TestSrgbRoundTrip() {
  for (int i = 0; i <= 10; ++i) {
    const float v = static_cast<float>(i) / 10.0f;
    const lumora::RgbColor srgb{v, v * 0.5f, v * 0.25f};
    const lumora::RgbColor linear = lumora::SrgbToLinear(srgb);
    const lumora::RgbColor roundtrip = lumora::LinearToSrgb(linear);
    EXPECT_NEAR(roundtrip.r, srgb.r, 1e-5f);
    EXPECT_NEAR(roundtrip.g, srgb.g, 1e-5f);
    EXPECT_NEAR(roundtrip.b, srgb.b, 1e-5f);
  }
}

void TestColorMatrixAndWhiteBalance() {
  const std::array<float, 9> identity{
      1.0f, 0.0f, 0.0f,
      0.0f, 1.0f, 0.0f,
      0.0f, 0.0f, 1.0f,
  };
  const lumora::RgbColor c{0.2f, 0.4f, 0.8f};
  const lumora::RgbColor out = lumora::ApplyColorMatrix3x3(c, identity);
  EXPECT_NEAR(out.r, 0.2f, 1e-6f);
  EXPECT_NEAR(out.g, 0.4f, 1e-6f);
  EXPECT_NEAR(out.b, 0.8f, 1e-6f);

  const lumora::RgbColor warm_gains = lumora::ComputeWhiteBalanceGains(3200.0f, 0.0f);
  const lumora::RgbColor cool_gains = lumora::ComputeWhiteBalanceGains(7500.0f, 0.0f);
  EXPECT_TRUE(warm_gains.b > cool_gains.b);
  EXPECT_TRUE(cool_gains.r > warm_gains.r);
}

void TestCubeLutParseAndInterpolate() {
  const std::string identity_2x2 = R"(
# Identity 2x2x2 LUT
TITLE "Identity Test"
LUT_3D_SIZE 2
DOMAIN_MIN 0.0 0.0 0.0
DOMAIN_MAX 1.0 1.0 1.0
0.0 0.0 0.0
1.0 0.0 0.0
0.0 1.0 0.0
1.0 1.0 0.0
0.0 0.0 1.0
1.0 0.0 1.0
0.0 1.0 1.0
1.0 1.0 1.0
)";

  const lumora::LutParseResult parsed = lumora::ParseCubeLut3D(identity_2x2);
  EXPECT_TRUE(parsed.ok);
  EXPECT_TRUE(parsed.lut.title == "Identity Test");
  EXPECT_TRUE(parsed.lut.size == 2);
  EXPECT_TRUE(parsed.lut.IsValid());

  const lumora::RgbColor sample{0.31f, 0.67f, 0.19f};
  const lumora::RgbColor tri = lumora::EvaluateLutTrilinear(parsed.lut, sample);
  const lumora::RgbColor tet = lumora::EvaluateLutTetrahedral(parsed.lut, sample);

  EXPECT_NEAR(tri.r, sample.r, 1e-5f);
  EXPECT_NEAR(tri.g, sample.g, 1e-5f);
  EXPECT_NEAR(tri.b, sample.b, 1e-5f);

  EXPECT_NEAR(tet.r, sample.r, 1e-5f);
  EXPECT_NEAR(tet.g, sample.g, 1e-5f);
  EXPECT_NEAR(tet.b, sample.b, 1e-5f);

  int c_size = 0;
  float* c_rgba = nullptr;
  EXPECT_TRUE(lumora_parse_cube_lut_rgba(identity_2x2.c_str(), &c_size, &c_rgba) == 1);
  EXPECT_TRUE(c_size == 2);
  EXPECT_TRUE(c_rgba != nullptr);
  EXPECT_NEAR(c_rgba[3], 1.0f, 1e-6f);
  EXPECT_NEAR(c_rgba[(7 * 4) + 0], 1.0f, 1e-6f);
  lumora_free_lut_buffer(c_rgba);
}

void TestCubeLutRejectsMalformed() {
  const std::string bad_size = "LUT_3D_SIZE 1\n0 0 0\n";
  EXPECT_TRUE(!lumora::ParseCubeLut3D(bad_size).ok);

  const std::string truncated = "LUT_3D_SIZE 2\n0 0 0\n1 1 1\n";
  EXPECT_TRUE(!lumora::ParseCubeLut3D(truncated).ok);
}

double ComputePsnrRgba8(const std::vector<uint8_t>& a,
                        const std::vector<uint8_t>& b) {
  double mse = 0.0;
  const size_t n = a.size() / 4;
  for (size_t i = 0; i < n; ++i) {
    for (int c = 0; c < 3; ++c) {
      const double diff = static_cast<double>(a[i * 4 + c]) -
                          static_cast<double>(b[i * 4 + c]);
      mse += diff * diff;
    }
  }
  mse /= static_cast<double>(n * 3);
  if (mse <= 1e-9) return 99.0;
  return 10.0 * std::log10((255.0 * 255.0) / mse);
}

void TestImageQualityBenchmarks() {
  const int w = 64;
  const int h = 64;
  std::vector<uint8_t> clean(w * h * 4, 255);
  std::vector<uint8_t> noisy(w * h * 4, 255);

  for (int y = 0; y < h; ++y) {
    for (int x = 0; x < w; ++x) {
      const size_t idx = (static_cast<size_t>(y) * w + x) * 4;
      const uint8_t base_r = static_cast<uint8_t>((x * 4) % 256);
      const uint8_t base_g = static_cast<uint8_t>((y * 4) % 256);
      const uint8_t base_b = 120;
      clean[idx + 0] = base_r;
      clean[idx + 1] = base_g;
      clean[idx + 2] = base_b;

      const int noise = ((x * 37 + y * 17) % 31) - 15;
      noisy[idx + 0] = static_cast<uint8_t>(std::clamp(base_r + noise, 0, 255));
      noisy[idx + 1] = static_cast<uint8_t>(std::clamp(base_g - noise, 0, 255));
      noisy[idx + 2] = static_cast<uint8_t>(std::clamp(base_b + noise, 0, 255));
    }
  }

  // 1. Neutral pass-through preserves signal accuracy.
  std::vector<uint8_t> out(w * h * 4, 0);
  LumoraProcessParamsC neutral{0.0f, 0.0f, 0.0f, 0.0f, 5500.0f, 0.0f, 0.5f, 0.0f, 0.0f, 0.0f};
  EXPECT_TRUE(lumora_process_rgba8(clean.data(), out.data(), w, h, &neutral, nullptr) == 1);
  EXPECT_TRUE(ComputePsnrRgba8(clean, out) > 48.0);

  // 2. Denoising measurably improves PSNR over noisy input.
  const double raw_psnr = ComputePsnrRgba8(clean, noisy);
  LumoraProcessParamsC denoise_params = neutral;
  denoise_params.denoise_strength = 0.8f;
  EXPECT_TRUE(lumora_process_rgba8(noisy.data(), out.data(), w, h, &denoise_params, nullptr) == 1);
  const double denoised_psnr = ComputePsnrRgba8(clean, out);
  EXPECT_TRUE(denoised_psnr > raw_psnr);

  // 3. Skin-tone weight is higher for warm skin tone than cool blue.
  const float skin_w = lumora::ComputeSkinToneWeight({0.82f, 0.62f, 0.48f});
  const float blue_w = lumora::ComputeSkinToneWeight({0.10f, 0.25f, 0.85f});
  EXPECT_TRUE(skin_w > 0.5f);
  EXPECT_TRUE(blue_w < 0.05f);

  // 4. Latency check on 64x64 benchmark.
  const auto t0 = std::chrono::steady_clock::now();
  denoise_params.sharpen_amount = 0.4f;
  denoise_params.contrast = 0.2f;
  EXPECT_TRUE(lumora_process_rgba8(clean.data(), out.data(), w, h, &denoise_params, nullptr) == 1);
  const auto ms = std::chrono::duration_cast<std::chrono::milliseconds>(
                      std::chrono::steady_clock::now() - t0)
                      .count();
  std::cout << "IQ Benchmark: raw_psnr=" << raw_psnr
            << "dB denoised_psnr=" << denoised_psnr
            << "dB 64x64_full_pipeline=" << ms << "ms\n";

  // 5. Luma histogram peak normalization check.
  float bins[32];
  EXPECT_TRUE(lumora_compute_luma_histogram_rgba8(out.data(), w, h, 32, bins) == 1);
  float peak = 0.0f;
  for (float b : bins) {
    EXPECT_TRUE(b >= 0.0f && b <= 1.0f);
    if (b > peak) peak = b;
  }
  EXPECT_NEAR(peak, 1.0f, 1e-5f);
}

void TestBurstNightAndHdrFusion() {
  const int w = 16;
  const int h = 16;
  const size_t bytes = w * h * 4;
  std::vector<uint8_t> f0(bytes, 255);
  std::vector<uint8_t> f1(bytes, 255);
  std::vector<uint8_t> f2(bytes, 255);
  for (size_t i = 0; i < bytes; i += 4) {
    f0[i + 0] = 90;  f0[i + 1] = 100; f0[i + 2] = 110;
    f1[i + 0] = 110; f1[i + 1] = 100; f1[i + 2] = 90;
    f2[i + 0] = 100; f2[i + 1] = 100; f2[i + 2] = 100;
  }
  const uint8_t* ptrs[3] = {f0.data(), f1.data(), f2.data()};
  std::vector<uint8_t> night_out(bytes, 0);
  EXPECT_TRUE(lumora_fuse_burst_rgba8(ptrs, 3, night_out.data(), w, h, 0) == 1);
  EXPECT_TRUE(night_out[0] >= 95 && night_out[0] <= 105);

  // HDR fusion: frame 0 clipped bright, frame 1 mid-tone, frame 2 dark.
  std::vector<uint8_t> h0(bytes, 255);
  std::vector<uint8_t> h1(bytes, 255);
  std::vector<uint8_t> h2(bytes, 255);
  for (size_t i = 0; i < bytes; i += 4) {
    h0[i + 0] = 250; h0[i + 1] = 250; h0[i + 2] = 250;
    h1[i + 0] = 128; h1[i + 1] = 128; h1[i + 2] = 128;
    h2[i + 0] = 12;  h2[i + 1] = 12;  h2[i + 2] = 12;
  }
  const uint8_t* hdr_ptrs[3] = {h0.data(), h1.data(), h2.data()};
  std::vector<uint8_t> hdr_out(bytes, 0);
  EXPECT_TRUE(lumora_fuse_burst_rgba8(hdr_ptrs, 3, hdr_out.data(), w, h, 1) == 1);
  EXPECT_TRUE(hdr_out[0] >= 115 && hdr_out[0] <= 145);
}

}  // namespace

int main() {
  TestCApiAndVersion();
  TestSrgbRoundTrip();
  TestColorMatrixAndWhiteBalance();
  TestCubeLutParseAndInterpolate();
  TestCubeLutRejectsMalformed();
  TestImageQualityBenchmarks();
  TestBurstNightAndHdrFusion();

  if (g_failures == 0) {
    std::cout << "ALL LUMORA ENGINE TESTS PASSED\n";
    return 0;
  }
  std::cerr << g_failures << " TEST(S) FAILED\n";
  return 1;
}
