/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SVController.h"

#define	SIDE_W		230
#define	KNOWN_KEY	@"KnownComputers"

static NSArray *
SVSections(void)
{
	return [NSArray arrayWithObjects:@"overview", @"users", @"software",
	    @"storage", @"jails", @"netboot", @"logs", nil];
}

static NSString *
SVSectionTitle(NSString *s)
{
	NSDictionary *t = [NSDictionary dictionaryWithObjectsAndKeys:
	    @"Overview", @"overview", @"Users", @"users", @"Updates", @"software",
	    @"Storage", @"storage", @"Jails", @"jails",
	    @"Network Boot", @"netboot", @"Logs", @"logs", nil];
	return [t objectForKey:s];
}

/* A computer in the sidebar: drop a jail on it to move or clone the jail
 * there, or files to copy them there. */
@interface SVDropButton : NSButton
{
@public
	SVController *controller;
	BOOL over;
	BOOL chosen;
}
@end

@interface SVController (Drops)
- (BOOL)canDropOn:(SVConnection *)c;
- (void)dropJail:(NSString *)payload on:(SVConnection *)c;
- (void)dropFiles:(NSArray *)files on:(SVConnection *)c;
- (NSMenu *)menuFor:(SVConnection *)c;
@end

@implementation SVDropButton
- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)info
{
	SVConnection *c = [[self cell] representedObject];

	if (![controller canDropOn:c])
		return NSDragOperationNone;
	over = YES;
	[self setBordered:YES];
	[self setNeedsDisplay:YES];
	return [[[info draggingPasteboard] types] containsObject:SVDragType] ?
	    NSDragOperationMove : NSDragOperationCopy;
}

- (void)draggingExited:(id <NSDraggingInfo>)info
{
	over = NO;
	[self setBordered:chosen];
	[self setNeedsDisplay:YES];
}

- (BOOL)prepareForDragOperation:(id <NSDraggingInfo>)info
{
	return [controller canDropOn:[[self cell] representedObject]];
}

- (BOOL)performDragOperation:(id <NSDraggingInfo>)info
{
	NSPasteboard *pb = [info draggingPasteboard];
	SVConnection *c = [[self cell] representedObject];

	over = NO;
	[self setBordered:chosen];
	if ([[pb types] containsObject:SVDragType])
		[controller dropJail:[pb stringForType:SVDragType] on:c];
	else if ([[pb types] containsObject:NSFilenamesPboardType])
		[controller dropFiles:[pb propertyListForType:NSFilenamesPboardType]
		    on:c];
	else
		return NO;
	return YES;
}

/* Right-click: Remove from Sidebar, for a computer marked Away. */
- (NSMenu *)menuForEvent:(NSEvent *)e
{
	return [controller menuFor:[[self cell] representedObject]];
}
@end

@implementation SVController

- (id)init
{
	NSString *me;

	if ((self = [super init]) == nil)
		return nil;
	computers = [NSMutableArray new];
	found = [NSMutableDictionary new];
	cache = [NSMutableDictionary new];
	cpuHistory = [NSMutableDictionary new];
	busy = [NSMutableDictionary new];
	progress = [NSMutableDictionary new];
	saves = [NSMutableDictionary new];
	section = [@"overview" retain];
	me = [[[[NSProcessInfo processInfo] hostName]
	    componentsSeparatedByString:@"."] objectAtIndex:0];
	[computers addObject:[[[SVConnection alloc] initWithName:me
	    host:@"localhost" local:YES] autorelease]];
	current = [computers objectAtIndex:0];
	[self restoreKnown];
	return self;
}

/* Computers opened before stay listed while they sleep or are away. */
- (void)restoreKnown
{
	NSDictionary *k = [[NSUserDefaults standardUserDefaults]
	    dictionaryForKey:KNOWN_KEY];
	NSEnumerator *e = [[[k allKeys] sortedArrayUsingSelector:
	    @selector(caseInsensitiveCompare:)] objectEnumerator];
	NSString *n;

	while ((n = [e nextObject]) != nil) {
		NSDictionary *i = [k objectForKey:n];
		[computers addObject:[[[SVConnection alloc] initWithName:n
		    host:[i objectForKey:@"host"] local:NO] autorelease]];
	}
}

