#include <AudioUnitSDK/AUBase.h>
#include <AudioUnitSDK/AUMIDIBase.h>
#include <AudioUnitSDK/AUPlugInDispatch.h>
#import <AudioToolbox/AUCocoaUIView.h>
#import <CoreMIDI/CoreMIDI.h>
#include <algorithm>
#include "Shared.h"
#import "ChordView.h"

// A MIDI processor that sends out exactly what comes in, and watches the keys.
class ChordReader final : public ausdk::AUBase, public ausdk::AUMIDIBase {
	// One incoming message, kept in the form in which it arrived.
	struct Item {
		uint32_t offset;
		uint8_t words; // 0: plain MIDI bytes, else the length of a universal packet
		uint8_t bytes;
		union {
			uint32_t word[4];
			uint8_t byte[16];
		};
	};
	static constexpr int kCapacity = 4096;
	static constexpr size_t kListBytes = 32768;

public:
	explicit ChordReader(AudioComponentInstance ci) : AUBase(ci, 0, 1), AUMIDIBase(static_cast<AUBase&>(*this)) { CreateElements(); }
	~ChordReader() override
	{
		if (eventOut_) Block_release(eventOut_);
	}

	bool CanScheduleParameters() const noexcept override { return false; }
	bool StreamFormatWritable(AudioUnitScope, AudioUnitElement) override { return true; }

	OSStatus Reset(AudioUnitScope scope, AudioUnitElement element) override
	{
		count_ = 0;
		std::fill(std::begin(down_), std::end(down_), chord::Keys{});
		settle_.allOff(chord::now());
		published_.store(settle_.snapshot());
		return AUBase::Reset(scope, element);
	}

	// MARK: MIDI in

	OSStatus MIDIEvent(UInt32 status, UInt32 d1, UInt32 d2, UInt32 offset) noexcept override
	{
		Item item{};
		item.offset = offset;
		item.byte[0] = uint8_t(status), item.byte[1] = uint8_t(d1 & 0x7f), item.byte[2] = uint8_t(d2 & 0x7f);
		item.bytes = length(uint8_t(status));
		if (!item.bytes) return noErr;
		push(item);
		watch(uint8_t(status), uint8_t(d1 & 0x7f), (d2 & 0x7f) != 0, offset);
		return noErr;
	}

	OSStatus SysEx(const UInt8* data, UInt32 size) noexcept override
	{
		// Split like universal packets so that messages of any length pass.
		const uint8_t* p = data;
		uint32_t left = size;
		if (left && *p == 0xf0) p++, left--;
		if (left && p[left - 1] == 0xf7) left--;
		bool first = true;
		do {
			const uint32_t n = std::min(left, 6u);
			const bool last = n == left;
			uint8_t b[6] = {};
			std::copy(p, p + n, b);
			Item item{};
			item.words = 2;
			item.word[0] = 0x30000000u | uint32_t(first ? (last ? 0 : 1) : (last ? 3 : 2)) << 20 | n << 16 | uint32_t(b[0]) << 8 | b[1];
			item.word[1] = uint32_t(b[2]) << 24 | uint32_t(b[3]) << 16 | uint32_t(b[4]) << 8 | b[5];
			push(item);
			p += n, left -= n, first = false;
		} while (left);
		return noErr;
	}

	OSStatus MIDIEventList(UInt32 offset, const struct MIDIEventList* list) noexcept override
	{
		static constexpr uint8_t sizes[] = {1, 1, 1, 2, 2, 4, 1, 1, 2, 2, 2, 3, 3, 4, 4, 4};
		const MIDIEventPacket* packet = &list->packet[0];
		for (UInt32 i = 0; i < list->numPackets; i++, packet = MIDIEventPacketNext(packet)) {
			const uint32_t at = offset + uint32_t(packet->timeStamp);
			for (uint32_t w = 0; w < packet->wordCount;) {
				const uint32_t first = packet->words[w];
				const uint8_t size = sizes[first >> 28];
				if (w + size > packet->wordCount) break;
				// When the system wraps a two-byte message it adds the unused third byte
				// as a piece of a system exclusive that never began. Leave that out.
				if (first >> 28 == 3) {
					const int form = first >> 20 & 15;
					const bool stray = form >= 2 && !inSysEx_;
					inSysEx_ = form == 1 || (form == 2 && inSysEx_);
					if (stray) {
						w += size;
						continue;
					}
				}
				Item item{};
				item.offset = at, item.words = size;
				for (int k = 0; k < size; k++) item.word[k] = packet->words[w + k];
				push(item);
				const uint8_t kind = first >> 28, status = uint8_t(first >> 16), d1 = uint8_t(first >> 8) & 0x7f;
				if (kind == 2) watch(status, d1, (first & 0x7f) != 0, at);
				if (kind == 4) watch(status, d1, true, at); // velocity 0 is a real note-on in MIDI 2.0
				w += size;
			}
		}
		return noErr;
	}

