#import "ChordView.h"
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>
#include <algorithm>
#include <cmath>
#include <vector>

namespace {

CGColorRef rgb(CGFloat r, CGFloat g, CGFloat b, CGFloat a = 1) { return CGColorRetain([NSColor colorWithSRGBRed:r / 255 green:g / 255 blue:b / 255 alpha:a].CGColor); }

struct Stop {
	CGFloat at, r, g, b, a = 1;
};
CGGradientRef gradient(std::initializer_list<Stop> stops)
{
	std::vector<CGFloat> c, at;
	for (auto& s : stops) c.insert(c.end(), {s.r / 255, s.g / 255, s.b / 255, s.a}), at.push_back(s.at);
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGGradientRef g = CGGradientCreateWithColorComponents(space, c.data(), at.data(), at.size());
	CGColorSpaceRelease(space);
	return g;
}
void fillDown(CGContextRef c, CGRect r, std::initializer_list<Stop> stops)
{
	CGGradientRef g = gradient(stops);
	CGContextSaveGState(c);
	CGContextClipToRect(c, r);
	CGContextDrawLinearGradient(c, g, {0, CGRectGetMinY(r)}, {0, CGRectGetMaxY(r)}, 0);
	CGContextRestoreGState(c);
	CGGradientRelease(g);
}
void fill(CGContextRef c, CGRect r, CGFloat radius, CGColorRef color)
{
	CGPathRef p = CGPathCreateWithRoundedRect(r, radius, radius, nullptr);
	CGContextAddPath(c, p);
	CGContextSetFillColorWithColor(c, color);
	CGContextFillPath(c);
	CGPathRelease(p);
	CGColorRelease(color);
}
void stroke(CGContextRef c, CGRect r, CGFloat radius, CGFloat width, CGColorRef color)
{
	CGPathRef p = CGPathCreateWithRoundedRect(CGRectInset(r, width / 2, width / 2), radius, radius, nullptr);
	CGContextAddPath(c, p);
	CGContextSetStrokeColorWithColor(c, color);
	CGContextSetLineWidth(c, width);
	CGContextStrokePath(c);
	CGPathRelease(p);
	CGColorRelease(color);
}
void clip(CGContextRef c, CGRect r, CGFloat radius)
{
	CGPathRef p = CGPathCreateWithRoundedRect(r, radius, radius, nullptr);
	CGContextAddPath(c, p);
	CGContextClip(c);
	CGPathRelease(p);
}

// Sets a chord name as one outline, in units where the root letter is 1 em.
// Futura has no musical accidentals, so they are drawn to match its stroke.
class Typesetter {
public:
	Typesetter() : font_(CTFontCreateWithName(CFSTR("Futura-Medium"), 1000, nullptr)), path_(CGPathCreateMutable()) {}
	~Typesetter()
	{
		CFRelease(font_);
		CGPathRelease(path_);
	}
	CGPathRef set(const chord::Name& n)
	{
		text(n.root, 1, 0);
		if (!n.quality.empty()) {
			x_ += n.quality[0] == 'm' ? 0.035 : 0.05;
			text(n.quality, kQuality, 0);
		}
		if (!n.bass.empty()) {
			x_ += 0.05;
			text("/", kBass, 0);
			x_ += 0.03;
			text(n.bass, kBass, 0);
		}
		return path_;
	}
	static constexpr CGFloat kQuality = 0.62, kBass = 0.80;

private:
	void text(const std::string& s, CGFloat size, CGFloat rise)
	{
		NSString* t = @(s.c_str());
		for (NSUInteger i = 0; i < t.length; i++) {
			UniChar u = [t characterAtIndex:i];
			if (u == 0x266f || u == 0x266d) {
				accidental(u == 0x266f, size, rise);
				continue;
			}
			CGGlyph g = 0;
			CTFontGetGlyphsForCharacters(font_, &u, &g, 1);
			CGSize advance;
			CTFontGetAdvancesForGlyphs(font_, kCTFontOrientationHorizontal, &g, &advance, 1);
			const CGFloat k = size / 1000;
			if (u == '(') x_ += 0.04 * size;
			if (u == '1' && i && [t characterAtIndex:i - 1] == '1') x_ -= 0.13 * size; // figures are set for tables
			CGAffineTransform m = CGAffineTransformMake(k, 0, 0, k, x_, rise);
			if (CGPathRef p = CTFontCreatePathForGlyph(font_, g, nullptr)) {
				CGPathAddPath(path_, &m, p);
				CGPathRelease(p);
			}
			x_ += advance.width * k;
		}
	}
	void accidental(bool sharp, CGFloat size, CGFloat rise)
	{
		// Drawn on a grid where the capital height is 1.
		const CGFloat cap = CTFontGetCapHeight(font_) / 1000 * size, k = cap * 0.62;
		CGAffineTransform m = CGAffineTransformMake(k, 0, 0, k, x_ + 0.03 * size, rise + cap - k * 1.02);
		if (sharp) {
			const CGFloat v = 0.12, h = 0.165;
			for (CGFloat x : {0.145, 0.42}) CGPathAddRect(path_, &m, CGRectMake(x, x < 0.3 ? -0.04 : 0.04, v, 1.0));
			for (CGFloat y : {0.215, 0.575}) {
				const CGPoint q[] = {{0, y}, {0.675, y + 0.13}, {0.675, y + 0.13 + h}, {0, y + h}};
				CGPathAddLines(path_, &m, q, 4);
				CGPathCloseSubpath(path_);
			}
			x_ += 0.675 * k + 0.06 * size;
		} else {
			const CGFloat v = 0.13;
			CGPathAddRect(path_, &m, CGRectMake(0, 0, v, 1.12));
			CGPathMoveToPoint(path_, &m, v * 0.5, 0);
			CGPathAddCurveToPoint(path_, &m, 0.33, 0.12, 0.57, 0.28, 0.57, 0.47);
			CGPathAddCurveToPoint(path_, &m, 0.57, 0.63, 0.46, 0.71, 0.33, 0.71);
			CGPathAddCurveToPoint(path_, &m, 0.23, 0.71, 0.16, 0.67, v * 0.5, 0.60);
			CGPathAddLineToPoint(path_, &m, v * 0.5, 0.43);
			CGPathAddCurveToPoint(path_, &m, 0.15, 0.51, 0.21, 0.555, 0.28, 0.555);
			CGPathAddCurveToPoint(path_, &m, 0.36, 0.555, 0.40, 0.505, 0.40, 0.43);
			CGPathAddCurveToPoint(path_, &m, 0.40, 0.33, 0.27, 0.235, v * 0.5, 0.155);
			CGPathCloseSubpath(path_);
			x_ += 0.57 * k + 0.06 * size;
		}
	}
	CTFontRef font_;
	CGMutablePathRef path_;
	CGFloat x_ = 0;
};

constexpr CGFloat kFrame = 19, kCorner = 36; // metal around the glass; grip at the lower right
constexpr CGFloat kHeader = 45, kLogoWidth = 78; // same header as Modulator; the sign is never set below 72
constexpr CGFloat kCap = 0.755; // capital height of Futura Medium

} // namespace

