#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Command types emitted by the shared C++ ink core (`android/core/ink_core.hpp`).
typedef NS_ENUM(int32_t, MNInkCommandType) {
    MNInkCommandTypeMoveTo = 1,
    MNInkCommandTypeLineTo = 2,
    MNInkCommandTypeClose = 3,
    MNInkCommandTypeCircle = 4,
    MNInkCommandTypeRect = 5,
};

/// One flat drawing command produced by `mathnote::ink::buildStrokeCommands`.
/// Layout: int32 type + 4 doubles (same values as the C++ `Command`).
/// - MoveTo / LineTo: values[0] = x, values[1] = y
/// - Close: no values
/// - Circle: values[0] = cx, values[1] = cy, values[2] = radius
/// - Rect: values[0] = x, values[1] = y, values[2] = width, values[3] = height
typedef struct {
    int32_t type;
    double values[4];
} MNInkCommand;

/// Runs the shared C++ ink core on one stroke and returns its geometry commands.
///
/// @param points     Packed points, 4 doubles per point: x, y, pressure, timestamp (document coordinates).
/// @param pointCount Number of points in `points`.
/// @param brush      `mathnote::ink::Brush` raw value: 0 pen, 1 ballpoint, 2 fountain, 3 highlighter.
/// @param size       Stroke size multiplier stored on the stroke.
/// @return NSData holding a contiguous array of `MNInkCommand`
///         (`data.length / sizeof(MNInkCommand)` commands). Never nil.
FOUNDATION_EXPORT NSData *MNInkBuildStrokeCommands(const double * _Nullable points,
                                                   NSUInteger pointCount,
                                                   int32_t brush,
                                                   double size);

NS_ASSUME_NONNULL_END
