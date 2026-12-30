// A virtual keyboard for trying the plug-in in a host. Plays chords with human
// timing. usage: play "48 52 55" "45 60 64 67" ... [-hold ms] [-wait ms] [-spread ms]
#import <CoreMIDI/CoreMIDI.h>
#import <Foundation/Foundation.h>
#include <algorithm>
#include <random>
#include <vector>
static MIDIEndpointRef source;
static void send(uint8_t s, uint8_t n, uint8_t v)
{
	MIDIPacketList l; Byte b[] = {s, n, v}; MIDIPacketListAdd(&l, sizeof l, MIDIPacketListInit(&l), 0, 3, b); MIDIReceived(source, &l);
}
int main(int c, char** v)
{
	@autoreleasepool {
		std::vector<std::vector<int>> chords; int hold = 900, wait = 1500, spread = 22;
		for (int i = 1; i < c; i++) {
			if (!strcmp(v[i], "-hold")) hold = atoi(v[++i]);
			else if (!strcmp(v[i], "-wait")) wait = atoi(v[++i]);
			else if (!strcmp(v[i], "-spread")) spread = atoi(v[++i]);
			else { std::vector<int> n; for (NSString* s in [@(v[i]) componentsSeparatedByString:@" "]) n.push_back(s.intValue); chords.push_back(n); }
		}
		MIDIClientRef client; MIDIClientCreate(CFSTR("Chord Reader Test"), nullptr, nullptr, &client);
		MIDISourceCreate(client, CFSTR("Chord Reader Test"), &source);
		usleep(wait * 1000);
		std::mt19937 rng(5);
		for (auto& n : chords) {
			std::shuffle(n.begin(), n.end(), rng);
			for (int k : n) { send(0x90, k, 60 + rng() % 40); usleep(1000 * (spread ? rng() % (spread * 2 / std::max<int>(1, n.size()) + 1) : 0)); }
			usleep(hold * 1000);
			std::shuffle(n.begin(), n.end(), rng);
			for (int k : n) { send(0x80, k, 0); usleep(1000 * (rng() % 30)); }
			usleep(40000);
		}
		usleep(300000);
	}
}
