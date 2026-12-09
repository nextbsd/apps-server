/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * SVUI: the small pieces Server's views are built from. A section is a
 * flipped page laid out top to bottom by an SVPage, the way the mockup's
 * render() builds HTML: rebuilt from the current answers each time.
 */

#import <AppKit/AppKit.h>

/* Spacing from the theme's AppearanceMetrics.h (nextbsd/nextbsd#871). */
#define	SV_SIDE_MARGIN	24.0	/* METRICS_CONTENT_SIDE_MARGIN */
#define	SV_TOP_MARGIN	15.0	/* METRICS_CONTENT_TOP_MARGIN */
#define	SV_BOTTOM_MARGIN 20.0	/* METRICS_CONTENT_BOTTOM_MARGIN */
#define	SV_BUTTON_MIN_W	100.0	/* METRICS_BUTTON_MIN_WIDTH */
#define	SV_BUTTON_GAP	12.0	/* METRICS_BUTTON_HORIZ_INTERSPACE */
#define	SV_FIELD_H	22.0	/* METRICS_TEXT_INPUT_FIELD_HEIGHT */
#define	SV_CHECK_LINE	20.0	/* METRICS_RADIO_BUTTON_LINE_SPACING */
#define	SV_LABEL_GAP	8.0	/* METRICS_SPACE_8: a control and its label */
#define	SV_STACK_GAP	16.0	/* METRICS_SPACE_16: two controls stacked */
#define	SV_GROUP_GAP	20.0	/* METRICS_SPACE_20: two groups */

@interface SVFlipView : NSView
@end

/* Lays out rows top to bottom inside a flipped view. */
@interface SVPage : NSObject
{
	NSView *view;
	CGFloat y, width, margin;
	CGFloat cardStart;
	NSView *cardBox;
}
- (id)initWithView:(NSView *)v width:(CGFloat)w;
- (CGFloat)y;
- (void)space:(CGFloat)h;
/* A title, a paragraph, a small grey note. */
- (NSTextField *)title:(NSString *)s;
- (NSTextField *)heading:(NSString *)s;
- (NSTextField *)text:(NSString *)s;
- (NSTextField *)note:(NSString *)s;
/* A row: a label on the left, buttons on the right. Returns the row. */
- (NSView *)row:(NSString *)label detail:(NSString *)detail
	buttons:(NSArray *)buttons;
/* A row that can be dragged (a jail onto another computer); `payload`
 * goes on the pasteboard as SVDragType. */
- (NSView *)row:(NSString *)label detail:(NSString *)detail
	buttons:(NSArray *)buttons drag:(NSString *)payload;
/* Buttons in a line, left to right. */
- (void)buttons:(NSArray *)buttons;
/* A box drawn around the rows added between begin and end. */
- (void)beginCard:(NSString *)title;
- (void)endCard;
/* A bar from 0 to 1. */
- (void)bar:(double)fraction label:(NSString *)label;
- (void)finish;	/* size the view to its content */
@end

extern NSString *const SVDragType;

@interface SVDragRow : NSView
{
	NSString *payload;
}
- (void)setPayload:(NSString *)p;
@end

NSTextField *SVLabel(NSString *s, CGFloat size, BOOL bold);
NSButton *SVButton(NSString *title, id target, SEL action, id object);
NSButton *SVCheck(NSString *title, BOOL on, id target, SEL action, id object);
NSString *SVBytes(double bytes);	/* "1.2 GB" */
NSColor *SVGrey(void);	/* secondary text, readable on light and dark */

/*
 * SVForm: a small modal panel with fields and a default button, the
 * desktop's way of asking for a name or a password.
 */
@interface SVForm : NSObject
{
	NSPanel *panel;
	NSMutableArray *fields;
	NSMutableArray *rowsView;
	NSTextField *message;
	CGFloat y;
	NSInteger result;
	BOOL laidOut;
}
- (id)initWithTitle:(NSString *)title text:(NSString *)text;
- (NSTextField *)field:(NSString *)label value:(NSString *)value secure:(BOOL)s;
- (NSPopUpButton *)popup:(NSString *)label items:(NSArray *)items;
- (NSButton *)check:(NSString *)label on:(BOOL)on;
- (void)note:(NSString *)s;
- (void)setMessage:(NSString *)s;	/* shown in red, above the buttons */
/* Run modally; YES if the default button was pressed. */
- (BOOL)runWithButton:(NSString *)ok;
- (NSPanel *)panel;
@end

/* A yes/no question. */
BOOL SVConfirm(NSString *title, NSString *text, NSString *ok);
void SVInform(NSString *title, NSString *text);
