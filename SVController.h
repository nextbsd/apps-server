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
	SVBrowser *browser;

	NSMutableArray *computers;	/* SVConnection, This computer first */
	NSMutableDictionary *found;	/* name -> Bonjour info, on the network now */
	SVConnection *current;
	NSString *section;		/* "overview", "users", ... */

	/* serveradmin answers: computer name -> key -> JSON */
	NSMutableDictionary *cache;
	NSMutableDictionary *cpuHistory;	/* name -> NSMutableArray */
	NSMutableDictionary *busy;		/* name -> what's running now */
	NSMutableDictionary *progress;		/* name -> a running job's progress */
	NSTimer *poll;
	NSString *logSearch;
	/* Saves into ~/Downloads running now: key -> state (see download:) */
	NSMutableDictionary *saves;
	NSTimer *saveTimer;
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
/* A long change with progress where the computer offers it (a running
 * job's card in its section; Cancel stops it), else like change:. */
- (void)job:(NSArray *)args on:(SVConnection *)c busy:(NSString *)what
	then:(void (^)(id json))then;
- (NSMutableDictionary *)progressFor:(SVConnection *)c;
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
- (void)renderProgress:(SVPage *)p state:(NSMutableDictionary *)st;
- (void)renderNetboot:(SVPage *)p;
- (void)renderLogs:(SVPage *)p;
- (void)loadSection:(NSString *)s for:(SVConnection *)c;
@end