@interface ChordReaderView ()
- (void)refresh;
@end

// A display link retains its target; this keeps the view free to go away.
@interface ChordReaderTick : NSObject
@end
@implementation ChordReaderTick {
	__weak ChordReaderView* _view;
}
- (instancetype)initWithView:(ChordReaderView*)view
{
	if ((self = [super init])) _view = view;
	return self;
}
- (void)tick:(CADisplayLink*)link
{
	if (ChordReaderView* view = _view) [view refresh];
	else [link invalidate];
}
@end

@implementation ChordReaderView {
	AudioUnit _unit;
	CADisplayLink* _link;
	chord::Keys _keys;
	CGImageRef _panel; // everything but the name
	NSSize _panelSize;
	CGFloat _panelScale;
	int _drag; // edges being dragged: 1 right, 2 bottom
	NSPoint _dragFrom;
	NSSize _dragSize;
}

- (instancetype)initWithUnit:(AudioUnit)unit size:(NSSize)size
{
	if ((self = [super initWithFrame:NSMakeRect(0, 0, size.width, size.height)])) {
		_unit = unit;
		self.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
		self.wantsLayer = YES;
		self.layerContentsRedrawPolicy = NSViewLayerContentsRedrawDuringViewResize;
		self.accessibilityElement = YES;
		self.accessibilityRole = NSAccessibilityStaticTextRole;
		self.accessibilityLabel = @"Chord";
	}
	return self;
}

