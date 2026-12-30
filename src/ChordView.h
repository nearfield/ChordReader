#pragma once
#import <Cocoa/Cocoa.h>
#import <AudioToolbox/AUCocoaUIView.h>
#include "Shared.h"

@interface ChordReaderView : NSView
- (instancetype)initWithUnit:(AudioUnit)unit size:(NSSize)size;
@property(nonatomic) chord::Name name; // set by the unit, or directly by the renderer
@end

@interface ChordReaderViewFactory : NSObject <AUCocoaUIBase>
@end