	// MARK: MIDI out

	OSStatus Render(AudioUnitRenderActionFlags& flags, const AudioTimeStamp& time, UInt32 frames) noexcept override
	{
		if (count_) {
			if (eventOut_) sendEvents(time);
			else if (bytesOut_.midiOutputCallback) sendBytes(time);
			count_ = 0;
		}
		auto& out = Output(0);
		out.PrepareBuffer(frames);
		ausdk::AUBufferList::ZeroBuffer(out.GetBufferList());
		flags |= kAudioUnitRenderAction_OutputIsSilence;
		return noErr;
	}

	// MARK: Properties

	OSStatus GetPropertyInfo(AudioUnitPropertyID id, AudioUnitScope scope, AudioUnitElement element, UInt32& size, bool& writable) override
	{
		if (scope == kAudioUnitScope_Global) {
			auto is = [&](size_t n, bool w) { return size = UInt32(n), writable = w, noErr; };
			switch (id) {
			case kAudioUnitProperty_CocoaUI: return is(sizeof(AudioUnitCocoaViewInfo), false);
			case kAudioUnitProperty_MIDIOutputCallbackInfo: return is(sizeof(CFArrayRef), false);
			case kAudioUnitProperty_MIDIOutputCallback: return is(sizeof(AUMIDIOutputCallbackStruct), true);
			case kAudioUnitProperty_MIDIOutputEventListCallback: return is(sizeof(AUMIDIEventListBlock), true);
			case kAudioUnitProperty_HostMIDIProtocol: return is(sizeof(SInt32), true);
			case kAudioUnitProperty_AudioUnitMIDIProtocol: return is(sizeof(SInt32), false);
			case chord::kSnapshotProperty: return is(sizeof(chord::Snapshot), false);
			case chord::kViewSizeProperty: return is(sizeof(chord::ViewSize), true);
			default: break;
			}
		}
		return AUBase::GetPropertyInfo(id, scope, element, size, writable);
	}

	OSStatus GetProperty(AudioUnitPropertyID id, AudioUnitScope scope, AudioUnitElement element, void* data) override
	{
		if (scope == kAudioUnitScope_Global) switch (id) {
			case kAudioUnitProperty_CocoaUI: {
				auto* info = static_cast<AudioUnitCocoaViewInfo*>(data);
				info->mCocoaAUViewBundleLocation = (__bridge_retained CFURLRef)[NSBundle bundleForClass:ChordReaderViewFactory.class].bundleURL;
				info->mCocoaAUViewClass[0] = (__bridge_retained CFStringRef)NSStringFromClass(ChordReaderViewFactory.class);
				return noErr;
			}
			case kAudioUnitProperty_MIDIOutputCallbackInfo:
				*static_cast<CFArrayRef*>(data) = (__bridge_retained CFArrayRef) @[ @"MIDI Out" ];
				return noErr;
			case kAudioUnitProperty_AudioUnitMIDIProtocol: *static_cast<SInt32*>(data) = protocol_; return noErr;
			case chord::kSnapshotProperty:
				return published_.load(*static_cast<chord::Snapshot*>(data)) ? OSStatus(noErr) : OSStatus(kAudioUnitErr_CannotDoInCurrentContext);
			case chord::kViewSizeProperty: *static_cast<chord::ViewSize*>(data) = size_; return noErr;
			case kAudioUnitProperty_MIDIOutputCallback:
			case kAudioUnitProperty_MIDIOutputEventListCallback:
			case kAudioUnitProperty_HostMIDIProtocol: return kAudioUnitErr_InvalidProperty;
			default: break;
			}
		return AUBase::GetProperty(id, scope, element, data);
	}

