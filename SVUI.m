/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SVUI.h"

@implementation SVFlipView
- (BOOL)isFlipped { return YES; }
@end

NSString *const SVDragType = @"org.nextbsd.Server.jail";

/* A row whose label area starts a drag; its buttons still work. */
@implementation SVDragRow
- (BOOL)isFlipped { return YES; }
- (void)dealloc { [payload release]; [super dealloc]; }
- (void)setPayload:(NSString *)p { ASSIGN(payload, p); }

- (NSView *)hitTest:(NSPoint)p
{
	NSView *v = [super hitTest:p];

	/* Buttons and switches take their own clicks; the rest drags. */
	return [v isKindOfClass:[NSControl class]] && ![v isKindOfClass:
	    [NSTextField class]] ? v : (v ? self : nil);
}

- (NSDragOperation)draggingSourceOperationMaskForLocal:(BOOL)local
{
	return NSDragOperationMove | NSDragOperationCopy;
}

- (void)mouseDragged:(NSEvent *)e
{
	NSPasteboard *pb;
	NSImage *img;
	NSString *t;
	NSDictionary *a;
	NSSize sz;
	NSPoint at;

	if (payload == nil)
		return;
	pb = [NSPasteboard pasteboardWithName:NSDragPboard];
	[pb declareTypes:[NSArray arrayWithObject:SVDragType] owner:nil];
	[pb setString:payload forType:SVDragType];
	t = [[payload componentsSeparatedByString:@"\n"] lastObject];
	t = [t stringByAppendingString:@".local"];
	a = [NSDictionary dictionaryWithObject:[NSFont boldSystemFontOfSize:12]
	    forKey:NSFontAttributeName];
	sz = [t sizeWithAttributes:a];
	sz.width += 16;
	sz.height += 8;
	img = [[[NSImage alloc] initWithSize:sz] autorelease];
	[img lockFocus];
	[[NSColor colorWithCalibratedRed:0.1 green:0.62 blue:0.78 alpha:0.9] set];
	NSRectFill(NSMakeRect(0, 0, sz.width, sz.height));
	[t drawAtPoint:NSMakePoint(8, 4) withAttributes:
	    [NSDictionary dictionaryWithObjectsAndKeys:[NSFont boldSystemFontOfSize:12],
	    NSFontAttributeName, [NSColor whiteColor],
	    NSForegroundColorAttributeName, nil]];
	[img unlockFocus];
	at = [self convertPoint:[e locationInWindow] fromView:nil];
	at.y += sz.height / 2;
	at.x -= 10;
	[self dragImage:img at:at offset:NSZeroSize event:e pasteboard:pb
	    source:self slideBack:YES];
}
@end

NSColor *
SVGrey(void)
{
	return [NSColor colorWithCalibratedWhite:0.55 alpha:1];
}

/* The height `s` needs in `font` at `width`, wrapped at word boundaries. */
CGFloat
SVTextHeight(NSString *s, NSFont *font, CGFloat width)
{
	NSArray *paras = [s componentsSeparatedByString:@"\n"];
	NSEnumerator *e = [paras objectEnumerator];
	NSString *para;
	CGFloat lh = [font defaultLineHeightForFont] + 1;
	int lines = 0;

	while ((para = [e nextObject]) != nil) {
		NSArray *words = [para componentsSeparatedByString:@" "];
		NSEnumerator *we = [words objectEnumerator];
		NSString *w;
		CGFloat x = 0, space = [font widthOfString:@" "];

		lines++;
		while ((w = [we nextObject]) != nil) {
			CGFloat ww = [font widthOfString:w];
			if (x > 0 && x + space + ww > width - 4) {
				lines++;
				x = ww;
			} else
				x += (x > 0 ? space : 0) + ww;
		}
	}
	return lines * lh + 2;
}

NSTextField *
SVLabel(NSString *s, CGFloat size, BOOL bold)
{
	NSTextField *t = [[[NSTextField alloc] initWithFrame:
	    NSMakeRect(0, 0, 100, 20)] autorelease];

	[t setStringValue:s ? s : @""];
	[t setEditable:NO];
	[t setSelectable:NO];
	[t setBezeled:NO];
	[t setBordered:NO];
	[t setDrawsBackground:NO];
	[t setFont:bold ? [NSFont boldSystemFontOfSize:size] :
	    [NSFont systemFontOfSize:size]];
	return t;
}

