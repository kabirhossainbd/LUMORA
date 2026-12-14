#include "lumora/cube_lut.h"

#include <algorithm>
#include <cctype>
#include <cmath>
#include <sstream>

namespace lumora {
namespace {

std::string Trim(const std::string& s) {
  size_t start = 0;
  while (start < s.size() && std::isspace(static_cast<unsigned char>(s[start]))) {
    ++start;
  }
  size_t end = s.size();
  while (end > start && std::isspace(static_cast<unsigned char>(s[end - 1]))) {
    --end;
  }
  return s.substr(start, end - start);
}

RgbColor SampleGrid(const CubeLut3D& lut, int ri, int gi, int bi) {
  const int n = lut.size;
  const size_t idx = (static_cast<size_t>(bi) * n * n +
                      static_cast<size_t>(gi) * n +
                      static_cast<size_t>(ri)) * 3;
  return {lut.table[idx], lut.table[idx + 1], lut.table[idx + 2]};
}

RgbColor Lerp(const RgbColor& a, const RgbColor& b, float t) {
  return {
      a.r + (b.r - a.r) * t,
      a.g + (b.g - a.g) * t,
      a.b + (b.b - a.b) * t,
  };
}

RgbColor NormalizeToDomain(const CubeLut3D& lut, const RgbColor& input) {
  auto norm = [](float v, float min_v, float max_v) -> float {
    const float span = max_v - min_v;
    if (span <= 1e-6f) {
      return 0.0f;
    }
    return std::clamp((v - min_v) / span, 0.0f, 1.0f);
  };
  return {
      norm(input.r, lut.domain_min.r, lut.domain_max.r),
      norm(input.g, lut.domain_min.g, lut.domain_max.g),
      norm(input.b, lut.domain_min.b, lut.domain_max.b),
  };
}

}  // namespace

bool CubeLut3D::IsValid() const {
  if (size < 2 || size > 65) {
    return false;
  }
  const size_t expected = static_cast<size_t>(size) * size * size * 3;
  return table.size() == expected;
}

LutParseResult ParseCubeLut3D(const std::string& cube_text) {
  LutParseResult result;
  CubeLut3D lut;

  std::istringstream stream(cube_text);
  std::string line;
  int line_number = 0;

  while (std::getline(stream, line)) {
    ++line_number;
    const std::string trimmed = Trim(line);
    if (trimmed.empty() || trimmed[0] == '#') {
      continue;
    }

    std::istringstream ls(trimmed);
    std::string keyword;
    ls >> keyword;

    if (keyword == "TITLE") {
      std::string rest;
      std::getline(ls, rest);
      rest = Trim(rest);
      if (rest.size() >= 2 && rest.front() == '"' && rest.back() == '"') {
        rest = rest.substr(1, rest.size() - 2);
      }
      lut.title = rest;
    } else if (keyword == "LUT_3D_SIZE") {
      int n = 0;
      if (!(ls >> n) || n < 2 || n > 65) {
        result.error = "Invalid LUT_3D_SIZE at line " + std::to_string(line_number);
        return result;
      }
      lut.size = n;
      lut.table.reserve(static_cast<size_t>(n) * n * n * 3);
    } else if (keyword == "LUT_1D_SIZE") {
      result.error = "1D LUTs are not supported by ParseCubeLut3D";
      return result;
    } else if (keyword == "DOMAIN_MIN") {
      if (!(ls >> lut.domain_min.r >> lut.domain_min.g >> lut.domain_min.b)) {
        result.error = "Invalid DOMAIN_MIN at line " + std::to_string(line_number);
        return result;
      }
    } else if (keyword == "DOMAIN_MAX") {
      if (!(ls >> lut.domain_max.r >> lut.domain_max.g >> lut.domain_max.b)) {
        result.error = "Invalid DOMAIN_MAX at line " + std::to_string(line_number);
        return result;
      }
    } else {
      // Parse RGB triplet.
      std::istringstream rgb_stream(trimmed);
      float r = 0.0f;
      float g = 0.0f;
      float b = 0.0f;
      if (!(rgb_stream >> r >> g >> b)) {
        result.error = "Unrecognized token at line " + std::to_string(line_number);
        return result;
      }
      lut.table.push_back(r);
      lut.table.push_back(g);
      lut.table.push_back(b);
    }
  }

  if (lut.size == 0) {
    result.error = "Missing LUT_3D_SIZE";
    return result;
  }
  if (!lut.IsValid()) {
    result.error = "LUT table entry count does not match LUT_3D_SIZE^3";
    return result;
  }

  result.ok = true;
  result.lut = std::move(lut);
  return result;
}

RgbColor EvaluateLutTrilinear(const CubeLut3D& lut, const RgbColor& input) {
  if (!lut.IsValid()) {
    return input;
  }
  const RgbColor norm = NormalizeToDomain(lut, input);
  const float scale = static_cast<float>(lut.size - 1);

  const float rf = norm.r * scale;
  const float gf = norm.g * scale;
  const float bf = norm.b * scale;

  const int r0 = std::min(static_cast<int>(std::floor(rf)), lut.size - 2);
  const int g0 = std::min(static_cast<int>(std::floor(gf)), lut.size - 2);
  const int b0 = std::min(static_cast<int>(std::floor(bf)), lut.size - 2);

  const int r1 = r0 + 1;
  const int g1 = g0 + 1;
  const int b1 = b0 + 1;

  const float dr = rf - static_cast<float>(r0);
  const float dg = gf - static_cast<float>(g0);
  const float db = bf - static_cast<float>(b0);

  const RgbColor c000 = SampleGrid(lut, r0, g0, b0);
  const RgbColor c100 = SampleGrid(lut, r1, g0, b0);
  const RgbColor c010 = SampleGrid(lut, r0, g1, b0);
  const RgbColor c110 = SampleGrid(lut, r1, g1, b0);
  const RgbColor c001 = SampleGrid(lut, r0, g0, b1);
  const RgbColor c101 = SampleGrid(lut, r1, g0, b1);
  const RgbColor c011 = SampleGrid(lut, r0, g1, b1);
  const RgbColor c111 = SampleGrid(lut, r1, g1, b1);

  const RgbColor c00 = Lerp(c000, c100, dr);
  const RgbColor c10 = Lerp(c010, c110, dr);
  const RgbColor c01 = Lerp(c001, c101, dr);
  const RgbColor c11 = Lerp(c011, c111, dr);

  const RgbColor c0 = Lerp(c00, c10, dg);
  const RgbColor c1 = Lerp(c01, c11, dg);

  return Lerp(c0, c1, db);
}

RgbColor EvaluateLutTetrahedral(const CubeLut3D& lut, const RgbColor& input) {
  if (!lut.IsValid()) {
    return input;
  }
  const RgbColor norm = NormalizeToDomain(lut, input);
  const float scale = static_cast<float>(lut.size - 1);

  const float rf = norm.r * scale;
  const float gf = norm.g * scale;
  const float bf = norm.b * scale;

  const int r0 = std::min(static_cast<int>(std::floor(rf)), lut.size - 2);
  const int g0 = std::min(static_cast<int>(std::floor(gf)), lut.size - 2);
  const int b0 = std::min(static_cast<int>(std::floor(bf)), lut.size - 2);

  const int r1 = r0 + 1;
  const int g1 = g0 + 1;
  const int b1 = b0 + 1;

  const float dr = rf - static_cast<float>(r0);
  const float dg = gf - static_cast<float>(g0);
  const float db = bf - static_cast<float>(b0);

  const RgbColor c000 = SampleGrid(lut, r0, g0, b0);
  const RgbColor c111 = SampleGrid(lut, r1, g1, b1);

  auto combine = [](const RgbColor& p0, float w0,
                    const RgbColor& p1, float w1,
                    const RgbColor& p2, float w2,
                    const RgbColor& p3, float w3) -> RgbColor {
    return {
        p0.r * w0 + p1.r * w1 + p2.r * w2 + p3.r * w3,
        p0.g * w0 + p1.g * w1 + p2.g * w2 + p3.g * w3,
        p0.b * w0 + p1.b * w1 + p2.b * w2 + p3.b * w3,
    };
  };

  if (dr >= dg) {
    if (dg >= db) {
      return combine(c000, 1.0f - dr,
                     SampleGrid(lut, r1, g0, b0), dr - dg,
                     SampleGrid(lut, r1, g1, b0), dg - db,
                     c111, db);
    } else if (dr >= db) {
      return combine(c000, 1.0f - dr,
                     SampleGrid(lut, r1, g0, b0), dr - db,
                     SampleGrid(lut, r1, g0, b1), db - dg,
                     c111, dg);
    } else {
      return combine(c000, 1.0f - db,
                     SampleGrid(lut, r0, g0, b1), db - dr,
                     SampleGrid(lut, r1, g0, b1), dr - dg,
                     c111, dg);
    }
  } else {
    if (db > dg) {
      return combine(c000, 1.0f - db,
                     SampleGrid(lut, r0, g0, b1), db - dg,
                     SampleGrid(lut, r0, g1, b1), dg - dr,
                     c111, dr);
    } else if (db > dr) {
      return combine(c000, 1.0f - dg,
                     SampleGrid(lut, r0, g1, b0), dg - db,
                     SampleGrid(lut, r0, g1, b1), db - dr,
                     c111, dr);
    } else {
      return combine(c000, 1.0f - dg,
                     SampleGrid(lut, r0, g1, b0), dg - dr,
                     SampleGrid(lut, r1, g1, b0), dr - db,
                     c111, db);
    }
  }
}

}  // namespace lumora
