#pragma once

#include <string>
#include <vector>

#include "lumora/color_science.h"

namespace lumora {

struct CubeLut3D {
  std::string title;
  int size = 0;  // Grid dimension N (e.g., 17, 33, 65)
  RgbColor domain_min{0.0f, 0.0f, 0.0f};
  RgbColor domain_max{1.0f, 1.0f, 1.0f};
  // Flattened RGB triplets in Adobe .cube order: R varies fastest, then G, then B.
  std::vector<float> table;

  bool IsValid() const;
};

struct LutParseResult {
  bool ok = false;
  CubeLut3D lut;
  std::string error;
};

/// Parses an Adobe .cube 3D LUT from UTF-8 text.
LutParseResult ParseCubeLut3D(const std::string& cube_text);

/// Evaluates a 3D LUT using trilinear interpolation.
RgbColor EvaluateLutTrilinear(const CubeLut3D& lut, const RgbColor& input);

/// Evaluates a 3D LUT using tetrahedral interpolation (higher hue accuracy).
RgbColor EvaluateLutTetrahedral(const CubeLut3D& lut, const RgbColor& input);

}  // namespace lumora
