#import "InkEngineBridge.h"

#include <cmath>
#include <vector>

// Shared core compiled straight from ../../android/core (see project.yml -> SharedCore).
#include "ink_core.hpp"

NSData *MNInkBuildStrokeCommands(const double *points,
                                 NSUInteger pointCount,
                                 int32_t brush,
                                 double size) {
    mathnote::ink::Stroke stroke;
    int brushValue = brush;
    if (brushValue < 0 || brushValue > 3) brushValue = 0;
    stroke.brush = static_cast<mathnote::ink::Brush>(brushValue);
    stroke.size = (std::isfinite(size) && size > 0.0) ? size : 1.0;

    if (points != nullptr && pointCount > 0) {
        stroke.points.reserve(pointCount);
        for (NSUInteger i = 0; i < pointCount; i++) {
            const double *p = points + i * 4;
            if (!std::isfinite(p[0]) || !std::isfinite(p[1])) continue;
            const double pressure = std::isfinite(p[2]) ? p[2] : 0.5;
            const double timestamp = std::isfinite(p[3]) ? p[3] : 0.0;
            stroke.points.push_back({p[0], p[1], pressure, timestamp});
        }
    }

    const auto commands = mathnote::ink::buildStrokeCommands(stroke);
    std::vector<MNInkCommand> packed;
    packed.reserve(commands.size());
    for (const auto &command : commands) {
        MNInkCommand value;
        value.type = static_cast<int32_t>(command.type);
        for (int i = 0; i < 4; i++) value.values[i] = command.values[i];
        packed.push_back(value);
    }
    return [NSData dataWithBytes:packed.data() length:packed.size() * sizeof(MNInkCommand)];
}
