// Draws the real view to PNG files. usage: render outdir
#import "../src/ChordView.h"
#include <vector>
int main(int, char** argv)
{
	@autoreleasepool {
		[NSApplication sharedApplication];
		NSString* dir = @(argv[1]);
		struct Shot { std::vector<int> n; NSSize s; const char* file; };
		const std::vector<Shot> shots = {
			{{}, {420, 256}, "empty"}, {{48,52,55}, {420, 256}, "C"}, {{45,60,64,67}, {420, 256}, "Am7"}, {{48,64,67,71}, {420, 256}, "Cmaj7"},
			{{54,57,62}, {420, 256}, "DFs"}, {{54,57,60,64}, {420, 256}, "Fsm7b5"}, {{46,50,53,57,60}, {420, 256}, "Bbmaj9"}, {{52,56,62,67}, {420, 256}, "E7s9"},
			{{44,48,51,54,58,62}, {420, 256}, "long"}, {{56,59,63,66,58}, {420, 256}, "slash"}, {{48,52,55}, {280, 186}, "small"}, {{58,61,65,68}, {1000, 520}, "large"}, {{54,57,62}, {300, 420}, "tall"}};
		for (auto& s : shots) {
			ChordReaderView* v = [[ChordReaderView alloc] initWithUnit:nullptr size:s.s];
			chord::Keys k; for (int n : s.n) k.set(n);
			v.name = chord::name(k);
			NSBitmapImageRep* b = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil pixelsWide:NSInteger(s.s.width * 2) pixelsHigh:NSInteger(s.s.height * 2) bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
			b.size = s.s;
			[v cacheDisplayInRect:v.bounds toBitmapImageRep:b];
			[[b representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[dir stringByAppendingFormat:@"/%s.png", s.file] atomically:YES];
			printf("%s: %s\n", s.file, v.name.text().c_str());
		}
		// contact sheet of the 420x230 ones
		NSArray* names = @[@"empty",@"C",@"Am7",@"Cmaj7",@"DFs",@"Fsm7b5",@"Bbmaj9",@"E7s9",@"long",@"slash"];
		NSImage* sheet = [[NSImage alloc] initWithSize:NSMakeSize(860, 1330)];
		[sheet lockFocus]; [[NSColor blackColor] set]; NSRectFill(NSMakeRect(0,0,860,1330));
		for (NSUInteger i = 0; i < names.count; i++) [[[NSImage alloc] initWithContentsOfFile:[dir stringByAppendingFormat:@"/%@.png", names[i]]] drawInRect:NSMakeRect(5 + (i % 2) * 430, 1330 - 261 - (i / 2) * 266, 420, 256)];
		NSBitmapImageRep* b = [[NSBitmapImageRep alloc] initWithFocusedViewRect:NSMakeRect(0,0,860,1330)]; [sheet unlockFocus];
		[[b representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:[dir stringByAppendingString:@"/sheet.png"] atomically:YES];
	}
}
