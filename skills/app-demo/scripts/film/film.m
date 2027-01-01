#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#include <dlfcn.h>
#include "film.h"

static NSRunningApplication *before; // the app in use when this one started
static CFTimeInterval started;
static NSWindow *filmed, *backdrop;
static CGRect area; // of the screen, from its upper left corner
static BOOL whole;  // pictures are of the screen, and not of the two windows only

__attribute__((constructor)) static void remember(void) {
	@autoreleasepool {
		before = NSWorkspace.sharedWorkspace.frontmostApplication;
		started = CACurrentMediaTime();
	}
}

static void onMain(dispatch_block_t f) {
	dispatch_sync(dispatch_get_main_queue(), f);
}

// filmFind says whether the window is the one that it found the last time.
int filmFind(const char *title) {
	NSString *name = @(title);
	__block NSWindow *found = nil;
	onMain(^{
		NSMutableArray<NSWindow *> *seen = [NSMutableArray array];
		for (NSWindow *w in NSApp.windows) {
			if (w.visible && w.canBecomeKeyWindow) [seen addObject:w];
		}
		for (NSWindow *w in seen) {
			if (name.length > 0 ? [w.title isEqual:name] : w.keyWindow || seen.count == 1) found = w;
		}
	});
	BOOL same = found != nil && found == filmed;
	filmed = found;
	return same;
}

static id colorOf(NSString *hex) {
	unsigned v = 0;
	if (hex.length != 7 || ![hex hasPrefix:@"#"] || ![[NSScanner scannerWithString:[hex substringFromIndex:1]] scanHexInt:&v]) return nil;
	return (__bridge id)[NSColor colorWithSRGBRed:(v >> 16) / 255.0 green:(v >> 8 & 255) / 255.0 blue:(v & 255) / 255.0 alpha:1].CGColor;
}