- (void)remember:(SVConnection *)c
{
	NSMutableDictionary *k;
	NSDictionary *info = [found objectForKey:[c name]];

	if ([c isLocal])
		return;
	k = [NSMutableDictionary dictionaryWithDictionary:
	    [[NSUserDefaults standardUserDefaults] dictionaryForKey:KNOWN_KEY]];
	[k setObject:[NSDictionary dictionaryWithObjectsAndKeys:[c host], @"host",
	    info ? [info objectForKey:@"model"] : @"", @"model", nil]
	    forKey:[c name]];
	[[NSUserDefaults standardUserDefaults] setObject:k forKey:KNOWN_KEY];
}

- (BOOL)isKnown:(NSString *)name
{
	return [[[NSUserDefaults standardUserDefaults] dictionaryForKey:KNOWN_KEY]
	    objectForKey:name] != nil;
}

/* Opened before, not on the network now, and not connected: the sidebar
 * says Away. */
- (BOOL)isAway:(SVConnection *)c
{
	if ([c isLocal] || [found objectForKey:[c name]] != nil)
		return NO;
	return [c state] == SVStateUnknown || [c state] == SVStateFailed;
}

- (NSMenu *)menuFor:(SVConnection *)c
{
	NSMenu *m;
	NSMenuItem *i;

	if (c == nil || ![self isAway:c])
		return nil;
	m = [[[NSMenu alloc] initWithTitle:[c name]] autorelease];
	i = (NSMenuItem *)[m addItemWithTitle:@"Remove from Sidebar"
	    action:@selector(forget:) keyEquivalent:@""];
	[i setTarget:self];
	[i setRepresentedObject:c];
	return m;
}

/* Forget a computer that's away: it leaves the sidebar and isn't listed
 * again at the next start. If it comes back on the network it shows up
 * like any other computer. */
- (void)forget:(id)sender
{
	SVConnection *c = [[[sender representedObject] retain] autorelease];
	NSMutableDictionary *k;

	if (c == nil || ![self isAway:c] || ![computers containsObject:c])
		return;
	if ([self busyFor:c] != nil) {
		SVInform(@"Remove from Sidebar", [NSString stringWithFormat:
		    @"%@ is still busy: %@. Remove it when that's done.",
		    [c name], [self busyFor:c]]);
		return;
	}
	k = [NSMutableDictionary dictionaryWithDictionary:
	    [[NSUserDefaults standardUserDefaults] dictionaryForKey:KNOWN_KEY]];
	[k removeObjectForKey:[c name]];
	[[NSUserDefaults standardUserDefaults] setObject:k forKey:KNOWN_KEY];
	[cache removeObjectForKey:[c name]];
	[cpuHistory removeObjectForKey:[c name]];
	[progress removeObjectForKey:[c name]];
	[computers removeObject:c];
	if (c == current)
		[self select:[computers objectAtIndex:0]];
	else
		[self render];
}

- (SVConnection *)computerNamed:(NSString *)n
{
	NSEnumerator *e = [computers objectEnumerator];
	SVConnection *c;

	while ((c = [e nextObject]) != nil)
		if ([[c name] caseInsensitiveCompare:n] == NSOrderedSame)
			return c;
	return nil;
}

- (NSString *)displayName:(SVConnection *)c
{
	return [c isLocal] ? @"This computer" : [c name];
}

/* ---- window ----------------------------------------------------------- */