	OSStatus SetProperty(AudioUnitPropertyID id, AudioUnitScope scope, AudioUnitElement element, const void* data, UInt32 size) override
	{
		if (scope == kAudioUnitScope_Global) switch (id) {
			case kAudioUnitProperty_MIDIOutputCallback:
				if (size < sizeof(bytesOut_)) return kAudioUnitErr_InvalidPropertyValue;
				bytesOut_ = *static_cast<const AUMIDIOutputCallbackStruct*>(data);
				return noErr;
			case kAudioUnitProperty_MIDIOutputEventListCallback: {
				if (size < sizeof(void*)) return kAudioUnitErr_InvalidPropertyValue;
				void* block = *static_cast<void* const*>(data);
				void* old = eventOut_;
				eventOut_ = block ? Block_copy(block) : nullptr;
				if (old) Block_release(old);
				return noErr;
			}
			case kAudioUnitProperty_HostMIDIProtocol: {
				if (size < sizeof(SInt32)) return kAudioUnitErr_InvalidPropertyValue;
				if (IsInitialized()) return kAudioUnitErr_Initialized;
				const SInt32 p = *static_cast<const SInt32*>(data);
				if (p != kMIDIProtocol_1_0 && p != kMIDIProtocol_2_0) return kAudioUnitErr_InvalidPropertyValue;
				protocol_ = p;
				return noErr;
			}
			case chord::kViewSizeProperty: {
				if (size < sizeof(chord::ViewSize)) return kAudioUnitErr_InvalidPropertyValue;
				setSize(*static_cast<const chord::ViewSize*>(data));
				return noErr;
			}
			default: break;
			}
		return AUBase::SetProperty(id, scope, element, data, size);
	}

	// The window size is the only thing worth remembering in a project.
	OSStatus SaveState(CFPropertyListRef* out) override
	{
		const OSStatus err = AUBase::SaveState(out);
		if (err || !*out) return err;
		auto* state = (__bridge NSMutableDictionary*)*out;
		state[@"ChordReaderView"] = @[ @(size_.width), @(size_.height) ];
		return noErr;
	}
	OSStatus RestoreState(CFPropertyListRef plist) override
	{
		const OSStatus err = AUBase::RestoreState(plist);
		if (err) return err;
		NSArray* v = ((__bridge NSDictionary*)plist)[@"ChordReaderView"];
		if ([v isKindOfClass:NSArray.class] && v.count == 2 && [v[0] isKindOfClass:NSNumber.class] && [v[1] isKindOfClass:NSNumber.class])
			setSize({[v[0] floatValue], [v[1] floatValue]});
		return noErr;
	}

private:
	void setSize(chord::ViewSize s)
	{
		if (!(s.width > 0 && s.height > 0)) return;
		size_ = {std::clamp(s.width, chord::kSmallest.width, chord::kLargest.width), std::clamp(s.height, chord::kSmallest.height, chord::kLargest.height)};
	}
	static uint8_t length(uint8_t status)
	{
		if (status < 0x80) return 0;
		if (status < 0xf0) return (status & 0xe0) == 0xc0 ? 2 : 3;
		return status == 0xf2 ? 3 : status == 0xf1 || status == 0xf3 ? 2 : status == 0xf0 || status == 0xf7 ? 0 : 1;
	}

	void push(const Item& item)
	{
		if (count_ == kCapacity) return;
		int i = count_++;
		for (; i > 0 && items_[i - 1].offset > item.offset; i--) items_[i] = items_[i - 1];
		items_[i] = item;
	}

	void watch(uint8_t status, uint8_t d1, bool nonzero, uint32_t offset)
	{
		const uint8_t kind = status & 0xf0;
		chord::Keys& mine = down_[status & 15];
		const bool off = kind == 0x80 || (kind == 0x90 && !nonzero);
		const bool allOff = kind == 0xb0 && (d1 == 120 || d1 >= 123);
		if (kind != 0x90 && !off && !allOff) return;
		const int64_t at = chord::now() + int64_t(double(offset) * 1e9 / Output(0).GetStreamFormat().mSampleRate);
		if (allOff) {
			const chord::Keys gone = mine;
			mine = {};
			for (int n = 0; n < 128; n++)
				if (gone.has(n)) release(n, at);
		} else if (off) {
			if (!mine.has(d1)) return;
			mine.clear(d1);
			release(d1, at);
		} else {
			mine.set(d1);
			settle_.noteOn(d1, at);
		}
		published_.store(settle_.snapshot());
	}
	// The same key may be down on several channels.
	void release(int note, int64_t at)
	{
		for (const auto& k : down_)
			if (k.has(note)) return;
		settle_.noteOff(note, at);
	}

