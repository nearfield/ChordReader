#include "../src/Settle.h"
#include <algorithm>
#include <cstdio>
#include <random>
#include <vector>
using namespace chord;
struct E { double t; int n; bool on; };
static int bad = 0, total = 0;
// Replays events and samples the display every millisecond, as the view would.
static std::vector<std::string> show(std::vector<E> ev)
{
	std::stable_sort(ev.begin(), ev.end(), [](auto& a, auto& b) { return a.t < b.t; });
	Settle s; std::vector<std::string> out; size_t i = 0;
	const double end = ev.back().t + 500;
	for (double t = 0; t < end; t += 1) {
		for (; i < ev.size() && ev[i].t <= t; i++) { int64_t at = int64_t((ev[i].t + 1000) * ms); ev[i].on ? s.noteOn(ev[i].n, at) : s.noteOff(ev[i].n, at); }
		auto n = name(s.snapshot().at(int64_t((t + 1000) * ms))).text();
		if (!n.empty() && (out.empty() || out.back() != n)) out.push_back(n);
	}
	return out;
}
static void is(const char* what, std::vector<E> ev, std::vector<std::string> want)
{
	total++; auto got = show(ev);
	if (got != want) { bad++; printf("FAIL %s:", what); for (auto& g : got) printf(" %s", g.c_str()); puts(""); }
}
static std::vector<E> chordAt(std::vector<int> n, double on, double off, double spreadOn = 0, double spreadOff = 0)
{
	std::vector<E> e; int k = 0;
	for (int x : n) { e.push_back({on + k * spreadOn, x, true}); e.push_back({off + k * spreadOff, x, false}); k++; }
	return e;
}
static std::vector<E> join(std::initializer_list<std::vector<E>> l) { std::vector<E> r; for (auto& v : l) r.insert(r.end(), v.begin(), v.end()); return r; }
int main()
{
	is("uneven strike", chordAt({48,64,67,71}, 0, 500, 12), {"Cmaj7"});
	is("uneven release keeps the chord", chordAt({48,64,67,71}, 0, 500, 5, 40), {"Cmaj7"});
	is("slow release", chordAt({48,52,55}, 0, 500, 5, 150), {"C"});
	is("staccato", chordAt({48,52,55}, 0, 15, 4, 1), {"C"});
	is("hands off, chord stays", chordAt({45,48,52}, 0, 300), {"Am"});
	is("clean change", join({chordAt({48,52,55}, 0, 400), chordAt({53,57,60}, 420, 900)}), {"C", "F"});
	is("overlapping change", join({chordAt({48,52,55}, 0, 450, 5, 10), chordAt({53,57,60}, 410, 900, 6)}), {"C", "F"});
	is("common tone held", {{0,48,1},{3,52,1},{5,55,1},{400,52,0},{405,55,0},{408,53,1},{415,57,1},{900,48,0},{900,53,0},{900,57,0}}, {"C", "F/C"});
	is("finger lifted on purpose", {{0,48,1},{0,52,1},{0,55,1},{0,59,1},{500,59,0},{1500,48,0},{1500,52,0},{1500,55,0}}, {"Cmaj7", "C"});
	is("added tension", {{0,48,1},{0,52,1},{0,55,1},{500,62,1},{1500,48,0},{1500,52,0},{1500,55,0},{1500,62,0}}, {"C", "Cadd9"});
	is("legato melody", {{0,60,1},{200,62,1},{215,60,0},{400,64,1},{430,62,0},{700,64,0}}, {"C", "D", "E"});
	is("retrigger", join({chordAt({48,52,55}, 0, 190), chordAt({48,52,55}, 200, 390), chordAt({48,52,55}, 400, 590)}), {"C"});
	is("octave bass then chord", {{0,36,1},{4,48,1},{18,64,1},{22,67,1},{25,70,1},{600,36,0},{610,48,0},{612,64,0},{640,67,0},{690,70,0}}, {"C7"});

	// Human playing: random spreads, gaps and overlaps must never show a third name.
	std::mt19937 rng(7);
	auto u = [&](double a, double b) { return std::uniform_real_distribution<double>(a, b)(rng); };
	const std::vector<std::pair<std::vector<int>, std::string>> set = {{{48,64,67,71},"Cmaj7"},{{45,60,64,67},"Am7"},{{50,60,65,69},"Dm7"},{{43,59,65,69},"G9"},{{53,60,64,69},"Fmaj7"},{{40,59,62,67},"Em7"},{{54,57,62},"D/F♯"}};
	int flicker = 0; const int runs = 4000;
	for (int r = 0; r < runs; r++) {
		std::vector<E> ev; std::vector<std::string> want; double t = 0; int prev = -1;
		std::vector<double> starts;
		for (int c = 0; c < 6; c++) {
			int k; do k = int(rng() % set.size()); while (k == prev); prev = k;
			const double next = t + u(350, 900), gap = u(-35, 60); // up to 35 ms of legato overlap
			for (int n : set[k].first) { ev.push_back({t + u(0, 24), n, true}); }
			for (int n : set[k].first) { double off = next - gap + u(-20, 0);
				if (std::count(set[k].first.begin(), set[k].first.end(), n)) ev.push_back({off, n, false}); }
			want.push_back(set[k].second); t = next;
		}
		// a common key cannot be struck again before it is lifted
		std::stable_sort(ev.begin(), ev.end(), [](auto& a, auto& b) { return a.t < b.t; });
		std::vector<E> clean; bool down[128] = {}; int owed[128] = {};
		for (auto& e : ev) { if (e.on) { if (down[e.n]) { clean.push_back({e.t, e.n, false}); owed[e.n]++; } down[e.n] = true; clean.push_back(e); } else if (owed[e.n]) owed[e.n]--; else { down[e.n] = false; clean.push_back(e); } }
		if (show(clean) != want) { if (++flicker <= 3) { printf("random %d:", r); for (auto& s : show(clean)) printf(" %s", s.c_str()); printf("  want"); for (auto& s : want) printf(" %s", s.c_str()); puts(""); } }
	}
	total++; if (flicker) bad++;
	printf("random performances: %d of %d showed an extra name\n", flicker, runs);
	printf("settle: %d checks, %d failed\n", total, bad);
	return bad != 0;
}