NSButton *
SVButton(NSString *title, id target, SEL action, id object)
{
	NSButton *b = [[[NSButton alloc] initWithFrame:
	    NSMakeRect(0, 0, 100, 24)] autorelease];

	[b setTitle:title];
	[b setBezelStyle:NSRoundedBezelStyle];
	[b setTarget:target];
	[b setAction:action];
	[[b cell] setRepresentedObject:object];
	[b sizeToFit];
	if ([b frame].size.width < SV_BUTTON_MIN_W)
		[b setFrameSize:NSMakeSize(SV_BUTTON_MIN_W,
		    [b frame].size.height)];
	return b;
}

NSButton *
SVCheck(NSString *title, BOOL on, id target, SEL action, id object)
{
	NSButton *b = [[[NSButton alloc] initWithFrame:
	    NSMakeRect(0, 0, 100, 20)] autorelease];

	[b setButtonType:NSSwitchButton];
	[b setTitle:title];
	[b setState:on ? NSOnState : NSOffState];
	[b setTarget:target];
	[b setAction:action];
	[[b cell] setRepresentedObject:object];
	[b sizeToFit];
	return b;
}

NSString *
SVBytes(double b)
{
	if (b >= 1e12)
		return [NSString stringWithFormat:@"%.1f TB", b / 1e12];
	if (b >= 1e9)
		return [NSString stringWithFormat:@"%.1f GB", b / 1e9];
	if (b >= 1e6)
		return [NSString stringWithFormat:@"%.0f MB", b / 1e6];
	if (b >= 1e3)
		return [NSString stringWithFormat:@"%.0f KB", b / 1e3];
	return [NSString stringWithFormat:@"%.0f bytes", b];
}

/* A view that draws a rounded box around its area. */
@interface SVCardBox : NSView
@end
@implementation SVCardBox
- (BOOL)isFlipped { return YES; }
- (void)drawRect:(NSRect)r
{
	NSBezierPath *p = [NSBezierPath bezierPathWithRect:
	    NSInsetRect([self bounds], 0.5, 0.5)];

	/* An outline only, so it reads on light and dark themes alike. */
	[[NSColor colorWithCalibratedWhite:0.5 alpha:0.12] set];
	[p fill];
	[[NSColor colorWithCalibratedWhite:0.5 alpha:0.55] set];
	[p stroke];
}
@end

@interface SVBar : NSView
{
@public
	double fraction;
}
@end
@implementation SVBar
- (void)drawRect:(NSRect)r
{
	NSRect b = [self bounds], f = b;

	[[NSColor colorWithCalibratedWhite:0.5 alpha:0.3] set];
	NSRectFillUsingOperation(b, NSCompositeSourceOver);
	f.size.width = b.size.width * (fraction < 0 ? 0 : fraction > 1 ? 1 : fraction);
	[(fraction > 0.85 ? [NSColor colorWithCalibratedRed:0.9 green:0.6
	    blue:0.1 alpha:1] : [NSColor colorWithCalibratedRed:0.1 green:0.62
	    blue:0.78 alpha:1]) set];
	NSRectFill(f);
}
@end

@implementation SVPage

- (id)initWithView:(NSView *)v width:(CGFloat)w
{
	if ((self = [super init]) != nil) {
		view = v;
		width = w;
		margin = SV_SIDE_MARGIN;
		y = SV_TOP_MARGIN;
	}
	return self;
}

- (CGFloat)y { return y; }
- (void)space:(CGFloat)h { y += h; }