- (void)applicationDidFinishLaunching:(NSNotification *)n
{
	NSRect r = NSMakeRect(120, 120, 1000, 660);
	NSView *content;
	NSBox *line;

	window = [[NSWindow alloc] initWithContentRect:r
	    styleMask:NSTitledWindowMask | NSClosableWindowMask |
	    NSMiniaturizableWindowMask | NSResizableWindowMask
	    backing:NSBackingStoreBuffered defer:NO];
	[window setTitle:@"Server"];
	[window setMinSize:NSMakeSize(760, 480)];
	[window setDelegate:self];
	content = [window contentView];

	sideScroll = [[NSScrollView alloc] initWithFrame:
	    NSMakeRect(0, 0, SIDE_W, r.size.height)];
	[sideScroll setHasVerticalScroller:YES];
	[sideScroll setAutohidesScrollers:YES];
	[sideScroll setAutoresizingMask:NSViewHeightSizable];
	[sideScroll setBorderType:NSNoBorder];
	side = [[SVFlipView alloc] initWithFrame:NSMakeRect(0, 0, SIDE_W, 400)];
	[sideScroll setDocumentView:side];
	[content addSubview:sideScroll];

	line = [[[NSBox alloc] initWithFrame:NSMakeRect(SIDE_W, 0, 1,
	    r.size.height)] autorelease];
	[line setBoxType:NSBoxSeparator];
	[line setAutoresizingMask:NSViewHeightSizable];
	[content addSubview:line];

	mainScroll = [[NSScrollView alloc] initWithFrame:
	    NSMakeRect(SIDE_W + 1, 0, r.size.width - SIDE_W - 1, r.size.height)];
	[mainScroll setHasVerticalScroller:YES];
	[mainScroll setAutohidesScrollers:YES];
	[mainScroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
	[mainScroll setBorderType:NSNoBorder];
	page = [[SVFlipView alloc] initWithFrame:NSMakeRect(0, 0, 600, 400)];
	[mainScroll setDocumentView:page];
	[content addSubview:mainScroll];

	[self buildMenu];
	[window makeKeyAndOrderFront:nil];

	browser = [[SVBrowser alloc] initWithDelegate:self];
	[browser start];
	poll = [[NSTimer scheduledTimerWithTimeInterval:10 target:self
	    selector:@selector(tick:) userInfo:nil repeats:YES] retain];
	[self select:current];
}

- (void)buildMenu
{
	NSMenu *m = [[[NSMenu alloc] initWithTitle:@"Server"] autorelease];
	NSMenu *info = [[[NSMenu alloc] initWithTitle:@"Info"] autorelease];
	NSMenuItem *i;

	[info addItemWithTitle:@"About Server" action:
	    @selector(orderFrontStandardInfoPanel:) keyEquivalent:@""];
	i = (NSMenuItem *)[m addItemWithTitle:@"Info" action:NULL keyEquivalent:@""];
	[m setSubmenu:info forItem:i];
	[m addItemWithTitle:@"Hide" action:@selector(hide:) keyEquivalent:@"h"];
	[m addItemWithTitle:@"Quit" action:@selector(terminate:)
	    keyEquivalent:@"q"];
	[NSApp setMainMenu:m];
}

- (void)showHelp:(id)sender
{
	[NSApp showHelp:sender];
}

- (void)windowWillClose:(NSNotification *)n
{
	[NSApp terminate:self];
}

- (void)windowDidResize:(NSNotification *)n
{
	[self render];
}

/* ---- Bonjour ---------------------------------------------------------- */

- (void)browserFound:(NSString *)name info:(NSDictionary *)info
{
	SVConnection *c;
	NSString *me = [[computers objectAtIndex:0] name];

	if ([name caseInsensitiveCompare:me] == NSOrderedSame)
		return;		/* that's This computer */
	[found setObject:info forKey:name];
	if ((c = [self computerNamed:name]) == nil) {
		c = [[[SVConnection alloc] initWithName:name
		    host:[info objectForKey:@"host"] local:NO] autorelease];
		[computers addObject:c];
	}
	[self render];
}

- (void)browserLost:(NSString *)name
{
	SVConnection *c = [self computerNamed:name];

	[found removeObjectForKey:name];
	/* One never opened drops off; one opened stays, marked away. */
	if (c != nil && ![c isLocal] && ![self isKnown:name] && c != current)
		[computers removeObject:c];
	[self render];
}

/* ---- data ------------------------------------------------------------- */

- (id)cached:(NSString *)key
{
	return [[cache objectForKey:[current name]] objectForKey:key];
}

- (void)store:(id)json key:(NSString *)key for:(SVConnection *)c
{
	NSMutableDictionary *d = [cache objectForKey:[c name]];

	if (d == nil) {
		d = [NSMutableDictionary dictionary];
		[cache setObject:d forKey:[c name]];
	}
	if (json != nil)
		[d setObject:json forKey:key];
	else
		[d removeObjectForKey:key];
}

- (void)setBusy:(NSString *)what for:(SVConnection *)c
{
	if (what != nil)
		[busy setObject:what forKey:[c name]];
	else
		[busy removeObjectForKey:[c name]];
	if (c == current)
		[self render];
}

- (NSString *)busyFor:(SVConnection *)c
{
	return [busy objectForKey:[c name]];
}

- (void)change:(NSArray *)args on:(SVConnection *)c busy:(NSString *)what
	  then:(void (^)(id json))then
{
	void (^t)(id) = [[then copy] autorelease];

	[self setBusy:what for:c];
	[c run:args done:^(id json, NSString *err) {
		[self setBusy:nil for:c];
		if (err != nil)
			SVInform(what ? what : @"Server", err);
		else if (t != nil)
			t(json);
		[self loadSection:section for:c];
	}];
}

- (void)change:(NSArray *)args on:(SVConnection *)c busy:(NSString *)what
{
	[self change:args on:c busy:what then:nil];
}

- (NSMutableDictionary *)progressFor:(SVConnection *)c
{
	return [progress objectForKey:[c name]];
}

/* Fold one progress line into the job's state. */
static void
SVFoldProgress(NSMutableDictionary *st, NSDictionary *pr)
{
	NSString *line = [pr objectForKey:@"log"];
	double rate;

	if (line != nil) {
		NSMutableArray *log = [st objectForKey:@"log"];
		[log addObject:line];
		if ([log count] > 200)
			[log removeObjectAtIndex:0];
		return;
	}
	if ([pr objectForKey:@"step"] != nil) {
		/* A new step starts with no phase of its own yet: don't keep
		 * showing the last step's "Installing 2 of 2" while the jail
		 * starts (nextbsd/apps-server#20). */
		[st removeObjectsForKeys:[NSArray arrayWithObjects:@"phase",
		    @"n", @"of", @"package", @"bytes", @"size", @"host",
		    @"slowSince", nil]];
		[st setObject:[pr objectForKey:@"step"] forKey:@"step"];
		[st setObject:[pr objectForKey:@"label"] ?: @"" forKey:@"stepLabel"];
		[st setObject:[pr objectForKey:@"n"] ?: @0 forKey:@"stepN"];
		[st setObject:[pr objectForKey:@"of"] ?: @0 forKey:@"stepOf"];
		return;
	}
	[st addEntriesFromDictionary:pr];
	/* Slow: under 1 MB/s while downloading; noticed after 2 minutes. */
	rate = [[pr objectForKey:@"rate"] doubleValue];
	if ([[pr objectForKey:@"phase"] isEqual:@"download"] && rate > 0 &&
	    rate < 1024.0 * 1024.0) {
		if ([st objectForKey:@"slowSince"] == nil)
			[st setObject:[NSDate date] forKey:@"slowSince"];
	} else if (rate >= 1024.0 * 1024.0 ||
	    ![[pr objectForKey:@"phase"] isEqual:@"download"])
		[st removeObjectForKey:@"slowSince"];
}

- (void)job:(NSArray *)args on:(SVConnection *)c busy:(NSString *)what
	then:(void (^)(id json))then
{
	void (^t)(id) = [[then copy] autorelease];
	NSMutableDictionary *st;
	__block NSDate *drawn = nil;

	if (![c supports:@"progress"]) {
		[self change:args on:c busy:what then:then];
		return;
	}
	st = [NSMutableDictionary dictionaryWithObjectsAndKeys:what, @"title",
	    [NSMutableArray array], @"log", [NSDate date], @"started", nil];
	[progress setObject:st forKey:[c name]];
	[self setBusy:what for:c];
	[c run:args progress:^(NSDictionary *pr) {
		SVFoldProgress(st, pr);
		/* At most four redraws a second. */
		if (c == current && (drawn == nil ||
		    [[NSDate date] timeIntervalSinceDate:drawn] >= 0.25)) {
			[drawn release];
			drawn = [[NSDate date] retain];
			[self render];
		}
	} done:^(id json, NSString *err) {
		[drawn release];
		[progress removeObjectForKey:[c name]];
		[self setBusy:nil for:c];
		if (err != nil && ![err isEqual:@"Cancelled"])
			SVInform(what ? what : @"Server", err);
		else if (err == nil && t != nil)
			t(json);
		[self loadSection:section for:c];
	}];
}

- (NSArray *)otherConnected
{
	NSMutableArray *a = [NSMutableArray array];
	NSEnumerator *e = [computers objectEnumerator];
	SVConnection *c;

	while ((c = [e nextObject]) != nil)
		if (c != current && [c state] == SVStateConnected)
			[a addObject:c];
	return a;
}

- (void)tick:(NSTimer *)t
{
	if ([current state] != SVStateConnected)
		return;
	if ([section isEqual:@"overview"])
		[self loadSection:@"overview" for:current];
	else if ([section isEqual:@"software"] && [[[self cached:@"update"]
	    objectForKey:@"state"] isEqual:@"running"])
		[self loadSection:@"software" for:current];
	else if ([section isEqual:@"storage"] && [self anyScrubbing])
		[self loadSection:@"storage" for:current];
}

- (BOOL)anyScrubbing
{
	NSEnumerator *e = [[[self cached:@"pools"] objectForKey:@"pools"]
	    objectEnumerator];
	NSDictionary *p;

	while ((p = [e nextObject]) != nil)
		if ([[p objectForKey:@"scrubbing"] boolValue])
			return YES;
	return NO;
}

/* ---- selection and sign-in -------------------------------------------- */

- (void)select:(SVConnection *)c
{
	current = c;
	if ([c state] == SVStateUnknown || [c state] == SVStateFailed) {
		[c connect:^{
			if ([c state] == SVStateConnected) {
				[self remember:c];
				[self load];
			}
			[self render];
		}];
	} else
		[self load];
	[self render];
}

- (void)pickComputer:(id)sender
{
	[self select:[[sender cell] representedObject]];
}

- (void)pickSection:(id)sender
{
	ASSIGN(section, [[sender cell] representedObject]);
	[self load];
	[self render];
}

- (void)retry:(id)sender
{
	[current connect:^{
		if ([current state] == SVStateConnected) {
			[self remember:current];
			[self load];
		}
		[self render];
	}];
	[self render];
}

- (void)askPassword:(id)sender
{
	SVConnection *c = current;
	SVForm *f = [[[SVForm alloc] initWithTitle:[NSString stringWithFormat:
	    @"Connect to %@", [c name]] text:@"Asked once. Server then adds its "
	    "key to this computer and won't ask again."] autorelease];
	NSTextField *pw = [f field:[NSString stringWithFormat:
	    @"Password for root on %@", [c name]] value:@"" secure:YES];

	if ([c problem] != nil)
		[f setMessage:[c problem]];
	if (![f runWithButton:@"Connect"])
		return;
	[c connectWithPassword:[pw stringValue] done:^{
		if ([c state] == SVStateConnected) {
			[self remember:c];
			[self load];
		}
		[self render];
	}];
	[self render];
}

- (void)load
{
	if ([current state] == SVStateConnected)
		[self loadSection:section for:current];
}

/* ---- drawing ---------------------------------------------------------- */

- (NSButton *)sideButton:(NSString *)title detail:(NSString *)detail
		  chosen:(BOOL)chosen action:(SEL)a object:(id)o
		       y:(CGFloat)y
{
	NSButton *b = [[[NSButton alloc] initWithFrame:
	    NSMakeRect(8, y, SIDE_W - 16, detail ? 36 : 24)] autorelease];
	NSMutableAttributedString *t;
	NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle new] autorelease];

	[ps setAlignment:NSLeftTextAlignment];
	t = [[[NSMutableAttributedString alloc] initWithString:title attributes:
	    [NSDictionary dictionaryWithObjectsAndKeys:
	    chosen ? [NSFont boldSystemFontOfSize:12] : [NSFont systemFontOfSize:12],
	    NSFontAttributeName, ps, NSParagraphStyleAttributeName, nil]]
	    autorelease];
	if (detail)
		[t appendAttributedString:[[[NSAttributedString alloc]
		    initWithString:[@"\n" stringByAppendingString:detail]
		    attributes:[NSDictionary dictionaryWithObjectsAndKeys:
		    [NSFont systemFontOfSize:10], NSFontAttributeName,
		    SVGrey(), NSForegroundColorAttributeName,
		    ps, NSParagraphStyleAttributeName, nil]] autorelease]];
	[b setAttributedTitle:t];
	[b setBordered:chosen];
	[b setButtonType:NSMomentaryPushInButton];
	[b setAlignment:NSLeftTextAlignment];
	[b setTarget:self];
	[b setAction:a];
	[[b cell] setRepresentedObject:o];
	return b;
}

