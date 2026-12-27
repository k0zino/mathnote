// Host-side sanity test for the ObjC++ bridge (runs on macOS, no simulator needed):
//
//   cd ios && DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcrun clang++ -std=c++17 \
//     -fobjc-arc -framework Foundation -I../android/core -IMathNote/Ink \
//     MathNote/Ink/InkEngineBridge.mm ../android/core/ink_core.cpp Tests/BridgeHostTest.mm \
//     -o /Volumes/data/toolchains/ios/bin/bridge_host_test && /Volumes/data/toolchains/ios/bin/bridge_host_test
#import <Foundation/Foundation.h>

#include <cmath>
#include <cstdio>
#include <cstring>
#include <vector>

#include "ink_core.hpp"
#include "InkEngineBridge.h"

static int failures = 0;

#define CHECK(condition, message)                                        \
    do {                                                                 \
        if (!(condition)) {                                              \
            std::fprintf(stderr, "FAIL: %s (%s:%d)\n", message, __FILE__, __LINE__); \
            failures++;                                                  \
        }                                                                \
    } while (0)

static std::vector<double> pack(const std::vector<mathnote::ink::Point> &points) {
    std::vector<double> out;
    out.reserve(points.size() * 4);
    for (const auto &p : points) {
        out.push_back(p.x);
        out.push_back(p.y);
        out.push_back(p.pressure);
        out.push_back(p.timestamp);
    }
    return out;
}

static std::vector<MNInkCommand> bridge(const std::vector<mathnote::ink::Point> &points,
                                        int brush, double size) {
    auto packed = pack(points);
    NSData *data = MNInkBuildStrokeCommands(packed.empty() ? nullptr : packed.data(),
                                            packed.size() / 4, brush, size);
    CHECK(data != nil, "bridge returned nil data");
    CHECK(data.length % sizeof(MNInkCommand) == 0, "data length is a multiple of command size");
    std::vector<MNInkCommand> result(data.length / sizeof(MNInkCommand));
    if (!result.empty()) {
        std::memcpy(result.data(), data.bytes, data.length);
    }
    return result;
}

int main() {
    using mathnote::ink::Brush;
    using mathnote::ink::CommandType;

    const std::vector<mathnote::ink::Point> sample = {
        {20, 30, 0.05, 0}, {80, 100, 0.4, 8}, {160, 50, 1, 16}, {220, 130, 0.65, 24}};

    // 1. Every brush matches the direct C++ core output command-for-command.
    for (int brush = 0; brush <= 3; brush++) {
        const auto direct = mathnote::ink::buildStrokeCommands(
            {sample, static_cast<Brush>(brush), 1.0});
        const auto viaBridge = bridge(sample, brush, 1.0);
        CHECK(direct.size() == viaBridge.size(), "command count matches shared core");
        CHECK(!viaBridge.empty(), "sample stroke produces commands");
        for (size_t i = 0; i < direct.size() && i < viaBridge.size(); i++) {
            CHECK(viaBridge[i].type == static_cast<int32_t>(direct[i].type), "command type matches");
            for (int v = 0; v < 4; v++) {
                CHECK(viaBridge[i].values[v] == direct[i].values[v], "command value matches");
            }
        }
        CHECK(viaBridge.front().type == static_cast<int32_t>(CommandType::MoveTo), "starts with MoveTo");
        CHECK(viaBridge.back().type == static_cast<int32_t>(
                  brush == 3 ? CommandType::Close : CommandType::Circle), "expected trailing command");
    }

    // 2. Pen outline: MoveTo, LineTo..., Close, then exactly two round caps.
    {
        const auto pen = bridge(sample, 0, 1.0);
        int caps = 0, closes = 0, moveTos = 0;
        for (const auto &c : pen) {
            if (c.type == static_cast<int32_t>(CommandType::Circle)) caps++;
            if (c.type == static_cast<int32_t>(CommandType::Close)) closes++;
            if (c.type == static_cast<int32_t>(CommandType::MoveTo)) moveTos++;
            for (double v : c.values) CHECK(std::isfinite(v), "finite values");
        }
        CHECK(moveTos == 1 && closes == 1 && caps == 2, "pen has 1 MoveTo, 1 Close and 2 caps");
    }

    // 3. Highlighter: flat polygon without round caps; single dot is one vertical Rect.
    {
        const auto highlighter = bridge(sample, 3, 1.0);
        for (const auto &c : highlighter) {
            CHECK(c.type != static_cast<int32_t>(CommandType::Circle), "highlighter has no round caps");
        }
        const auto dot = bridge({{50, 50, 0.5, 0}}, 3, 1.0);
        CHECK(dot.size() == 1, "highlighter dot is a single command");
        CHECK(dot.size() == 1 && dot[0].type == static_cast<int32_t>(CommandType::Rect), "dot is a Rect");
        if (dot.size() == 1) {
            CHECK(dot[0].values[0] == 49.0 && dot[0].values[1] == 43.0, "dot rect origin");
            CHECK(dot[0].values[2] == 2.0 && dot[0].values[3] == 14.0, "dot rect size");
        }
    }

    // 4. Single-point pen dot -> one Circle at the point with positive radius.
    {
        const auto dot = bridge({{40, 60, 0.8, 1}}, 0, 1.0);
        CHECK(dot.size() == 1 && dot[0].type == static_cast<int32_t>(CommandType::Circle), "pen dot is a Circle");
        if (dot.size() == 1) {
            CHECK(dot[0].values[0] == 40 && dot[0].values[1] == 60 && dot[0].values[2] > 0.2, "pen dot geometry");
        }
    }

    // 5. Size scales stroke widths (pressureToWidth * size inside the core).
    {
        const auto normal = bridge(sample, 0, 1.0);
        const auto thick = bridge(sample, 0, 2.0);
        CHECK(normal.size() == thick.size(), "size does not change command count");
        if (normal.size() > 1 && thick.size() > 1) {
            CHECK(thick[1].values[1] != normal[1].values[1], "size changes outline geometry");
        }
    }

    // 6. Degenerate inputs: empty stroke and NaN coordinates never crash and never emit junk.
    {
        const auto empty = bridge({}, 0, 1.0);
        CHECK(empty.empty(), "empty stroke emits no commands");
        const double nanPoints[8] = {NAN, 0, 0.5, 0, 10, 20, 0.5, 0};
        NSData *nanData = MNInkBuildStrokeCommands(nanPoints, 2, 1, 1.0);
        CHECK(nanData.length == sizeof(MNInkCommand), "NaN point is skipped, valid point remains a dot");
        CHECK(MNInkBuildStrokeCommands(nullptr, 0, 99, -5).length == 0, "bad brush + empty input is safe");
    }

    if (failures == 0) {
        std::printf("Bridge host test passed (all checks)\n");
        return 0;
    }
    std::fprintf(stderr, "%d check(s) failed\n", failures);
    return 1;
}
