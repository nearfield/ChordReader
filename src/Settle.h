// Decides which held keys count as "the chord", despite fingers landing and
// lifting at slightly different times. Event driven: there is no timer. A
// decision that is still pending carries its own deadline, so a reader resolves
// it by comparing clocks.
#pragma once
#include "Chord.h"
#include <atomic>

namespace chord {

constexpr int64_t ms = 1'000'000;

struct Snapshot {
	Keys shown, pending;
	int64_t deadline = 0; // 0: nothing pending
	Keys at(int64_t now) const { return deadline && now >= deadline ? pending : shown; }
};

class Settle {
public:
	static constexpr int64_t kStrike = 30 * ms;   // fingers of one chord landing from silence
	static constexpr int64_t kLegato = 75 * ms;   // same, while older keys are still down
	static constexpr int64_t kLongest = 120 * ms; // a slow roll shows progress after this
	static constexpr int64_t kOverlap = 35 * ms;  // old keys leaving just after a change
	static constexpr int64_t kRecent = 300 * ms;
	static constexpr int64_t kLift = 180 * ms;    // a finger lifted out of a held chord

	void noteOn(int note, int64_t t)
	{
		advance(t);
		if (kind_ != Strike) {
			old_ = held_;
			first_ = t;
			kind_ = Strike;
		}
		old_.clear(note);
		held_.set(note);
		candidate_ = held_;
		last_ = t;
		const int64_t wait = old_.empty() ? kStrike : kLegato;
		deadline_ = std::min(t + wait, first_ + kLongest);
		if (deadline_ <= t) deadline_ = t + 1;
	}

	void noteOff(int note, int64_t t)
	{
		advance(t);
		if (!held_.has(note)) return;
		held_.clear(note);
		if (kind_ == Strike) {
			if (old_.has(note)) {
				old_.clear(note);
				candidate_.clear(note);
				// The last leftover of the previous chord is gone: no need to keep waiting.
				if (old_.empty()) deadline_ = std::min(deadline_, std::max(t + 1, last_ + kStrike));
			}
			return;
		}
		if (held_.empty()) { // hands off: the last chord stays
			kind_ = None;
			deadline_ = 0;
			return;
		}
		const bool leftover = old_.has(note) && t - last_ < kRecent;
		if (!leftover && std::popcount(held_.pitchClasses()) < 3) {
			kind_ = None;
			deadline_ = 0;
			return;
		}
		kind_ = Lift;
		candidate_ = held_;
		deadline_ = t + (leftover ? kOverlap : kLift);
	}

	void allOff(int64_t t)
	{
		advance(t);
		held_ = {}, old_ = {};
		if (kind_ == Lift) kind_ = None, deadline_ = 0;
	}

	Snapshot snapshot() const { return {shown_, kind_ == Strike ? struck() : candidate_, deadline_}; }

private:
	enum Kind { None, Strike, Lift };

	// A staccato chord may be released before its deadline; it still counts.
	Keys struck() const
	{
		if (held_.empty() || std::popcount(candidate_.pitchClasses()) >= 3) return candidate_;
		return held_;
	}
	void advance(int64_t t)
	{
		if (!deadline_ || t < deadline_) return;
		shown_ = kind_ == Strike ? struck() : candidate_;
		kind_ = None;
		deadline_ = 0;
	}

	Keys held_, old_, candidate_, shown_;
	int64_t first_ = 0, last_ = 0, deadline_ = 0;
	Kind kind_ = None;
};

// One writer (audio thread), any number of readers, no locks.
class Published {
public:
	void store(const Snapshot& s)
	{
		const uint32_t n = seq_.load(std::memory_order_relaxed);
		seq_.store(n + 1, std::memory_order_relaxed);
		std::atomic_thread_fence(std::memory_order_release);
		const uint64_t v[] = {s.shown.lo, s.shown.hi, s.pending.lo, s.pending.hi, uint64_t(s.deadline)};
		for (int i = 0; i < 5; i++) v_[i].store(v[i], std::memory_order_relaxed);
		seq_.store(n + 2, std::memory_order_release);
	}
	bool load(Snapshot& out) const
	{
		for (int tries = 0; tries < 8; tries++) {
			const uint32_t a = seq_.load(std::memory_order_acquire);
			uint64_t v[5];
			for (int i = 0; i < 5; i++) v[i] = v_[i].load(std::memory_order_relaxed);
			std::atomic_thread_fence(std::memory_order_acquire);
			if (!(a & 1) && a == seq_.load(std::memory_order_relaxed)) {
				out = {{v[0], v[1]}, {v[2], v[3]}, int64_t(v[4])};
				return true;
			}
		}
		return false;
	}

private:
	std::atomic<uint32_t> seq_{0};
	std::atomic<uint64_t> v_[5]{};
};

} // namespace chord
