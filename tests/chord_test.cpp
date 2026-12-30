#include "../src/Chord.h"
#include <cstdio>
#include <vector>
using namespace chord;
static int bad = 0, total = 0;
static std::string play(std::vector<int> n, int t = 0) { Keys k; for (int x : n) k.set(x + t); return name(k).text(); }
static void is(std::vector<int> n, const std::string& want)
{
	total++;
	auto got = play(n);
	if (got != want) { bad++; printf("FAIL {"); for (int x : n) printf("%d ", x); printf("} want %s got %s\n", want.c_str(), got.c_str()); }
}
int main()
{
	// Every quality on all twelve roots, in three registers and with a doubled bass.
	struct Q { std::vector<int> iv; const char* q; };
	const Q qs[] = {
		{{0}, ""}, {{0,4,7}, ""}, {{0,3,7}, "m"}, {{0,3,6}, "dim"}, {{0,4,8}, "aug"}, {{0,5,7}, "sus4"}, {{0,2,7}, "sus2"}, {{0,7}, "5"},
		{{0,4,7,9}, "6"}, {{0,3,7,9}, "m6"}, {{0,4,7,9,14}, "6/9"}, {{0,3,7,9,14}, "m6/9"},
		{{0,4,7,10}, "7"}, {{0,4,7,11}, "maj7"}, {{0,3,7,10}, "m7"}, {{0,3,7,11}, "m(maj7)"}, {{0,3,6,10}, "m7♭5"}, {{0,3,6,9}, "dim7"},
		{{0,5,7,10}, "7sus4"}, {{0,4,8,10}, "7(♯5)"}, {{0,4,6,10}, "7(♭5)"}, {{0,4,8,11}, "maj7(♯5)"},
		{{0,4,7,14}, "add9"}, {{0,3,7,14}, "m(add9)"}, {{0,3,7,17}, "m(add11)"}, {{0,4,7,18}, "add♯11"},
		{{0,4,7,10,14}, "9"}, {{0,4,7,11,14}, "maj9"}, {{0,3,7,10,14}, "m9"}, {{0,3,7,11,14}, "m(maj9)"}, {{0,5,7,10,14}, "9sus4"},
		{{0,4,7,10,13}, "7(♭9)"}, {{0,4,7,10,15}, "7(♯9)"}, {{0,4,7,10,18}, "7(♯11)"}, {{0,4,7,10,20}, "7(♭13)"},
		{{0,4,8,10,15}, "7(♯5,♯9)"}, {{0,4,7,10,13,20}, "7(♭9,♭13)"},
		{{0,3,7,10,17}, "m7(11)"}, {{0,3,7,10,14,17}, "m11"}, {{0,3,6,10,14}, "m9♭5"}, {{0,3,6,10,17}, "m7♭5(11)"},
		{{0,4,7,11,18}, "maj7(♯11)"}, {{0,4,7,11,14,18}, "maj9(♯11)"}, {{0,4,7,11,14,21}, "maj13"},
		{{0,4,7,10,14,18}, "9(♯11)"}, {{0,4,7,10,14,21}, "13"}, {{0,4,7,10,21}, "13"}, {{0,4,7,10,13,21}, "13(♭9)"}, {{0,4,7,10,14,18,21}, "13(♯11)"},
		{{0,5,7,10,14,21}, "13sus4"},
		// left out fifths
		{{0,4,10}, "7"}, {{0,4,11}, "maj7"}, {{0,3,10}, "m7"}, {{0,4,10,14}, "9"}, {{0,4,11,14}, "maj9"}, {{0,3,10,14}, "m9"}, {{0,4,10,14,21}, "13"}, {{0,4,10,21}, "13"}, {{0,3,10,14,17}, "m11"}, {{0,4,10,15}, "7(♯9)"}, {{0,4,10,13}, "7(♭9)"},
	};
	for (auto& q : qs)
		for (int r = 0; r < 12; r++)
			for (int oct : {36, 48, 60}) {
				total++;
				std::vector<int> n = q.iv; n.push_back(-12);
				for (auto v : {q.iv, n}) {
					auto got = play(v, r + oct);
					Keys k; for (int x : v) k.set(x + r + oct);
					auto nm = name(k);
					if (nm.quality != q.q || !nm.bass.empty()) { bad++; printf("FAIL root %d want *%s got %s\n", r, q.q, got.c_str()); break; }
				}
			}
	// Inversions keep the root on all twelve roots.
	const Q inv[] = {{{4,7,12}, ""}, {{7,12,16}, ""}, {{3,7,12}, "m"}, {{7,12,15}, "m"}, {{4,7,10,12}, "7"}, {{7,10,12,16}, "7"}, {{10,12,16,19}, "7"},
		{{4,7,11,12}, "maj7"}, {{11,12,16,19}, "maj7"}, {{3,7,10,12}, "m7"}, {{7,10,12,15}, "m7"}, {{10,12,15,19}, "m7"}, {{4,10,12,14}, "9"}, {{4,7,12,14}, "add9"}};
	for (auto& q : inv)
		for (int r = 0; r < 12; r++) {
			total++;
			Keys k; for (int x : q.iv) k.set(x + r + 48);
			auto nm = name(k);
			// a minor seventh over its third is a sixth chord, by design
			std::string want = q.q; bool sixth = want == "m7" && q.iv[0] == 3;
			if (sixth ? nm.quality != "6" || !nm.bass.empty() : nm.quality != want || nm.bass.empty()) { bad++; printf("FAIL inv root %d want *%s/x got %s\n", r, q.q, nm.text().c_str()); }
		}
	// Spelling and practical voicings.
	is({52,55,60}, "C/E"); is({55,60,64}, "C/G"); is({54,57,62}, "D/F♯"); is({49,57,64}, "A/C♯"); is({48,56,63}, "A♭/C"); is({53,61,68}, "D♭/F");
	is({46,60,64,67}, "C7/B♭"); is({47,60,64,67}, "Cmaj7/B"); is({48,54,57,62}, "D7/C"); is({44,52,59,64}, "E/G♯"); is({51,59,66}, "B/D♯");
	is({43,53,57,60}, "F/G"); is({50,60,64,67}, "C/D"); is({48,58,62,65}, "B♭/C"); is({41,55,60,64}, "C/F"); is({48,55,59,62}, "G/C");
	is({43,53,57,60,62}, "G9sus4"); is({45,55,59,62}, "G/A");
	is({48,52,57}, "Am/C"); is({55,57,60,64}, "Am7/G"); is({45,60,64,67}, "Am7"); is({48,57,64,67}, "C6");
	is({50,53,56,60}, "Dm7♭5"); is({53,56,60,62}, "Fm6"); is({49,52,56}, "C♯m"); is({56,59,63}, "G♯m"); is({51,54,58}, "E♭m"); is({58,61,65}, "B♭m"); is({54,57,61}, "F♯m");
	is({36,52,58,62,69}, "C13"); is({38,53,57,60,64}, "Dm9"); is({43,53,59,64}, "G13"); is({43,53,59,63}, "G7(♯5)");
	is({40,56,62,67}, "E7(♯9)"); is({45,49,52,56}, "Amaj7"); is({48,64}, "C"); is({57,60}, "Am"); is({60,62}, "C–D"); is({60,70}, "C–B♭");
	is({60,72,84}, "C"); is({61}, "D♭"); is({66}, "F♯"); is({}, "");
	// Never fail on anything: every pitch class set over every bass has a name.
	for (unsigned s = 1; s < 4096; s++) for (int b = 0; b < 12; b++) if (s >> b & 1) {
		Keys k; k.set(36 + b); for (int p = 0; p < 12; p++) if (s >> p & 1) k.set(60 + p);
		total++; if (name(k).empty()) bad++, printf("FAIL empty %x\n", s);
	}
	printf("chord: %d checks, %d failed\n", total, bad);
	return bad != 0;
}