- (NSString *)stateText:(SVConnection *)c
{
	switch ([c state]) {
	case SVStateConnected:
		return [c isLocal] ? [[c status] objectForKey:@"hostname"] ?
		    [[c status] objectForKey:@"hostname"] : @"localhost" : [c host];
	case SVStateConnecting:
		return @"Connecting…";
	case SVStateNeedsPassword:
		return @"Not connected yet";
	case SVStateRefused:
		return @"Not NextBSD";
	case SVStateFailed:
		return [found objectForKey:[c name]] || [c isLocal] ?
		    @"Can't connect" : @"Away";
	default:
		return [found objectForKey:[c name]] ? [[found objectForKey:
		    [c name]] objectForKey:@"model"] : @"Away";
	}
}

- (void)renderSide
{
	CGFloat y = 10;
	NSEnumerator *e;
	SVConnection *c;
	NSTextField *h;
	NSString *s;
	BOOL first = YES;

	[[[side subviews] copy] autorelease];
	while ([[side subviews] count])
		[[[side subviews] lastObject] removeFromSuperview];
	e = [computers objectEnumerator];
	while ((c = [e nextObject]) != nil) {
		/* A computer that isn't NextBSD isn't listed (only while it's
		 * the one being looked at, to say why). */
		if ([c state] == SVStateRefused && c != current)
			continue;
		if (!first && ![c isLocal] && [[side subviews] count] == 1) {
			h = SVLabel(@"ON THIS NETWORK", 10, YES);
			[h setTextColor:SVGrey()];
			[h setFrame:NSMakeRect(14, y + 6, SIDE_W - 20, 14)];
			[side addSubview:h];
			y += 24;
		}
		{
			NSButton *b = [self sideButton:[self displayName:c]
			    detail:[self stateText:c] chosen:c == current
			    action:@selector(pickComputer:) object:c y:y];
			SVDropButton *db = [[[SVDropButton alloc] initWithFrame:
			    [b frame]] autorelease];

			/* The same button, accepting jails and files. */
			[db setAttributedTitle:[b attributedTitle]];
			[db setBordered:[b isBordered]];
			[db setButtonType:NSMomentaryPushInButton];
			[db setAlignment:NSLeftTextAlignment];
			[db setTarget:self];
			[db setAction:@selector(pickComputer:)];
			[[db cell] setRepresentedObject:c];
			db->controller = self;
			db->chosen = c == current;
			[db registerForDraggedTypes:[NSArray arrayWithObjects:
			    SVDragType, NSFilenamesPboardType, nil]];
			[side addSubview:db];
		}
		y += 40;
		first = NO;
	}
	y += 8;
	h = SVLabel([[self displayName:current] uppercaseString], 10, YES);
	[h setTextColor:SVGrey()];
	[h setFrame:NSMakeRect(14, y, SIDE_W - 20, 14)];
	[side addSubview:h];
	y += 20;
	e = [SVSections() objectEnumerator];
	while ((s = [e nextObject]) != nil) {
		NSString *title = SVSectionTitle(s);
		if ([s isEqual:@"software"] && [[[cache objectForKey:[current name]]
		    objectForKey:@"update"] objectForKey:@"pending"] &&
		    [[[[cache objectForKey:[current name]] objectForKey:@"update"]
		    objectForKey:@"pending"] boolValue])
			title = @"Updates  ●";
		NSButton *b = [self sideButton:title detail:nil
		    chosen:[s isEqual:section] action:@selector(pickSection:)
		    object:s y:y];
		[b setEnabled:[current state] == SVStateConnected];
		[side addSubview:b];
		y += 26;
	}
	[side setFrameSize:NSMakeSize(SIDE_W, y + 10)];
	[side setNeedsDisplay:YES];
}

