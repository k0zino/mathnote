// NAPI bridge between ArkTS and the shared C++ ink core.
// Mirrors android/app/src/main/cpp/jni_bridge.cpp: [x, y, pressure, t, ...] in,
// flat [type, v0, v1, v2, v3, ...] render commands out.

#include <cstddef>
#include <cstdint>
#include <vector>

#include "ink_core.hpp"
#include "napi/native_api.h"

namespace {

constexpr size_t kPointStride = 4;
constexpr size_t kCommandStride = 5;
constexpr int32_t kBrushCount = 4;  // Pen, Ballpoint, Fountain, Highlighter

bool ReadNumberArray(napi_env env, napi_value value, std::vector<double>& out) {
  bool is_array = false;
  if (napi_is_array(env, value, &is_array) != napi_ok || !is_array) {
    return false;
  }
  uint32_t length = 0;
  if (napi_get_array_length(env, value, &length) != napi_ok) {
    return false;
  }
  out.resize(length);
  for (uint32_t i = 0; i < length; ++i) {
    napi_value element = nullptr;
    if (napi_get_element(env, value, i, &element) != napi_ok) {
      return false;
    }
    double number = 0.0;
    if (napi_get_value_double(env, element, &number) != napi_ok) {
      return false;
    }
    out[i] = number;
  }
  return true;
}

napi_value MakeNumberArray(napi_env env, const std::vector<float>& values) {
  napi_value array = nullptr;
  if (napi_create_array_with_length(env, values.size(), &array) != napi_ok) {
    return nullptr;
  }
  for (size_t i = 0; i < values.size(); ++i) {
    napi_value number = nullptr;
    if (napi_create_double(env, static_cast<double>(values[i]), &number) != napi_ok) {
      return nullptr;
    }
    if (napi_set_element(env, array, static_cast<uint32_t>(i), number) != napi_ok) {
      return nullptr;
    }
  }
  return array;
}

// renderStroke(points: number[], brush: number, size: number): number[]
// points: flat [x, y, pressure(0..1), t(ms), ...]; trailing values that do not
// form a full point are ignored.
napi_value RenderStroke(napi_env env, napi_callback_info info) {
  size_t argc = 3;
  napi_value args[3] = {nullptr, nullptr, nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 3) {
    napi_throw_type_error(env, nullptr, "renderStroke expects 3 arguments: points, brush, size");
    return nullptr;
  }

  std::vector<double> input;
  if (!ReadNumberArray(env, args[0], input)) {
    napi_throw_type_error(env, nullptr, "points must be an array of numbers");
    return nullptr;
  }

  int32_t brush = 0;
  if (napi_get_value_int32(env, args[1], &brush) != napi_ok) {
    napi_throw_type_error(env, nullptr, "brush must be an integer");
    return nullptr;
  }
  double size = 1.0;
  if (napi_get_value_double(env, args[2], &size) != napi_ok) {
    napi_throw_type_error(env, nullptr, "size must be a number");
    return nullptr;
  }

  // Defensive clamping so a bad caller cannot index outside the core's enum.
  if (brush < 0 || brush >= kBrushCount) {
    brush = static_cast<int32_t>(mathnote::ink::Brush::Pen);
  }
  if (!(size > 0.0)) {  // also catches NaN
    size = 1.0;
  }
  if (size > 16.0) {
    size = 16.0;
  }

  std::vector<mathnote::ink::Point> points;
  points.reserve(input.size() / kPointStride);
  for (size_t i = 0; i + kPointStride <= input.size(); i += kPointStride) {
    points.push_back({input[i], input[i + 1], input[i + 2], input[i + 3]});
  }

  const mathnote::ink::Stroke stroke{
      points,
      static_cast<mathnote::ink::Brush>(brush),
      size,
  };
  const auto commands = mathnote::ink::buildStrokeCommands(stroke);

  std::vector<float> output;
  output.reserve(commands.size() * kCommandStride);
  for (const auto& command : commands) {
    output.push_back(static_cast<float>(command.type));
    for (const double value : command.values) {
      output.push_back(static_cast<float>(value));
    }
  }
  return MakeNumberArray(env, output);
}

napi_value Init(napi_env env, napi_value exports) {
  napi_property_descriptor desc[] = {
      {"renderStroke", nullptr, RenderStroke, nullptr, nullptr, nullptr, napi_default, nullptr},
  };
  napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
  return exports;
}

napi_module g_ink_module = {
    1,         // nm_version
    0,         // nm_flags
    nullptr,   // nm_filename
    Init,      // nm_register_func
    "ink",     // nm_modname -> libink.so
    nullptr,   // nm_priv
    {nullptr, nullptr, nullptr, nullptr},
};

}  // namespace

extern "C" __attribute__((constructor)) void RegisterInkModule(void) {
  napi_module_register(&g_ink_module);
}