- (NSTextField *)addLabel:(NSString *)s size:(CGFloat)size bold:(BOOL)bold
    grey:(BOOL)grey wrap:(BOOL)wrap
{
	NSTextField *t = SVLabel(s, size, bold);
	CGFloat w = width - 2 * margin;
	NSSize need;

	if (grey)
		[t setTextColor:SVGrey()];
	if (wrap) {
		[[t cell] setWraps:YES];
		need = NSMakeSize(w, SVTextHeight(s, [t font], w));
		[t setFrame:NSMakeRect(margin, y, w, need.height + 2)];
	} else {
		[t sizeToFit];
		[t setFrame:NSMakeRect(margin, y, w, [t frame].size.height)];
	}
	[view addSubview:t];
	y += [t frame].size.height + 4;
	return t;
}

- (NSTextField *)title:(NSString *)s
{
	NSTextField *t = [self addLabel:s size:18 bold:YES grey:NO wrap:NO];
	[self space:6];
	return t;
}
- (NSTextField *)heading:(NSString *)s
{
	[self space:6];
	return [self addLabel:s size:13 bold:YES grey:NO wrap:NO];
}
- (NSTextField *)text:(NSString *)s
{
	return [self addLabel:s size:12 bold:NO grey:NO wrap:YES];
}
- (NSTextField *)note:(NSString *)s
{
	return [self addLabel:s size:11 bold:NO grey:YES wrap:YES];
}

- (NSView *)row:(NSString *)label detail:(NSString *)detail
	buttons:(NSArray *)buttons
{
	CGFloat inner = width - 2 * margin, bw = 0, textw, h, x;
	NSEnumerator *e = [buttons objectEnumerator];
	NSView *b, *r;
	NSTextField *l = SVLabel(label, 12, YES), *d = nil;
	BOOL below;

	while ((b = [e nextObject]) != nil)
		bw += [b frame].size.width + SV_BUTTON_GAP;
	textw = [[l font] widthOfString:label ? label : @""];
	if (detail) {
		d = SVLabel(detail, 11, NO);
		[d setTextColor:SVGrey()];
		textw = MAX(textw, [[d font] widthOfString:detail]);
	}
	/* Buttons beside the text when both fit, else on a line below it. */
	below = [buttons count] > 0 && textw + 12 > inner - bw;
	h = (detail ? 38 : 26) + (below ? 30 : 0);
	r = [[[SVFlipView alloc] initWithFrame:
	    NSMakeRect(margin, y, inner, h)] autorelease];
	x = inner;
	e = [buttons reverseObjectEnumerator];
	while ((b = [e nextObject]) != nil) {
		NSSize sz = [b frame].size;
		x -= sz.width;
		[b setFrameOrigin:NSMakePoint(below ? x : x,
		    below ? h - 28 : ((detail ? 38 : 26) - sz.height) / 2)];
		[r addSubview:b];
		x -= SV_BUTTON_GAP;
	}
	textw = below || [buttons count] == 0 ? inner : x - 4;
	[l setFrame:NSMakeRect(0, detail ? 2 : 4, textw, 18)];
	[r addSubview:l];
	if (d != nil) {
		[d setFrame:NSMakeRect(0, 20, textw, 16)];
		[r addSubview:d];
	}
	[view addSubview:r];
	y += h + 4;
	return r;
}

- (NSView *)row:(NSString *)label detail:(NSString *)detail
	buttons:(NSArray *)buttons drag:(NSString *)payload
{
	NSView *r = [self row:label detail:detail buttons:buttons];
	SVDragRow *d = [[[SVDragRow alloc] initWithFrame:[r frame]] autorelease];
	NSArray *subs = [[[r subviews] copy] autorelease];
	NSEnumerator *e = [subs objectEnumerator];
	NSView *v;

	/* The same row, as a view that can be dragged. */
	[d setPayload:payload];
	while ((v = [e nextObject]) != nil) {
		[v retain];
		[v removeFromSuperview];
		[d addSubview:v];
		[v release];
	}
	[[r superview] replaceSubview:r with:d];
	return d;
}

- (void)buttons:(NSArray *)buttons
{
	CGFloat x = margin, h = 0;
	NSEnumerator *e = [buttons objectEnumerator];
	NSView *b;

	while ((b = [e nextObject]) != nil) {
		[b setFrameOrigin:NSMakePoint(x, y)];
		[view addSubview:b];
		x += [b frame].size.width + SV_BUTTON_GAP;
		if ([b frame].size.height > h)
			h = [b frame].size.height;
	}
	y += h + 6;
}

