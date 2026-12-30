#pragma once
#include "Settle.h"
#include <AudioToolbox/AudioToolbox.h>
#include <time.h>

namespace chord {
// Private properties shared by the unit and its view (global scope).
constexpr AudioUnitPropertyID kSnapshotProperty = 64001; // read: Snapshot
constexpr AudioUnitPropertyID kViewSizeProperty = 64002; // read/write: ViewSize
struct ViewSize {
	float width = 420, height = 256;
};
constexpr ViewSize kSmallest{280, 186}, kLargest{2400, 1600};
inline int64_t now() { return int64_t(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)); }
} // namespace chord