	void sendBytes(const AudioTimeStamp& time)
	{
		auto* list = reinterpret_cast<MIDIPacketList*>(list_);
		MIDIPacket* packet = MIDIPacketListInit(list);
		auto flush = [&] {
			if (list->numPackets) bytesOut_.midiOutputCallback(bytesOut_.userData, &time, 0, list);
			packet = MIDIPacketListInit(list);
		};
		for (int i = 0; i < count_; i++) {
			uint8_t b[8];
			const int n = toBytes(items_[i], b);
			if (!n) continue;
			packet = MIDIPacketListAdd(list, kListBytes, packet, items_[i].offset, ByteCount(n), b);
			if (!packet) {
				flush();
				packet = MIDIPacketListAdd(list, kListBytes, packet, items_[i].offset, ByteCount(n), b);
			}
		}
		flush();
	}

	void sendEvents(const AudioTimeStamp& time)
	{
		auto* list = reinterpret_cast<struct MIDIEventList*>(list_);
		const auto protocol = MIDIProtocolID(protocol_);
		MIDIEventPacket* packet = MIDIEventListInit(list, protocol);
		auto block = (__bridge AUMIDIEventListBlock)eventOut_;
		auto flush = [&] {
			if (list->numPackets) block(AUEventSampleTime(time.mSampleTime), 0, list);
			packet = MIDIEventListInit(list, protocol);
		};
		for (int i = 0; i < count_; i++) {
			const Item& item = items_[i];
			uint32_t w[4] = {item.word[0], item.word[1], item.word[2], item.word[3]};
			int n = item.words;
			if (!n) {
				const uint8_t* b = item.byte;
				w[0] = (b[0] < 0xf0 ? 0x20000000u : 0x10000000u) | uint32_t(b[0]) << 16 | uint32_t(b[1]) << 8 | b[2];
				n = 1;
			}
			packet = MIDIEventListAdd(list, kListBytes, packet, item.offset, ByteCount(n), w);
			if (!packet) {
				flush();
				packet = MIDIEventListAdd(list, kListBytes, packet, item.offset, ByteCount(n), w);
			}
		}
		flush();
	}

	// For hosts that deliver universal packets but only take plain MIDI back.
	static int toBytes(const Item& item, uint8_t* b)
	{
		if (!item.words) {
			std::copy(item.byte, item.byte + item.bytes, b);
			return item.bytes;
		}
		const uint32_t a = item.word[0], v = item.word[1];
		const uint8_t kind = a >> 28, status = uint8_t(a >> 16), d1 = uint8_t(a >> 8) & 0x7f;
		if (kind == 1 || kind == 2) {
			b[0] = status, b[1] = d1, b[2] = a & 0x7f;
			return length(status);
		}
		if (kind == 3) {
			const int form = a >> 20 & 15, n = std::min(int(a >> 16 & 15), 6);
			const uint8_t d[6] = {uint8_t(a >> 8), uint8_t(a), uint8_t(v >> 24), uint8_t(v >> 16), uint8_t(v >> 8), uint8_t(v)};
			int k = 0;
			if (form < 2) b[k++] = 0xf0;
			for (int i = 0; i < n; i++) b[k++] = d[i];
			if (form == 0 || form == 3) b[k++] = 0xf7;
			return k;
		}
		if (kind == 4) {
			b[0] = status, b[1] = d1;
			switch (status & 0xf0) {
			case 0x90: b[2] = uint8_t(std::max(1u, v >> 25)); return 3;
			case 0x80:
			case 0xa0:
			case 0xb0: b[2] = v >> 25; return 3;
			case 0xc0: b[1] = v >> 24 & 0x7f; return 2;
			case 0xd0: b[1] = v >> 25; return 2;
			case 0xe0: b[1] = v >> 18 & 0x7f, b[2] = v >> 25; return 3;
			default: return 0;
			}
		}
		return 0;
	}

	Item items_[kCapacity];
	int count_ = 0;
	bool inSysEx_ = false;
	alignas(8) uint8_t list_[kListBytes];
	AUMIDIOutputCallbackStruct bytesOut_{};
	void* eventOut_ = nullptr;
	SInt32 protocol_ = kMIDIProtocol_1_0;
	chord::Keys down_[16];
	chord::Settle settle_;
	chord::Published published_;
	chord::ViewSize size_;
};

AUSDK_COMPONENT_ENTRY(ausdk::AUMIDIEffectFactory, ChordReader)