- (void)render
{
	CGFloat w = [[mainScroll contentView] bounds].size.width;
	SVPage *p;
	NSString *b;

	if (window == nil)
		return;
	[self renderSide];
	while ([[page subviews] count])
		[[[page subviews] lastObject] removeFromSuperview];
	[page setFrameSize:NSMakeSize(w, 100)];
	p = [[[SVPage alloc] initWithView:page width:w] autorelease];

	switch ([current state]) {
	case SVStateConnecting:
	case SVStateUnknown:
		[p title:[self displayName:current]];
		[p text:[NSString stringWithFormat:@"Connecting to %@…",
		    [current host]]];
		[p finish];
		return;
	case SVStateNeedsPassword:
		[p title:[self displayName:current]];
		[p text:[NSString stringWithFormat:@"root on %@ has a password. "
		    "Type it once; Server then adds its key there and won't ask "
		    "again.", [current name]]];
		[p buttons:[NSArray arrayWithObject:SVButton(@"Connect…", self,
		    @selector(askPassword:), nil)]];
		[p finish];
		return;
	case SVStateRefused:
	case SVStateFailed:
		[p title:[self displayName:current]];
		[p text:[current problem] ? [current problem] : @"Can't connect."];
		if ([current isLocal] && [[current problem] rangeOfString:
		    @"Remote Login is off"].location != NSNotFound)
			[p note:@"Server manages this computer over Remote Login "
			    "(SSH) too. Turn on Remote Login to manage it."];
		if ([current state] == SVStateFailed)
			[p buttons:[NSArray arrayWithObject:SVButton(@"Try Again",
			    self, @selector(retry:), nil)]];
		[p finish];
		return;
	default:
		break;
	}
	/* A job with progress draws its own card in Jails and Network Boot. */
	if ((b = [self busyFor:current]) != nil && !([self progressFor:current] &&
	    ([section isEqual:@"jails"] || [section isEqual:@"netboot"])))
		[p note:[b stringByAppendingString:@"…"]];
	if ([section isEqual:@"overview"])
		[self renderOverview:p];
	else if ([section isEqual:@"users"])
		[self renderUsers:p];
	else if ([section isEqual:@"software"])
		[self renderUpdates:p];
	else if ([section isEqual:@"storage"])
		[self renderStorage:p];
	else if ([section isEqual:@"jails"])
		[self renderJails:p];
	else if ([section isEqual:@"netboot"])
		[self renderNetboot:p];
	else if ([section isEqual:@"logs"])
		[self renderLogs:p];
	[p finish];
	[page setNeedsDisplay:YES];
}
@end