- (void)dealloc
{
	[_link invalidate];
	CGImageRelease(_panel);
}

- (BOOL)isFlipped { return YES; }
- (BOOL)isOpaque { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }

// MARK: Following the unit

- (void)viewDidMoveToWindow
{
	[super viewDidMoveToWindow];
	[_link invalidate];
	_link = nil;
	if (!self.window || !_unit) return;
	// Stops by itself while the window is hidden.
	_link = [self displayLinkWithTarget:[[ChordReaderTick alloc] initWithView:self] selector:@selector(tick:)];
	_link.preferredFrameRateRange = CAFrameRateRangeMake(30, 60, 60);
	[_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
	[self refresh];
}

- (void)refresh
{
	chord::Snapshot s;
	UInt32 size = sizeof s;
	if (AudioUnitGetProperty(_unit, chord::kSnapshotProperty, kAudioUnitScope_Global, 0, &s, &size) != noErr) return;
	const chord::Keys keys = s.at(chord::now());
	if (keys == _keys) return;
	_keys = keys;
	self.name = chord::name(keys);
}

- (void)setName:(chord::Name)name
{
	if (name == _name) return;
	_name = name;
	self.accessibilityValue = @(name.text().c_str());
	self.needsDisplay = YES;
}

- (void)setFrameSize:(NSSize)size
{
	[super setFrameSize:size];
	self.needsDisplay = YES;
	if (!_unit || !self.window || size.width < 1 || size.height < 1) return;
	const chord::ViewSize v{float(size.width), float(size.height)};
	AudioUnitSetProperty(_unit, chord::kViewSizeProperty, kAudioUnitScope_Global, 0, &v, sizeof v);
}

- (void)viewDidChangeBackingProperties
{
	[super viewDidChangeBackingProperties];
	self.needsDisplay = YES;
}

// MARK: Resizing

// Logic gives Audio Unit windows no resize border of their own, but follows
// the size of the view. The metal frame at the right and bottom can be dragged.
// In small windows Logic keeps clicks on the lowest 10 to 15 points to itself,
// so the areas are as wide as the frame.
- (int)edgesAt:(NSPoint)p
{
	const NSSize s = self.bounds.size;
	if (p.x > s.width - kCorner && p.y > s.height - kCorner) return 3;
	return (p.x > s.width - kFrame ? 1 : 0) | (p.y > s.height - kFrame ? 2 : 0);
}

- (void)resetCursorRects
{
	const NSSize s = self.bounds.size;
	NSCursor *both, *across, *down;
	if (@available(macOS 15.0, *)) {
		both = [NSCursor frameResizeCursorFromPosition:NSCursorFrameResizePositionBottomRight inDirections:NSCursorFrameResizeDirectionsAll];
		across = [NSCursor frameResizeCursorFromPosition:NSCursorFrameResizePositionRight inDirections:NSCursorFrameResizeDirectionsAll];
		down = [NSCursor frameResizeCursorFromPosition:NSCursorFrameResizePositionBottom inDirections:NSCursorFrameResizeDirectionsAll];
	} else {
		both = NSCursor.crosshairCursor, across = NSCursor.resizeLeftRightCursor, down = NSCursor.resizeUpDownCursor;
	}
	[self addCursorRect:NSMakeRect(s.width - kCorner, s.height - kCorner, kCorner, kCorner) cursor:both];
	[self addCursorRect:NSMakeRect(s.width - kFrame, 0, kFrame, s.height - kCorner) cursor:across];
	[self addCursorRect:NSMakeRect(0, s.height - kFrame, s.width - kCorner, kFrame) cursor:down];
}

- (BOOL)acceptsFirstMouse:(NSEvent*)event { return YES; }

- (void)mouseDown:(NSEvent*)event
{
	_drag = [self edgesAt:[self convertPoint:event.locationInWindow fromView:nil]];
	if (!_drag) return [super mouseDown:event];
	_dragFrom = NSEvent.mouseLocation; // on screen, as the window moves under the pointer
	_dragSize = self.frame.size;
}

- (void)mouseDragged:(NSEvent*)event
{
	if (!_drag) return [super mouseDragged:event];
	const NSPoint at = NSEvent.mouseLocation;
	NSSize s = _dragSize;
	if (_drag & 1) s.width = std::clamp<CGFloat>(std::round(s.width + at.x - _dragFrom.x), chord::kSmallest.width, chord::kLargest.width);
	if (_drag & 2) s.height = std::clamp<CGFloat>(std::round(s.height + _dragFrom.y - at.y), chord::kSmallest.height, chord::kLargest.height);
	if (!NSEqualSizes(s, self.frame.size)) [self setFrameSize:s];
}

- (void)mouseUp:(NSEvent*)event
{
	if (!_drag) return [super mouseUp:event];
	_drag = 0;
	[self.window invalidateCursorRectsForView:self];
}

// MARK: Drawing

- (CGRect)glass
{
	const CGRect b = self.bounds;
	const CGFloat top = 3 + kHeader + 16;
	return CGRectMake(kFrame, top, b.size.width - 2 * kFrame, b.size.height - top - kFrame);
}

- (void)drawPanel:(CGContextRef)c
{
	const CGRect b = self.bounds;
	const CGFloat w = b.size.width, h = b.size.height;
	// Bright outer rim, then the plate itself.
	fill(c, b, 0, rgb(199, 197, 193));
	const CGRect plate = CGRectInset(b, 3, 3);
	CGContextSaveGState(c);
	clip(c, plate, 5);
	fillDown(c, plate, {{0, 193, 191, 185}, {0.5, 176, 174, 167}, {1, 153, 151, 143}});
	// Light falls on the upper middle.
	CGGradientRef light = gradient({{0, 255, 255, 252, 0.26}, {1, 255, 255, 252, 0}});
	CGContextSaveGState(c);
	CGContextTranslateCTM(c, w / 2, 3 + kHeader);
	CGContextScaleCTM(c, 1, std::min(1.0, h / w * 0.9));
	CGContextDrawRadialGradient(c, light, {0, 0}, 0, {0, 0}, w * 0.5, 0);
	CGContextRestoreGState(c);
	CGGradientRelease(light);
	// Blue-grey header strip.
	const CGRect strip = CGRectMake(plate.origin.x, plate.origin.y, plate.size.width, kHeader);
	fillDown(c, strip, {{0, 128, 137, 142}, {0.25, 120, 130, 136}, {1, 131, 142, 153}});
	CGGradientRef sheen = gradient({{0, 255, 255, 255, 0}, {0.5, 255, 255, 255, 0.16}, {1, 255, 255, 255, 0}});
	CGContextSaveGState(c);
	CGContextClipToRect(c, strip);
	CGContextDrawLinearGradient(c, sheen, {0, 0}, {w, 0}, 0);
	CGContextRestoreGState(c);
	CGGradientRelease(sheen);
	fill(c, CGRectMake(0, CGRectGetMaxY(strip) - 1, w, 1), 0, rgb(86, 98, 118, 0.55));
	fill(c, CGRectMake(0, CGRectGetMaxY(strip), w, 1), 0, rgb(255, 255, 255, 0.28));
	CGContextRestoreGState(c);
	stroke(c, plate, 5, 1, rgb(70, 68, 64, 0.38));

	// The Sage Street sign, in line with the glass.
	if (NSImage* logo = [[NSImage alloc] initWithContentsOfURL:[[NSBundle bundleForClass:self.class] URLForResource:@"Sage-Street-CI" withExtension:@"svg"]]) {
		const CGFloat high = kLogoWidth * logo.size.height / logo.size.width;
		NSGraphicsContext* before = NSGraphicsContext.currentContext;
		NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:c flipped:YES];
		[logo drawInRect:NSMakeRect(kFrame, 3 + (kHeader - high) / 2, kLogoWidth, high) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
		NSGraphicsContext.currentContext = before;
	}

	// The display: a lit lower lip, a black bezel and smoked glass.
	const CGRect g = [self glass];
	fill(c, CGRectOffset(CGRectInset(g, -0.5, -0.5), 0, 1.5), 4, rgb(255, 255, 255, 0.42));
	fill(c, CGRectInset(g, -1, -1), 4, rgb(74, 72, 68));
	fill(c, g, 3, rgb(17, 15, 13));
	const CGRect pane = CGRectInset(g, 3.5, 3.5);
	CGContextSaveGState(c);
	clip(c, pane, 1.5);
	fillDown(c, pane, {{0, 63, 59, 52}, {0.5, 44, 40, 33}, {0.5, 33, 29, 22}, {1, 29, 25, 18}});
	CGGradientRef edge = gradient({{0, 255, 244, 222, 0.085}, {0.45, 255, 244, 222, 0}});
	CGContextDrawLinearGradient(c, edge, pane.origin, {CGRectGetMaxX(pane), CGRectGetMinY(pane)}, 0);
	CGGradientRelease(edge);
	CGContextRestoreGState(c);
	stroke(c, CGRectInset(pane, 1.5, 1.5), 0.5, 1, rgb(196, 140, 62, 0.20));
}

- (void)drawRect:(NSRect)dirty
{
	CGContextRef c = NSGraphicsContext.currentContext.CGContext;
	const CGFloat scale = self.window ? self.window.backingScaleFactor : 2;
	if (!_panel || !NSEqualSizes(_panelSize, self.bounds.size) || _panelScale != scale) {
		CGImageRelease(_panel);
		_panel = nullptr;
		const size_t w = size_t(std::ceil(self.bounds.size.width * scale)), h = size_t(std::ceil(self.bounds.size.height * scale));
		if (!w || !h) return;
		CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
		if (CGContextRef bitmap = CGBitmapContextCreate(nullptr, w, h, 8, 0, space, uint32_t(kCGImageAlphaNoneSkipFirst) | uint32_t(kCGBitmapByteOrder32Host))) {
			CGContextTranslateCTM(bitmap, 0, h);
			CGContextScaleCTM(bitmap, scale, -scale);
			[self drawPanel:bitmap];
			_panel = CGBitmapContextCreateImage(bitmap);
			CGContextRelease(bitmap);
		}
		CGColorSpaceRelease(space);
		_panelSize = self.bounds.size;
		_panelScale = scale;
	}
	CGContextSaveGState(c);
	CGContextTranslateCTM(c, 0, self.bounds.size.height);
	CGContextScaleCTM(c, 1, -1);
	CGContextDrawImage(c, self.bounds, _panel);
	CGContextRestoreGState(c);
	if (!_name.empty()) [self drawName:c];
}

- (void)drawName:(CGContextRef)c
{
	const CGRect g = CGRectInset([self glass], 5, 5);
	Typesetter type;
	CGPathRef path = type.set(_name);
	const CGRect box = CGPathGetPathBoundingBox(path);
	if (CGRectIsEmpty(box)) return;
	// Ordinary names all share one size; only long ones are set smaller.
	const CGFloat usual = std::min(g.size.height * 0.60 / kCap, g.size.width * 0.34);
	const CGFloat em = std::min(usual, g.size.width * 0.88 / box.size.width);
	const CGFloat x = CGRectGetMidX(g) - CGRectGetMidX(box) * em, y = CGRectGetMidY(g) + kCap * em / 2;
	CGAffineTransform m = CGAffineTransformMake(em, 0, 0, -em, x, y);
	CGPathRef placed = CGPathCreateCopyByTransformingPath(path, &m);

	CGContextSaveGState(c);
	CGContextClipToRect(c, [self glass]);
	CGColorRef ink = rgb(236, 168, 84), glow = rgb(255, 150, 40, 0.38);
	CGContextSetShadowWithColor(c, CGSizeZero, std::clamp(em * 0.11, 3.0, 22.0), glow);
	CGContextAddPath(c, placed);
	CGContextSetFillColorWithColor(c, ink);
	CGContextFillPath(c);
	CGColorRelease(ink);
	CGColorRelease(glow);
	CGContextRestoreGState(c);
	CGPathRelease(placed);
}

@end

@implementation ChordReaderViewFactory
- (unsigned)interfaceVersion { return 0; }
- (NSString*)description { return @"Chord Reader"; }
- (NSView*)uiViewForAudioUnit:(AudioUnit)unit withSize:(NSSize)preferred
{
	chord::ViewSize v;
	UInt32 size = sizeof v;
	AudioUnitGetProperty(unit, chord::kViewSizeProperty, kAudioUnitScope_Global, 0, &v, &size);
	return [[ChordReaderView alloc] initWithUnit:unit size:NSMakeSize(v.width, v.height)];
}
@end