- (void)beginCard:(NSString *)title
{
	SVCardBox *box = [[[SVCardBox alloc] initWithFrame:
	    NSMakeRect(margin - 8, y, width - 2 * margin + 16, 10)] autorelease];

	[box setAutoresizingMask:NSViewNotSizable];
	[view addSubview:box positioned:NSWindowBelow relativeTo:nil];
	cardStart = y;
	cardBox = box;
	y += 8;
	if (title)
		[self addLabel:title size:13 bold:YES grey:NO wrap:NO];
}

- (void)endCard
{
	y += 6;
	[cardBox setFrameSize:NSMakeSize([cardBox frame].size.width, y - cardStart)];
	y += 12;
	cardBox = nil;
}

- (void)bar:(double)fraction label:(NSString *)label
{
	SVBar *b = [[[SVBar alloc] initWithFrame:
	    NSMakeRect(margin, y, width - 2 * margin, 8)] autorelease];

	b->fraction = fraction;
	[view addSubview:b];
	y += 12;
	if (label)
		[self note:label];
}

- (void)finish
{
	[view setFrameSize:NSMakeSize(width, y + SV_BOTTOM_MARGIN)];
}
@end

/* ---- SVForm ----------------------------------------------------------- */

/* A form 420 wide, its fields filling it but for the margins. */
#define	SV_FORM_W	420.0
#define	SV_FORM_INNER	(SV_FORM_W - 2 * SV_SIDE_MARGIN)

@implementation SVForm

- (id)initWithTitle:(NSString *)title text:(NSString *)text
{
	NSTextField *t;

	if ((self = [super init]) == nil)
		return nil;
	panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, SV_FORM_W, 400)
	    styleMask:NSTitledWindowMask backing:NSBackingStoreBuffered defer:YES];
	[panel setTitle:title];
	[panel setContentView:[[[SVFlipView alloc] initWithFrame:
	    NSMakeRect(0, 0, SV_FORM_W, 400)] autorelease]];
	fields = [NSMutableArray new];
	y = SV_TOP_MARGIN;
	t = SVLabel(title, 14, YES);
	[t setFrame:NSMakeRect(SV_SIDE_MARGIN, y, SV_FORM_INNER, 20)];
	[[panel contentView] addSubview:t];
	y += 20 + SV_LABEL_GAP;
	if (text)
		[self note:text];
	return self;
}

- (void)dealloc
{
	[panel release];
	[fields release];
	[super dealloc];
}

- (NSPanel *)panel { return panel; }

- (void)note:(NSString *)s
{
	NSTextField *t = SVLabel(s, 12, NO);
	NSSize need;

	[[t cell] setWraps:YES];
	need = NSMakeSize(SV_FORM_INNER, SVTextHeight(s, [t font],
	    SV_FORM_INNER));
	[t setFrame:NSMakeRect(SV_SIDE_MARGIN, y, SV_FORM_INNER,
	    need.height + 2)];
	[[panel contentView] addSubview:t];
	y += need.height + SV_LABEL_GAP;
}

- (NSTextField *)field:(NSString *)label value:(NSString *)value secure:(BOOL)s
{
	NSTextField *l = SVLabel(label, 12, NO), *f;

	[l setFrame:NSMakeRect(SV_SIDE_MARGIN, y, SV_FORM_INNER, 18)];
	[[panel contentView] addSubview:l];
	y += 18 + SV_LABEL_GAP;
	f = s ? [[[NSSecureTextField alloc] initWithFrame:
	    NSMakeRect(SV_SIDE_MARGIN, y, SV_FORM_INNER, SV_FIELD_H)]
	    autorelease] :
	    [[[NSTextField alloc] initWithFrame:NSMakeRect(SV_SIDE_MARGIN, y,
	    SV_FORM_INNER, SV_FIELD_H)] autorelease];
	[f setStringValue:value ? value : @""];
	[[panel contentView] addSubview:f];
	[fields addObject:f];
	if ([fields count] == 1)
		[panel setInitialFirstResponder:f];
	y += SV_FIELD_H + SV_STACK_GAP;
	return f;
}

