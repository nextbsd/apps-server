/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * SVController: Server's one window. The sidebar lists This computer and
 * every NextBSD computer Bonjour finds (never one added by hand), then the
 * sections; the right side is the chosen section of the chosen computer,
 * rebuilt from serveradmin's answers each time something changes.
 */

#import <AppKit/AppKit.h>
#import "SVBrowser.h"
#import "SVConnection.h"
#import "SVUI.h"

@interface SVController : NSObject <SVBrowserDelegate>
{
	NSWindow *window;
	NSScrollView *sideScroll, *mainScroll;
	SVFlipView *side, *page;
	NSButton *advancedCheck;
	SVBrowser *browser;

	NSMutableArray *computers;	/* SVConnection, This computer first */
	NSMutableDictionary *found;	/* name -> Bonjour info, on the network now */
	SVConnection *current;
	NSString *section;		/* "overview", "users", ... */
	BOOL advanced;

	/* serveradmin answers: computer name -> key -> JSON */
	NSMutableDictionary *cache;
	NSMutableDictionary *cpuHistory;	/* name -> NSMutableArray */
	NSMutableDictionary *busy;		/* name -> what's running now */
	NSTimer *poll;
	NSString *logSearch;
}
- (void)render;
- (void)load;
- (id)cached:(NSString *)key;
- (void)store:(id)json key:(NSString *)key for:(SVConnection *)c;
- (void)setBusy:(NSString *)what for:(SVConnection *)c;
- (NSString *)busyFor:(SVConnection *)c;
/* Run a change, then reload the section; errors are shown. */
- (void)change:(NSArray *)args on:(SVConnection *)c busy:(NSString *)what;
- (void)change:(NSArray *)args on:(SVConnection *)c busy:(NSString *)what
	  then:(void (^)(id json))then;
- (NSArray *)otherConnected;
- (NSString *)displayName:(SVConnection *)c;
@end

/* The sections, in SVSections.m. */
@interface SVController (Sections)
- (void)renderOverview:(SVPage *)p;
- (void)renderUsers:(SVPage *)p;
- (void)renderUpdates:(SVPage *)p;
- (void)renderStorage:(SVPage *)p;
- (void)renderJails:(SVPage *)p;
- (void)renderLogs:(SVPage *)p;
- (void)renderTerminal:(SVPage *)p;
- (void)renderFiles:(SVPage *)p;
- (void)loadSection:(NSString *)s for:(SVConnection *)c;
@end