// filmSet puts the backdrop under the window. It returns what is wrong, or NULL.
const char *filmSet(const char *back, int pad) {
	NSString *what = @(back);
	__block const char *wrong = NULL;
	onMain(^{
		NSRect room = filmed.screen.visibleFrame, r = NSIntegralRect(NSInsetRect(filmed.frame, -pad, -pad));
		if (!NSContainsRect(room, r)) {
			r.origin = NSMakePoint(round(NSMidX(room) - NSWidth(r) / 2), round(NSMidY(room) - NSHeight(r) / 2));
			[filmed setFrameOrigin:NSMakePoint(NSMinX(r) + pad, NSMinY(r) + pad)];
		}
		if (!NSContainsRect(room, r)) {
			wrong = "the window and the room around it do not fit on the screen. Make Pad or the window smaller";
			return;
		}
		area = CGRectMake(NSMinX(r), NSMaxY(NSScreen.screens[0].frame) - NSMaxY(r), NSWidth(r), NSHeight(r));
		if ([what isEqual:@"none"]) return;
		CALayer *layer;
		if ([what hasPrefix:@"#"]) {
			NSMutableArray *colors = [NSMutableArray array];
			for (NSString *hex in [what componentsSeparatedByString:@","]) {
				id c = colorOf(hex);
				if (c == nil) {
					wrong = "a color is written as #2a4dc7, with a comma before the next one";
					return;
				}
				[colors addObject:c];
			}
			if (colors.count == 1) [colors addObject:colors[0]];
			CAGradientLayer *g = [CAGradientLayer layer];
			g.colors = colors;
			g.startPoint = CGPointMake(0, 1);
			g.endPoint = CGPointMake(1, 0);
			layer = g;
		} else {
			NSImage *photo = [[NSImage alloc] initWithContentsOfFile:what];
			if (photo == nil) {
				wrong = "the background is not a photo that macOS can open";
				return;
			}
			layer = [CALayer layer];
			layer.contents = photo;
			layer.contentsGravity = kCAGravityResizeAspectFill;
			layer.masksToBounds = YES;
		}
		// It is a bit larger than the film: a recorder mixes the colors at an edge.
		backdrop = [[NSWindow alloc] initWithContentRect:NSInsetRect(r, -4, -4) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
		backdrop.releasedWhenClosed = NO;
		backdrop.ignoresMouseEvents = YES;
		backdrop.level = filmed.level;
		backdrop.contentView.wantsLayer = YES;
		layer.frame = backdrop.contentView.bounds;
		[backdrop.contentView.layer addSublayer:layer];
		[backdrop orderWindow:NSWindowBelow relativeTo:filmed.windowNumber];
		whole = CGPreflightScreenCaptureAccess();
		if (!whole && getenv("FILM_STAGE") == NULL) fprintf(stderr, "film: this terminal may not record the screen, so glass shows plain, without what is behind it\n");
	});
	return wrong;
}

// filmFrame takes a picture, with 4 bytes for each pixel. Without to it only says
// how large one is.
int filmFrame(unsigned char *to, int *wide, int *high) {
	// The SDK no longer has these two. They are still in macOS, and they take a
	// picture of an app's own windows with no permission.
	static CGImageRef (*shot)(CGRect, uint32_t, uint32_t, uint32_t);
	static CGImageRef (*shotOf)(CGRect, CFArrayRef, uint32_t);
	if (shot == NULL) {
		shot = dlsym(RTLD_DEFAULT, "CGWindowListCreateImage");
		shotOf = dlsym(RTLD_DEFAULT, "CGWindowListCreateImageFromArray");
		if (shot == NULL || shotOf == NULL) return 0;
	}
	@autoreleasepool {
		const uint32_t best = 1 << 3;
		CGImageRef image;
		if (!filmed.visible) return 0;
		if (whole) {
			image = shot(area, kCGWindowListOptionOnScreenOnly, kCGNullWindowID, best);
		} else {
			const void *ids[] = {(void *)(uintptr_t)filmed.windowNumber, (void *)(uintptr_t)backdrop.windowNumber};
			CFArrayRef both = CFArrayCreate(NULL, ids, backdrop == nil ? 1 : 2, NULL);
			image = shotOf(area, both, best);
			CFRelease(both);
		}
		if (image == NULL) return 0;
		if (to == NULL) {
			*wide = (int)CGImageGetWidth(image);
			*high = (int)CGImageGetHeight(image);
		} else {
			CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
			CGContextRef c = CGBitmapContextCreate(to, *wide, *high, 8, *wide * 4, space, (CGBitmapInfo)kCGImageAlphaPremultipliedLast);
			CGRect all = CGRectMake(0, 0, *wide, *high);
			CGContextClearRect(c, all);
			CGContextDrawImage(c, all, image);
			CGContextRelease(c);
			CGColorSpaceRelease(space);
		}
		CGImageRelease(image);
	}
	return 1;
}

void filmKey(unsigned int c, int code, unsigned long mods) {
	onMain(^{
		uint32_t rune = c;
		NSString *s = [[NSString alloc] initWithBytes:&rune length:4 encoding:NSUTF32LittleEndianStringEncoding];
		for (int up = 0; up < 2; up++) {
			[filmed sendEvent:[NSEvent keyEventWithType:up ? NSEventTypeKeyUp : NSEventTypeKeyDown location:NSZeroPoint modifierFlags:mods timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:filmed.windowNumber context:nil characters:s charactersIgnoringModifiers:s isARepeat:NO keyCode:code]];
		}
	});
}

void filmMouse(int x, int y, int click) {
	onMain(^{
		NSPoint at = NSMakePoint(x, NSHeight(filmed.frame) - y);
		NSEventType kinds[] = {NSEventTypeMouseMoved, NSEventTypeLeftMouseDown, NSEventTypeLeftMouseUp};
		for (int i = click ? 1 : 0; i < (click ? 3 : 1); i++) {
			[filmed sendEvent:[NSEvent mouseEventWithType:kinds[i] location:at modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:filmed.windowNumber context:nil eventNumber:0 clickCount:click pressure:click]];
		}
	});
}

static CGRect markArea(void) {
	return CGRectMake(CGRectGetMinX(area) - 24, CGRectGetMinY(area), 20, 20);
}

// filmArea gives the place and the size of the film, and the place of the mark.
void filmArea(int *at) {
	CGFloat x = filmed.backingScaleFactor;
	CGRect mark = markArea();
	CGFloat all[] = {CGRectGetMinX(area), CGRectGetMinY(area), CGRectGetWidth(area), CGRectGetHeight(area), CGRectGetMinX(mark), CGRectGetMinY(mark)};
	for (int i = 0; i < 6; i++) at[i] = (int)round(all[i] * x);
}

void filmMark(int on) {
	static NSWindow *mark;
	onMain(^{
		if (mark == nil) {
			CGRect r = markArea();
			r.origin.y = NSMaxY(NSScreen.screens[0].frame) - CGRectGetMaxY(r);
			mark = [[NSWindow alloc] initWithContentRect:r styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
			mark.releasedWhenClosed = NO;
			mark.ignoresMouseEvents = YES;
			mark.level = NSStatusWindowLevel;
			[mark orderFrontRegardless];
		}
		mark.backgroundColor = on ? [NSColor colorWithSRGBRed:1 green:0 blue:1 alpha:1] : NSColor.blackColor;
		[mark display];
	});
}

// filmTouched says whether a person clicked or typed since the app started. What
// the take does goes only to the window, and does not count.
int filmTouched(void) {
	CFTimeInterval last = MIN(CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateHIDSystemState, kCGEventLeftMouseDown),
		CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateHIDSystemState, kCGEventKeyDown));
	return last < CACurrentMediaTime() - started;
}

// filmEnd gives the keys back to the app that had them.
void filmEnd(void) {
	onMain(^{
		[backdrop orderOut:nil];
		[before activateWithOptions:0];
	});
}