- (NSPopUpButton *)popup:(NSString *)label items:(NSArray *)items
{
	NSTextField *l = SVLabel(label, 12, NO);
	NSPopUpButton *p;

	[l setFrame:NSMakeRect(SV_SIDE_MARGIN, y, SV_FORM_INNER, 18)];
	[[panel contentView] addSubview:l];
	y += 18 + SV_LABEL_GAP;
	p = [[[NSPopUpButton alloc] initWithFrame:NSMakeRect(SV_SIDE_MARGIN, y,
	    SV_FORM_INNER, SV_FIELD_H) pullsDown:NO] autorelease];
	[p addItemsWithTitles:items];
	[[panel contentView] addSubview:p];
	y += SV_FIELD_H + SV_STACK_GAP;
	return p;
}

- (NSButton *)check:(NSString *)label on:(BOOL)on
{
	NSButton *b = SVCheck(label, on, nil, NULL, nil);

	[b setFrameOrigin:NSMakePoint(SV_SIDE_MARGIN, y)];
	[[panel contentView] addSubview:b];
	y += SV_CHECK_LINE;
	return b;
}

- (void)setMessage:(NSString *)s
{
	if (message == nil) {
		message = SVLabel(@"", 12, NO);
		[message setTextColor:[NSColor colorWithCalibratedRed:0.75 green:0.1
		    blue:0.1 alpha:1]];
		[[message cell] setWraps:YES];
		[[panel contentView] addSubview:message];
	}
	[message setStringValue:s ? s : @""];
}

- (void)ok:(id)sender
{
	[NSApp stopModalWithCode:NSOKButton];
}

- (void)cancel:(id)sender
{
	[NSApp stopModalWithCode:NSCancelButton];
}

- (BOOL)runWithButton:(NSString *)ok
{
	NSRect fr;
	NSInteger code;

	/* Laid out once: a run after a refusal shows the same form with its
	 * message, not a second set of buttons. */
	if (!laidOut) {
		NSButton *b1 = SVButton(ok, self, @selector(ok:), nil);
		NSButton *b2 = SVButton(@"Cancel", self, @selector(cancel:), nil);

		laidOut = YES;
		[self setMessage:message ? [message stringValue] : @""];
		[message setFrame:NSMakeRect(SV_SIDE_MARGIN, y, SV_FORM_INNER,
		    34)];
		y += 34 + SV_LABEL_GAP;
		[b1 setKeyEquivalent:@"\r"];
		[b2 setKeyEquivalent:@"\e"];
		[b1 setFrameOrigin:NSMakePoint(SV_FORM_W - SV_SIDE_MARGIN -
		    [b1 frame].size.width, y)];
		[b2 setFrameOrigin:NSMakePoint(SV_FORM_W - SV_SIDE_MARGIN -
		    [b1 frame].size.width - SV_BUTTON_GAP -
		    [b2 frame].size.width, y)];
		[[panel contentView] addSubview:b1];
		[[panel contentView] addSubview:b2];
		y += MAX([b1 frame].size.height, [b2 frame].size.height) +
		    SV_BOTTOM_MARGIN;
		fr = [panel frame];
		fr.size = [panel frameRectForContentRect:NSMakeRect(0, 0,
		    SV_FORM_W, y)].size;
		[panel setFrame:fr display:NO];
		[[panel contentView] setFrameSize:NSMakeSize(SV_FORM_W, y)];
		[panel center];
	}
	code = [NSApp runModalForWindow:panel];
	[panel orderOut:nil];
	return code == NSOKButton;
}
@end

BOOL
SVConfirm(NSString *title, NSString *text, NSString *ok)
{
	return NSRunAlertPanel(title, @"%@", ok, @"Cancel", nil, text) ==
	    NSAlertDefaultReturn;
}

void
SVInform(NSString *title, NSString *text)
{
	NSRunAlertPanel(title, @"%@", @"OK", nil, nil, text);
}
