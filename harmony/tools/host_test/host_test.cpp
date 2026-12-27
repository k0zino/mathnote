// Host test for entry/src/main/cpp/ink_napi.cpp.
// Runs the real NAPI wrapper code against the host-build shared ink core through
// a tiny fake NAPI layer, and checks that its number[] -> number[] conversion is
// bit-identical to calling mathnote::ink::buildStrokeCommands directly.

#include <cmath>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#include "fake_napi_helpers.h"
#include "ink_core.hpp"
#include "napi/native_api.h"

namespace {

int g_failures = 0;
int g_checks = 0;

void Check(bool condition, const std::string& label) {
  ++g_checks;
  if (!condition) {
    ++g_failures;
    std::printf("  FAIL: %s\n", label.c_str());
  }
}

std::vector<double> DirectCore(const std::vector<double>& input, int brush, double size) {
  mathnote::ink::Stroke stroke;
  for (size_t i = 0; i + 4 <= input.size(); i += 4) {
    stroke.points.push_back({input[i], input[i + 1], input[i + 2], input[i + 3]});
  }
  stroke.brush = static_cast<mathnote::ink::Brush>(brush);
  stroke.size = size;
  const auto commands = mathnote::ink::buildStrokeCommands(stroke);
  std::vector<double> out;
  for (const auto& command : commands) {
    out.push_back(static_cast<double>(static_cast<float>(command.type)));
    for (const double value : command.values) {
      out.push_back(static_cast<double>(static_cast<float>(value)));
    }
  }
  return out;
}

struct RenderResult {
  bool returned_null = false;
  bool is_array = false;
  std::vector<double> values;
  std::string error;
};

RenderResult CallRender(napi_env env, napi_value fn, const std::vector<napi_value>& args) {
  FakeNapiClearError(env);
  RenderResult result;
  napi_value out = FakeNapiCall(env, fn, args);
  if (FakeNapiHasError(env)) {
    result.returned_null = (out == nullptr);
    result.error = FakeNapiErrorMessage(env);
    return result;
  }
  if (out == nullptr) {
    result.returned_null = true;
    return result;
  }
  result.is_array = FakeNapiIsArray(out);
  if (result.is_array) {
    result.values = FakeNapiReadNumberArray(out);
  }
  return result;
}

bool SameNumbers(const std::vector<double>& a, const std::vector<double>& b) {
  if (a.size() != b.size()) return false;
  for (size_t i = 0; i < a.size(); ++i) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

int CountType(const std::vector<double>& commands, int type) {
  int count = 0;
  for (size_t i = 0; i + 5 <= commands.size(); i += 5) {
    if (static_cast<int>(commands[i]) == type) ++count;
  }
  return count;
}

void PrintDiff(const std::vector<double>& got, const std::vector<double>& want) {
  std::printf("    got %zu values, want %zu values\n", got.size(), want.size());
  const size_t n = got.size() < want.size() ? got.size() : want.size();
  for (size_t i = 0; i < n && i < 30; ++i) {
    if (got[i] != want[i]) {
      std::printf("    first diff at %zu: got %.7f want %.7f\n", i, got[i], want[i]);
      break;
    }
  }
}

}  // namespace

int main() {
  napi_module* module = FakeNapiRegisteredModule();
  Check(module != nullptr, "module registered via __attribute__((constructor))");
  if (module == nullptr) return 1;
  Check(module->nm_version == 1, "nm_version == 1");
  Check(std::strcmp(module->nm_modname, "ink") == 0, "module name is 'ink' (libink.so)");
  Check(module->nm_register_func != nullptr, "register function present");

  napi_env env = FakeNapiNewEnv();
  napi_value exports = FakeNapiNewObject(env);
  napi_value init_result = module->nm_register_func(env, exports);
  Check(init_result == exports, "Init returns exports");
  napi_value fn = FakeNapiGetProp(env, exports, "renderStroke");
  Check(fn != nullptr, "exports.renderStroke is defined");

  const std::vector<double> one_point = {100.0, 200.0, 0.8, 1234.0};
  const std::vector<double> cursor_points = {
      100.0, 200.0, 0.2, 0.0,   140.0, 190.0, 0.5, 12.5,  200.0, 230.0, 0.9, 25.0,
      260.0, 210.0, 0.7, 40.0,  330.0, 280.0, 0.4, 58.0,
  };

  // 1. Pen single tap -> one Circle command.
  {
    RenderResult r = CallRender(env, fn, {FakeNapiNewArray(env, one_point), FakeNapiNewNumber(env, 0),
                                          FakeNapiNewNumber(env, 1.0)});
    std::vector<double> want = DirectCore(one_point, 0, 1.0);
    Check(r.is_array && !r.returned_null && r.error.empty(), "pen tap returns an array");
    Check(r.values.size() == 5, "pen tap emits exactly one command");
    Check(CountType(r.values, 4) == 1, "pen tap command is Circle");
    Check(SameNumbers(r.values, want), "pen tap matches direct core output");
    if (!SameNumbers(r.values, want)) PrintDiff(r.values, want);
  }

  // 2. Pen / ballpoint / fountain multi-point strokes -> outline + two caps.
  for (int brush = 0; brush <= 2; ++brush) {
    RenderResult r = CallRender(env, fn, {FakeNapiNewArray(env, cursor_points),
                                          FakeNapiNewNumber(env, brush), FakeNapiNewNumber(env, 1.3)});
    std::vector<double> want = DirectCore(cursor_points, brush, 1.3);
    Check(SameNumbers(r.values, want), "multi-point brush " + std::to_string(brush) + " matches core");
    Check(CountType(r.values, 1) == 1, "brush " + std::to_string(brush) + " has one MoveTo");
    Check(CountType(r.values, 3) == 1, "brush " + std::to_string(brush) + " has one Close");
    Check(CountType(r.values, 4) == 2, "brush " + std::to_string(brush) + " has two round caps");
    if (!SameNumbers(r.values, want)) PrintDiff(r.values, want);
  }

  // 3. Highlighter single tap -> Rect, no Circle.
  {
    RenderResult r = CallRender(env, fn, {FakeNapiNewArray(env, one_point), FakeNapiNewNumber(env, 3),
                                          FakeNapiNewNumber(env, 1.5)});
    std::vector<double> want = DirectCore(one_point, 3, 1.5);
    Check(SameNumbers(r.values, want), "highlighter tap matches core");
    Check(CountType(r.values, 5) == 1 && CountType(r.values, 4) == 0, "highlighter tap is a single Rect");
    if (!SameNumbers(r.values, want)) PrintDiff(r.values, want);
  }

  // 4. Highlighter multi-point -> filled polygon, no round caps.
  {
    RenderResult r = CallRender(env, fn, {FakeNapiNewArray(env, cursor_points), FakeNapiNewNumber(env, 3),
                                          FakeNapiNewNumber(env, 2.0)});
    std::vector<double> want = DirectCore(cursor_points, 3, 2.0);
    Check(SameNumbers(r.values, want), "highlighter stroke matches core");
    Check(CountType(r.values, 4) == 0 && CountType(r.values, 5) == 0, "highlighter stroke has no caps/Rect");
    Check(CountType(r.values, 3) == 1, "highlighter stroke closes its polygon");
    if (!SameNumbers(r.values, want)) PrintDiff(r.values, want);
  }

  // 5. Empty input -> empty array.
  {
    RenderResult r = CallRender(env, fn, {FakeNapiNewArray(env, {}), FakeNapiNewNumber(env, 0),
                                          FakeNapiNewNumber(env, 1.0)});
    Check(r.is_array && r.values.empty() && r.error.empty(), "empty points -> empty array");
  }

  // 6. Trailing partial point is ignored.
  {
    std::vector<double> with_tail = one_point;
    with_tail.push_back(999.0);
    with_tail.push_back(999.0);
    with_tail.push_back(999.0);
    RenderResult r = CallRender(env, fn, {FakeNapiNewArray(env, with_tail), FakeNapiNewNumber(env, 0),
                                          FakeNapiNewNumber(env, 1.0)});
    Check(SameNumbers(r.values, DirectCore(one_point, 0, 1.0)), "trailing partial point ignored");
  }

  // 7. Out-of-range brush falls back to Pen; invalid size falls back to 1.0.
  {
    RenderResult r = CallRender(env, fn, {FakeNapiNewArray(env, one_point), FakeNapiNewNumber(env, 99),
                                          FakeNapiNewNumber(env, 1.0)});
    Check(SameNumbers(r.values, DirectCore(one_point, 0, 1.0)), "brush 99 clamps to Pen");
    r = CallRender(env, fn, {FakeNapiNewArray(env, one_point), FakeNapiNewNumber(env, -1),
                             FakeNapiNewNumber(env, 1.0)});
    Check(SameNumbers(r.values, DirectCore(one_point, 0, 1.0)), "brush -1 clamps to Pen");
    r = CallRender(env, fn, {FakeNapiNewArray(env, cursor_points), FakeNapiNewNumber(env, 2),
                             FakeNapiNewNumber(env, 0.0)});
    Check(SameNumbers(r.values, DirectCore(cursor_points, 2, 1.0)), "size 0 falls back to 1.0");
    r = CallRender(env, fn, {FakeNapiNewArray(env, cursor_points), FakeNapiNewNumber(env, 2),
                             FakeNapiNewNumber(env, std::nan(""))});
    Check(SameNumbers(r.values, DirectCore(cursor_points, 2, 1.0)), "size NaN falls back to 1.0");
    r = CallRender(env, fn, {FakeNapiNewArray(env, one_point), FakeNapiNewNumber(env, 0),
                             FakeNapiNewNumber(env, 1000.0)});
    Check(SameNumbers(r.values, DirectCore(one_point, 0, 16.0)), "size clamps to 16.0");
  }

  // 8. Pressure is passed through to the core (which clamps to [0.06, 1.0]).
  {
    const std::vector<double> pressures = {0.0, 0.06, 0.5, 1.0, 1.5, -2.0};
    std::vector<double> pts;
    for (size_t i = 0; i < pressures.size(); ++i) {
      pts.push_back(50.0 + 40.0 * static_cast<double>(i));
      pts.push_back(100.0);
      pts.push_back(pressures[i]);
      pts.push_back(10.0 * static_cast<double>(i));
    }
    RenderResult r = CallRender(env, fn, {FakeNapiNewArray(env, pts), FakeNapiNewNumber(env, 0),
                                          FakeNapiNewNumber(env, 1.0)});
    Check(SameNumbers(r.values, DirectCore(pts, 0, 1.0)), "pressure edge values match core");
  }

  // 9. Invalid arguments raise TypeError instead of crashing.
  {
    RenderResult r = CallRender(env, fn, {FakeNapiNewNumber(env, 1.0), FakeNapiNewNumber(env, 0),
                                          FakeNapiNewNumber(env, 1.0)});
    Check(r.returned_null && r.error.find("points") != std::string::npos, "non-array points -> TypeError");
    r = CallRender(env, fn, {FakeNapiNewArray(env, one_point), FakeNapiNewNumber(env, 0)});
    Check(r.returned_null && r.error.find("3 arguments") != std::string::npos, "missing arg -> TypeError");
    r = CallRender(env, fn, {FakeNapiNewArray(env, one_point), FakeNapiNewNumber(env, 0),
                             FakeNapiNewNumber(env, 1.0), FakeNapiNewNumber(env, 2.0)});
    Check(r.is_array && !r.returned_null, "extra arguments are ignored");
    napi_value mixed = FakeNapiNewArrayWithBadSlot(env, one_point, 2);
    r = CallRender(env, fn, {mixed, FakeNapiNewNumber(env, 0), FakeNapiNewNumber(env, 1.0)});
    Check(r.returned_null && r.error.find("points") != std::string::npos, "non-number element -> TypeError");
    r = CallRender(env, fn, {FakeNapiNewArray(env, one_point), FakeNapiNewObject(env),
                             FakeNapiNewNumber(env, 1.0)});
    Check(r.returned_null && r.error.find("brush") != std::string::npos, "non-number brush -> TypeError");
    r = CallRender(env, fn, {FakeNapiNewArray(env, one_point), FakeNapiNewNumber(env, 0),
                             FakeNapiNewObject(env)});
    Check(r.returned_null && r.error.find("size") != std::string::npos, "non-number size -> TypeError");
  }

  FakeNapiDeleteEnv(env);
  std::printf("host_test: %d checks, %d failures\n", g_checks, g_failures);
  return g_failures == 0 ? 0 : 1;
}
