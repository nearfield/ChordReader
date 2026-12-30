// Loads the built bundle the way a host does and checks MIDI in = MIDI out.
#import <AudioToolbox/AudioToolbox.h>
#import <Cocoa/Cocoa.h>
#import <CoreMIDI/CoreMIDI.h>
#import <AudioToolbox/AUCocoaUIView.h>
#include "../src/Shared.h"
#include <random>
#include <sys/resource.h>
#include <vector>
static int bad = 0, total = 0;
#define CHECK(x) do { total++; if (!(x)) { bad++; printf("FAIL line %d: %s\n", __LINE__, #x); } } while (0)
using Msg = std::pair<uint32_t, std::vector<uint8_t>>;
static std::vector<Msg> got;
static size_t length(uint8_t s) { return s >= 0xf8 ? 1 : (s & 0xe0) == 0xc0 ? 2 : 3; }
static OSStatus onBytes(void*, const AudioTimeStamp*, UInt32, const MIDIPacketList* l)
{
	const MIDIPacket* p = &l->packet[0];
	for (UInt32 i = 0; i < l->numPackets; i++, p = MIDIPacketNext(p))
		for (size_t k = 0; k < p->length;) {
			size_t n = p->data[k] == 0xf0 ? p->length - k : p->data[k] < 0x80 ? p->length - k : length(p->data[k]);
			got.push_back({uint32_t(p->timeStamp), std::vector<uint8_t>(p->data + k, p->data + k + n)}); k += n;
		}
	return noErr;
}
static double cpu() { rusage u; getrusage(RUSAGE_SELF, &u); return u.ru_utime.tv_sec + u.ru_stime.tv_sec + (u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6; }
int main(int, char** argv)
{
	@autoreleasepool {
		NSBundle* bundle = [NSBundle bundleWithPath:@(argv[1])];
		CHECK([bundle load]);
		auto factory = (AudioComponentFactoryFunction)CFBundleGetFunctionPointerForName(CFBundleGetBundleWithIdentifier((__bridge CFStringRef)bundle.bundleIdentifier), CFSTR("ChordReaderFactory"));
		AudioComponentDescription d{'aumi', 'ChRd', 'SgSt', 0, 0};
		AudioComponent comp = AudioComponentRegister(&d, CFSTR("Sage Street: Chord Reader (test)"), 0x7fffffff, factory);
		AudioUnit au; CHECK(AudioComponentInstanceNew(comp, &au) == noErr);
		AUMIDIOutputCallbackStruct cb{onBytes, nullptr};
		CHECK(AudioUnitSetProperty(au, kAudioUnitProperty_MIDIOutputCallback, 0, 0, &cb, sizeof cb) == noErr);
		CHECK(AudioUnitInitialize(au) == noErr);
		AudioTimeStamp ts{}; ts.mFlags = kAudioTimeStampSampleTimeValid;
		std::vector<float> l(512), r(512);
		struct { AudioBufferList b; AudioBuffer more; } abl;
		auto render = [&] { abl.b.mNumberBuffers = 2; abl.b.mBuffers[0] = {1, 2048, l.data()}; abl.b.mBuffers[1] = {1, 2048, r.data()};
			AudioUnitRenderActionFlags f = 0; OSStatus e = AudioUnitRender(au, &f, &ts, 0, 512, &abl.b); ts.mSampleTime += 512; return e; };

		// Every kind of channel message, random order and offsets, dense bursts.
		std::mt19937 rng(3); bool same = true;
		for (int block = 0; block < 5000; block++) {
			std::vector<Msg> sent; got.clear(); uint32_t at = 0;
			const int n = block % 50 == 0 ? 2500 : int(rng() % 12);
			for (int i = 0; i < n; i++) {
				at = std::min(511u, at + uint32_t(rng() % (n > 100 ? 2 : 60)));
				const uint8_t s = uint8_t(0x80 | (rng() % 7) << 4 | (rng() & 15));
				std::vector<uint8_t> m{s, uint8_t(rng() & 127)}; if (length(s) == 3) m.push_back(rng() & 127);
				CHECK(MusicDeviceMIDIEvent(au, m[0], m[1], m.size() > 2 ? m[2] : 0, at) == noErr); sent.push_back({at, m});
			}
			render();
			if (got != sent && same) {
				same = false;
				size_t k = 0; while (k < got.size() && k < sent.size() && got[k] == sent[k]) k++;
				printf("block %d: sent %zu, got %zu, first difference at %zu\n", block, sent.size(), got.size(), k);
				for (auto* v : {&sent, &got}) { for (size_t i = k; i < std::min(k + 3, v->size()); i++) { printf("  @%u", (*v)[i].first); for (int b : (*v)[i].second) printf(" %02x", b); } puts(""); }
			}
		}
		CHECK(same);
		for (int ch = 0; ch < 16; ch++) MusicDeviceMIDIEvent(au, 0xb0 | ch, 123, 0, 0);
		render();
		// System exclusive of awkward lengths.
		for (int n : {0, 1, 5, 6, 7, 12, 13, 300}) {
			std::vector<uint8_t> x{0xf0}; for (int i = 0; i < n; i++) x.push_back(i & 127); x.push_back(0xf7);
			got.clear(); CHECK(MusicDeviceSysEx(au, x.data(), UInt32(x.size())) == noErr); render();
			std::vector<uint8_t> y; for (auto& g : got) y.insert(y.end(), g.second.begin(), g.second.end()); CHECK(x == y);
		}
		// Silence, always.
		std::fill(l.begin(), l.end(), 1.f); CHECK(render() == noErr); CHECK(*std::max_element(l.begin(), l.end()) == 0);

		// What the view reads.
		auto shown = [&](int waitMs) { usleep(waitMs * 1000); chord::Snapshot s; UInt32 z = sizeof s; AudioUnitGetProperty(au, chord::kSnapshotProperty, 0, 0, &s, &z); return chord::name(s.at(chord::now())).text(); };
		usleep(200000);
		for (int n : {54, 57, 62}) MusicDeviceMIDIEvent(au, 0x90, n, 90, 0);
		render(); CHECK(shown(130) == "D/F♯");
		for (int n : {54, 57, 62}) MusicDeviceMIDIEvent(au, 0x90, n, 0, 0);
		render(); CHECK(shown(300) == "D/F♯");
		MusicDeviceMIDIEvent(au, 0x90, 60, 90, 0); MusicDeviceMIDIEvent(au, 0x91, 60, 90, 0); MusicDeviceMIDIEvent(au, 0x90, 64, 90, 0); MusicDeviceMIDIEvent(au, 0x90, 67, 90, 0); MusicDeviceMIDIEvent(au, 0x90, 60, 0, 0);
		render(); CHECK(shown(300) == "C"); // still held on the other channel

		// State keeps the window size.
		chord::ViewSize v{700, 300}; CHECK(AudioUnitSetProperty(au, chord::kViewSizeProperty, 0, 0, &v, sizeof v) == noErr);
		CFPropertyListRef state; UInt32 z = sizeof state; CHECK(AudioUnitGetProperty(au, kAudioUnitProperty_ClassInfo, 0, 0, &state, &z) == noErr);
		v = {300, 200}; AudioUnitSetProperty(au, chord::kViewSizeProperty, 0, 0, &v, sizeof v);
		CHECK(AudioUnitSetProperty(au, kAudioUnitProperty_ClassInfo, 0, 0, &state, sizeof state) == noErr);
		z = sizeof v; AudioUnitGetProperty(au, chord::kViewSizeProperty, 0, 0, &v, &z); CHECK(v.width == 700 && v.height == 300);

		// The view goes away cleanly.
		AudioUnitCocoaViewInfo info; z = sizeof info; CHECK(AudioUnitGetProperty(au, kAudioUnitProperty_CocoaUI, 0, 0, &info, &z) == noErr);
		[NSApplication sharedApplication]; __weak NSView* weak;
		@autoreleasepool {
			id<AUCocoaUIBase> f = [[NSClassFromString((__bridge NSString*)info.mCocoaAUViewClass[0]) alloc] init];
			NSView* view = [f uiViewForAudioUnit:au withSize:NSZeroSize]; weak = view; CHECK(view.frame.size.width == 700);
			NSWindow* w = [[NSWindow alloc] initWithContentRect:view.frame styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO]; w.releasedWhenClosed = NO;
			w.contentView = view; [w orderBack:nil];
			[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.5]];
			CHECK([view.accessibilityValue isEqual:@"C"]);
			const double a = cpu(); [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:3]]; printf("open window, idle: %.2f%% of one core\n", (cpu() - a) / 3 * 100);
			w.contentView = [NSView new]; [w close];
		}
		[NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]]; CHECK(weak == nil);
		const double a = cpu(); for (int i = 0; i < 200000; i++) render(); printf("audio thread: %.0f ns per buffer without events\n", (cpu() - a) / 200000 * 1e9);
		AudioUnitUninitialize(au); AudioComponentInstanceDispose(au);

		// Universal packets, MIDI 2.0 resolution kept bit for bit.
		CHECK(AudioComponentInstanceNew(comp, &au) == noErr);
		SInt32 proto = kMIDIProtocol_2_0; CHECK(AudioUnitSetProperty(au, kAudioUnitProperty_HostMIDIProtocol, 0, 0, &proto, 4) == noErr);
		proto = 0; z = 4; AudioUnitGetProperty(au, kAudioUnitProperty_AudioUnitMIDIProtocol, 0, 0, &proto, &z); CHECK(proto == kMIDIProtocol_2_0);
		__block std::vector<uint32_t> words; __block std::vector<uint64_t> times;
		AUMIDIEventListBlock block = ^OSStatus(AUEventSampleTime, uint8_t, const struct MIDIEventList* list) {
			const MIDIEventPacket* p = &list->packet[0];
			for (UInt32 i = 0; i < list->numPackets; i++, p = MIDIEventPacketNext(p)) { times.push_back(p->timeStamp); words.insert(words.end(), p->words, p->words + p->wordCount); }
			return noErr; };
		CHECK(AudioUnitSetProperty(au, kAudioUnitProperty_MIDIOutputEventListCallback, 0, 0, &block, sizeof block) == noErr);
		CHECK(AudioUnitInitialize(au) == noErr);
		std::vector<uint32_t> in; uint8_t mem[4096]; auto* list = (struct MIDIEventList*)mem; auto* p = MIDIEventListInit(list, kMIDIProtocol_2_0);
		for (uint32_t n : {57u, 60u, 64u}) { uint32_t w[2] = {0x40900000u | n << 8, 0xBEEF0123u + n}; in.insert(in.end(), w, w + 2); p = MIDIEventListAdd(list, sizeof mem, p, n, 2, w); }
		CHECK(MusicDeviceMIDIEventList(au, 0, list) == noErr); render();
		CHECK(words == in); CHECK(times.size() == 3 && times[0] == 57); CHECK(shown(130) == "Am");
		AudioUnitUninitialize(au); AudioComponentInstanceDispose(au);

		// A host that speaks MIDI 1.0 in universal packets.
		CHECK(AudioComponentInstanceNew(comp, &au) == noErr);
		proto = kMIDIProtocol_1_0; AudioUnitSetProperty(au, kAudioUnitProperty_HostMIDIProtocol, 0, 0, &proto, 4);
		CHECK(AudioUnitSetProperty(au, kAudioUnitProperty_MIDIOutputEventListCallback, 0, 0, &block, sizeof block) == noErr);
		CHECK(AudioUnitInitialize(au) == noErr);
		in.clear(); words.clear(); times.clear(); p = MIDIEventListInit(list, kMIDIProtocol_1_0);
		for (uint32_t w : {0x20903C40u, 0x20C50700u, 0x20D53300u, 0x20E51122u, 0x20803C00u}) { in.push_back(w); p = MIDIEventListAdd(list, sizeof mem, p, 9, 1, &w); }
		CHECK(MusicDeviceMIDIEventList(au, 0, list) == noErr); render();
		CHECK(words == in); CHECK(!times.empty() && times[0] == 9);
		AudioUnitUninitialize(au); AudioComponentInstanceDispose(au);
		printf("host: %d checks, %d failed\n", total, bad);
	}
	return bad != 0;
}
