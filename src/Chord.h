// Chord naming. Pure functions over a set of held keys; runs on the UI thread only.
#pragma once
#include <array>
#include <bit>
#include <cstdint>
#include <string>

namespace chord {

struct Keys {
	uint64_t lo = 0, hi = 0;
	bool operator==(const Keys&) const = default;
	bool empty() const { return !(lo | hi); }
	int count() const { return std::popcount(lo) + std::popcount(hi); }
	int lowest() const { return lo ? std::countr_zero(lo) : hi ? 64 + std::countr_zero(hi) : -1; }
	bool has(int n) const { return ((n < 64 ? lo >> n : hi >> (n - 64)) & 1) != 0; }
	void set(int n) { (n < 64 ? lo : hi) |= 1ull << (n & 63); }
	void clear(int n) { (n < 64 ? lo : hi) &= ~(1ull << (n & 63)); }
	Keys operator|(Keys o) const { return {lo | o.lo, hi | o.hi}; }
	Keys operator&(Keys o) const { return {lo & o.lo, hi & o.hi}; }
	unsigned pitchClasses() const
	{
		unsigned p = 0;
		for (int n = 0; n < 128; n++)
			if (has(n)) p |= 1u << (n % 12);
		return p;
	}
};

// What is drawn: a root, an optional quality and an optional bass note.
struct Name {
	std::string root, quality, bass;
	bool operator==(const Name&) const = default;
	bool empty() const { return root.empty(); }
	std::string text() const { return root + quality + (bass.empty() ? "" : "/" + bass); }
};

struct Reading {
	float cost = 99;
	std::string quality;
	bool minorish = false; // spelled like a minor key: C♯m rather than D♭m
	bool sixth = false;
	bool flatFifth = false;
};

// Reads a set of intervals above a root. Bit 0 is the root and must be set.
// Lower cost means a more ordinary name for the same notes.
inline Reading read(unsigned s)
{
	auto h = [s](int i) { return (s >> i & 1) != 0; };
	Reading r;
	float c = 0;
	const bool major = h(4), minor = h(3) && !major;
	const bool dom = h(10), maj7 = h(11), fifth = h(7);
	bool sus4 = false, sus2 = false, dim = false, aug = false, power = false, b5 = false;
	bool usedFlat13 = false, usedSharp11 = false;

	if (major) {
		if (fifth) {
		} else if (h(8) && !h(9)) {
			aug = true, usedFlat13 = true, c += dom ? 1.0f : 1.2f;
		} else if (h(6)) {
			if (dom && !h(2) && !h(9)) b5 = true, usedSharp11 = true, c += 1.8f;
			else if (dom || maj7) c += 0.8f;
			else b5 = true, usedSharp11 = true, c += 4;
		} else c += 0.6f;
	} else if (minor) {
		if (fifth) {
		} else if (h(6)) dim = true, usedSharp11 = true, c += dom ? 0.8f : 1.0f;
		else c += 0.7f;
	} else if (h(5)) {
		sus4 = true, c += fifth ? 1.2f : dom ? 1.9f : 5;
	} else if (h(2)) {
		sus2 = true, c += (fifth ? 1.4f : 6) + (dom || maj7 ? 1 : 0);
	} else {
		power = true, c += fifth ? (s == 0x81u ? 1 : 4) : 6;
	}

	const bool dim7 = dim && h(9) && !dom && !maj7;
	const bool six = h(9) && !dom && !maj7 && !dim7;
	const bool seventh = dom || maj7;
	if (dom) c += 0.3f;
	if (maj7) c += dom ? 6 : 0.3f;
	if (maj7 && minor) c += dim ? 2.5f : 0.8f;
	if (dim7) c -= 0.2f;
	if (six) c += (minor ? 0.9f : 0.5f) + (fifth ? 0 : 2) + (sus4 || sus2 ? 1 : 0) + (aug ? 3 : 0);

	const bool nine = h(2) && !sus2, eleven = h(5) && !sus4, thirteen = h(9) && seventh;
	std::string alt;
	auto alter = [&alt](const char* t) { alt += (alt.empty() ? "" : ",") + std::string(t); };
	if (nine) c += seventh ? 0.4f : six ? 0.6f : 0.8f;
	if (eleven) c += minor ? (seventh ? 0.5f : 1.4f) : 2;
	if (thirteen) c += dom && !minor ? 0.6f : 0.9f;

	if (b5) alter("♭5");
	if (aug && seventh) alter("♯5");
	if (h(1)) alter("♭9"), c += dom && !minor ? 0.8f : 4;
	if (h(3) && major) alter("♯9"), c += dom ? 0.9f : 5;
	if (h(6) && !usedSharp11) {
		if (seventh || six || nine) alter("♯11");
		c += minor || sus4 || sus2 ? 3 : seventh ? 0.8f : 1.8f;
	}
	if (h(8) && !usedFlat13) {
		alter(seventh ? "♭13" : "♭6");
		c += dom && !minor ? 0.9f : 3;
	}

	std::string q;
	const bool stacked = !seventh && !six && !dim7;
	if (minor && !dim) q = "m";
	if (dim7) q = "dim7";
	else if (dim && !dom) q = "dim";
	else if (dim) q = "m";
	if (aug && !seventh) q = "aug";
	if (seventh) {
		std::string number = thirteen && !(minor && !nine) ? "13" : nine && eleven ? "11" : nine ? "9" : "7";
		if (maj7) q += (minor ? "(maj" + number + ")" : "maj" + number);
		else q += number;
		if (dim && dom) q += "♭5";
		if (eleven && number != "11") alter("11");
		if (thirteen && number != "13") alter("13");
	} else if (six) {
		q += nine ? "6/9" : "6";
		if (eleven) alter("11");
	} else if (dim7) {
		if (nine) alter("9");
		if (eleven) alter("11");
	}
	if (sus4) q += "sus4";
	if (sus2) q += "sus2";
	if (power) q += fifth ? (stacked ? "5" : "") : "";
	if (stacked) {
		std::string add;
		if (nine) add = "add9";
		if (eleven) add += add.empty() ? "add11" : ",11";
		if (h(6) && !usedSharp11 && !nine) add += add.empty() ? "add♯11" : ",♯11";
		if (!add.empty()) q += q.empty() ? add : "(" + add + ")";
	}
	if (!alt.empty()) q += "(" + alt + ")";

	r.cost = c, r.quality = q, r.minorish = minor, r.sixth = six, r.flatFifth = dim;
	return r;
}

inline const char* plainName(int pc)
{
	static const char* n[] = {"C", "D♭", "D", "E♭", "E", "F", "F♯", "G", "A♭", "A", "B♭", "B"};
	return n[pc];
}
inline std::string rootName(int pc, const Reading& r)
{
	if (r.minorish) {
		if (pc == 1) return "C♯";
		if (pc == 8) return "G♯";
		if (pc == 3 && r.flatFifth) return "D♯";
	}
	return plainName(pc);
}

// Spells a bass note by its degree above the root, so D/F♯ and D♭/F, never D/G♭.
inline std::string bassName(const std::string& root, int rootPc, int bassPc, const Reading& r)
{
	static const int pcOf[] = {0, 2, 4, 5, 7, 9, 11};
	const int iv = (bassPc - rootPc + 12) % 12;
	int degree[] = {0, 1, 1, 2, 2, 3, r.flatFifth ? 4 : 3, 4, 5, 5, 6, 6};
	if (iv == 6 && r.quality.find("♭5") != std::string::npos) degree[6] = 4;
	if (iv == 8 && (r.quality.find("♯5") != std::string::npos || r.quality.starts_with("aug"))) degree[8] = 4;
	if (iv == 9 && r.quality.starts_with("dim7")) degree[9] = 6;
	if (iv == 3 && !r.minorish) degree[3] = 1;
	static const char letters[] = "CDEFGAB";
	const int first = int(std::string("CDEFGAB").find(root[0]));
	const int letter = (first + degree[iv]) % 7;
	const int off = (bassPc - pcOf[letter] + 18) % 12 - 6;
	const char natural = letters[letter];
	if (off == 0) return {natural};
	if (off == 1 && natural != 'E' && natural != 'B') return std::string{natural} + "♯";
	if (off == -1 && natural != 'C' && natural != 'F') return std::string{natural} + "♭";
	return plainName(bassPc);
}

inline Name name(Keys keys)
{
	const int low = keys.lowest();
	if (low < 0) return {};
	const unsigned pcs = keys.pitchClasses();
	const int bass = low % 12, size = std::popcount(pcs);
	if (size == 1) return {plainName(bass), "", ""};

	auto rotate = [](unsigned p, int root) { return ((p >> root) | (p << (12 - root))) & 0xfffu; };
	Reading best;
	int root = -1;
	auto consider = [&](const Reading& r, float extra, int pc) {
		if (r.cost + extra < best.cost - 0.001f) best = r, best.cost += extra, root = pc;
	};
	// The bass is tried first so that it wins ties.
	for (int k = 0; k < 12; k++) {
		const int pc = (bass + k) % 12;
		if (!(pcs >> pc & 1)) continue;
		const unsigned s = rotate(pcs, pc);
		const Reading r = read(s);
		if (k == 0) {
			consider(r, 0, pc);
			continue;
		}
		const int iv = 12 - k; // bass above this root
		const bool triadTone = iv == 7 || iv == 4 || (iv == 3 && !(s >> 4 & 1)) || (iv == 6 && r.flatFifth) || (iv == 8 && r.quality.starts_with("aug"));
		consider(r, (triadTone ? 1.5f : iv == 10 || iv == 11 ? 2.0f : 2.5f) + (r.sixth ? 0.5f : 0), pc);
	}
	// A complete chord over a bass note that belongs to none of its tones: C/D, F/G.
	Keys upper = keys;
	for (int n = bass; n < 128; n += 12) upper.clear(n);
	const unsigned over = upper.pitchClasses();
	if (std::popcount(over) >= 3)
		for (int k = 1; k < 12; k++) {
			const int pc = (bass + k) % 12;
			if (!(over >> pc & 1)) continue;
			const unsigned s = rotate(over, pc);
			const bool triad = s == 0x91u || s == 0x89u;
			if (triad || std::popcount(over) >= 4) consider(read(s), triad ? 2.4f : 2.8f, pc);
		}

	// Two notes that imply no chord, or a small cluster: name the notes, bottom up.
	if (best.cost > 5.5f && size <= 4) {
		std::string t;
		unsigned seen = 0;
		for (int n = low; n < 128; n++)
			if (keys.has(n) && !(seen >> (n % 12) & 1)) {
				seen |= 1u << (n % 12);
				t += (t.empty() ? "" : "–") + std::string(plainName(n % 12));
			}
		return {t, "", ""};
	}
	Name out{rootName(root, best), best.quality, ""};
	if (root != bass) out.bass = bassName(out.root, root, bass, best);
	return out;
}

} // namespace chord
