/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * The sections: each loads its answers from serveradmin into the cache,
 * and renders from the cache. Changes run one serveradmin subcommand and
 * reload. The wording follows the decisions on nextbsd/nextbsd#654.
 */

#import "SVController.h"

#define	O(x)	[[sender cell] representedObject]

static NSString *
S(id v)
{
	return [v isKindOfClass:[NSString class]] ? v :
	    v == nil || v == [NSNull null] ? @"" : [v description];
}

static double
D(id v)
{
	return v == nil || v == [NSNull null] ? 0 : [v doubleValue];
}

@implementation SVController (Sections)

/* ---- loading ---------------------------------------------------------- */

- (void)load:(NSString *)key args:(NSArray *)args for:(SVConnection *)c
{
	[c run:args done:^(id json, NSString *err) {
		[self store:json key:key for:c];
		if (err != nil)
			[self store:err key:[key stringByAppendingString:@".error"] for:c];
		else
			[self store:nil key:[key stringByAppendingString:@".error"] for:c];
		if (c == current)
			[self render];
	}];
}

- (void)loadSection:(NSString *)s for:(SVConnection *)c
{
	if ([s isEqual:@"overview"]) {
		[c run:[NSArray arrayWithObject:@"status"] done:^(id json, NSString *err) {
			if (json != nil) {
				NSMutableArray *h = [cpuHistory objectForKey:[c name]];
				[c setStatus:json];
				if (h == nil) {
					h = [NSMutableArray array];
					[cpuHistory setObject:h forKey:[c name]];
				}
				[h addObject:[json objectForKey:@"cpu"]];
				while ([h count] > 30)
					[h removeObjectAtIndex:0];
				[self store:json key:@"status" for:c];
			}
			if (c == current)
				[self render];
		}];
		[self load:@"update" args:[NSArray arrayWithObjects:@"update",
		    @"status", nil] for:c];
	} else if ([s isEqual:@"users"]) {
		[self load:@"users" args:[NSArray arrayWithObjects:@"users", @"list",
		    nil] for:c];
		[self load:@"directory" args:[NSArray arrayWithObjects:@"directory",
		    @"status", nil] for:c];
		[self load:@"servers" args:[NSArray arrayWithObjects:@"directory",
		    @"servers", nil] for:c];
	} else if ([s isEqual:@"software"]) {
		/* The channels are asked from the network: not on every tick
		 * of a running update. */
		if (![[[[cache objectForKey:[c name]] objectForKey:@"update"]
		    objectForKey:@"state"] isEqual:@"running"])
			[self load:@"channels" args:[NSArray arrayWithObjects:
			    @"update", @"channel", nil] for:c];
		[self load:@"update" args:[NSArray arrayWithObjects:@"update",
		    @"status", nil] for:c];
	} else if ([s isEqual:@"storage"]) {
		[self load:@"pools" args:[NSArray arrayWithObjects:@"pool", @"list",
		    nil] for:c];
		[self load:@"disks" args:[NSArray arrayWithObjects:@"disk", @"list",
		    nil] for:c];
	} else if ([s isEqual:@"jails"]) {
		[self load:@"jailbase" args:[NSArray arrayWithObjects:@"jailbase",
		    @"status", nil] for:c];
		[self load:@"jails" args:[NSArray arrayWithObjects:@"jail", @"list",
		    nil] for:c];
	} else if ([s isEqual:@"netboot"]) {
		if ([c supports:@"netboot"])
			[self load:@"netboot" args:[NSArray arrayWithObjects:
			    @"netboot", @"status", nil] for:c];
	} else if ([s isEqual:@"logs"]) {
		[self load:@"crash" args:[NSArray arrayWithObjects:@"crashdumps",
		    @"status", nil] for:c];
		[self load:@"dumps" args:[NSArray arrayWithObjects:@"crashdumps",
		    @"list", nil] for:c];
		[self load:@"sessions" args:[NSArray arrayWithObjects:@"log",
		    @"sessions", nil] for:c];
		[self load:@"recent" args:logSearch != nil ?
		    [NSArray arrayWithObjects:@"log", @"search", logSearch, nil] :
		    [NSArray arrayWithObjects:@"log", @"recent", @"60", nil] for:c];
	}
}

- (void)errorLine:(SVPage *)p key:(NSString *)key
{
	NSString *e = [self cached:[key stringByAppendingString:@".error"]];

	if (e != nil)
		[p note:e];
}

/* ---- Overview ---------------------------------------------------------- */

- (void)renderOverview:(SVPage *)p
{
	NSDictionary *st = [self cached:@"status"];
	NSDictionary *main = nil, *eth;
	NSEnumerator *e;
	NSDictionary *pool;
	NSArray *h = [cpuHistory objectForKey:[current name]];
	NSMutableString *spark = [NSMutableString string];
	NSString *dots[] = { @"▁", @"▂", @"▃", @"▄", @"▅", @"▆", @"▇", @"█" };

	[p title:[self displayName:current]];
	if (st == nil) {
		[p note:@"Loading…"];
		return;
	}
	[p note:[NSString stringWithFormat:@"%@ · %@ · NextBSD %@ (%@)",
	    [current isLocal] ? S([st objectForKey:@"hostname"]) : [current host],
	    S([st objectForKey:@"model"]), S([st objectForKey:@"version"]),
	    S([st objectForKey:@"build"])]];
	[p space:6];

	[p beginCard:@"Processor"];
	e = [h objectEnumerator];
	{
		id v;
		while ((v = [e nextObject]) != nil) {
			int i = (int)(D(v) / 12.5);
			[spark appendString:dots[i < 0 ? 0 : i > 7 ? 7 : i]];
		}
	}
	[p text:[NSString stringWithFormat:@"%@%%  ·  %@ processors",
	    S([st objectForKey:@"cpu"]), S([st objectForKey:@"cpus"])]];
	if ([spark length])
		[p note:[NSString stringWithFormat:@"%@   (the last few minutes)", spark]];
	[p endCard];

	[p beginCard:@"Memory"];
	[p bar:D([st objectForKey:@"memory_used"]) / MAX(1, D([st objectForKey:
	    @"memory"])) label:[NSString stringWithFormat:@"%@ in use of %@",
	    SVBytes(D([st objectForKey:@"memory_used"])),
	    SVBytes(D([st objectForKey:@"memory"]))]];
	[p endCard];

	e = [[st objectForKey:@"pools"] objectEnumerator];
	while ((pool = [e nextObject]) != nil)
		if ([[pool objectForKey:@"main"] boolValue])
			main = pool;
	[p beginCard:main ? [NSString stringWithFormat:@"Storage · pool %@",
	    S([main objectForKey:@"name"])] : @"Storage"];
	if (main != nil)
		[p bar:D([main objectForKey:@"used"]) / MAX(1, D([main objectForKey:
		    @"size"])) label:[NSString stringWithFormat:@"%@ free of %@ · %@",
		    SVBytes(D([main objectForKey:@"free"])),
		    SVBytes(D([main objectForKey:@"size"])),
		    [[main objectForKey:@"health"] isEqual:@"ONLINE"] ? @"Healthy" :
		    S([main objectForKey:@"health"])]];
	[p endCard];

	[p beginCard:@"Accounts"];
	{
		NSString *role = S([st objectForKey:@"accounts"]);
		[p text:[role isEqual:@"server"] ? @"Shares its accounts with other "
		    "computers" : [role isEqual:@"client"] ? @"Uses another "
		    "computer's accounts" : @"Its own accounts"];
	}
	[p endCard];

	[p beginCard:@"Jails"];
	eth = [st objectForKey:@"ethernet"];
	if (![eth isKindOfClass:[NSDictionary class]] ||
	    ![[eth objectForKey:@"connected"] boolValue])
		[p text:@"Not supported: no connected Ethernet"];
	else
		[p text:[NSString stringWithFormat:@"%@ jail%@",
		    S([st objectForKey:@"jails"]),
		    D([st objectForKey:@"jails"]) == 1 ? @"" : @"s"]];
	[p endCard];
}

/* ---- Users ------------------------------------------------------------- */

- (void)renderUsers:(SVPage *)p
{
	NSDictionary *dir = [self cached:@"directory"], *ul = [self cached:@"users"];
	NSString *role = S([dir objectForKey:@"role"]);
	NSEnumerator *e;
	NSDictionary *u;

	[p title:@"Users"];
	[self errorLine:p key:@"users"];
	if ([role isEqual:@"server"]) {
		[p beginCard:@"Shares its accounts"];
		[p text:@"These people can sign in on any NextBSD computer that uses "
		    "this computer's accounts, and find the same home folder there."];
		[p buttons:[NSArray arrayWithObject:SVButton(@"Stop Sharing Accounts…",
		    self, @selector(dirDemote:), nil)]];
		[p endCard];
	} else if ([role isEqual:@"client"]) {
		[p beginCard:[NSString stringWithFormat:@"Uses %@'s accounts",
		    S([dir objectForKey:@"server"])]];
		[p text:@"People with an account there can sign in here, with their "
		    "home folder from there. Accounts are added and changed there."];
		[p buttons:[NSArray arrayWithObject:SVButton(@"Stop Using Them…",
		    self, @selector(dirLeave:), nil)]];
		[p endCard];
	} else if (dir != nil) {
		NSArray *servers = [[self cached:@"servers"] objectForKey:@"servers"];
		NSMutableArray *bs = [NSMutableArray arrayWithObject:
		    SVButton(@"Share This Computer's Accounts…", self,
		    @selector(dirPromote:), nil)];

		[p beginCard:@"Accounts"];
		[p text:@"Right now only the people with an account here can sign "
		    "in. Another NextBSD computer can use these accounts, or this "
		    "one can use another's."];
		e = [servers objectEnumerator];
		while ((u = [e nextObject]) != nil)
			[bs addObject:SVButton([NSString stringWithFormat:@"Use %@'s "
			    "Accounts…", [[S([u objectForKey:@"host"])
			    componentsSeparatedByString:@"."] objectAtIndex:0]], self,
			    @selector(dirJoin:), [u objectForKey:@"host"])];
		[p buttons:bs];
		[p endCard];
	}
	if (ul == nil) {
		[p note:@"Loading…"];
		return;
	}
	[p heading:@"Accounts"];
	if (![role isEqual:@"client"])
		[p buttons:[NSArray arrayWithObject:SVButton(@"Add User…", self,
		    @selector(addUser:), nil)]];
	e = [[ul objectForKey:@"users"] objectEnumerator];
	while ((u = [e nextObject]) != nil) {
		NSString *name = S([u objectForKey:@"name"]);
		double used = D([u objectForKey:@"used"]), q = D([u objectForKey:@"quota"]);
		NSString *space = [u objectForKey:@"used"] == [NSNull null] ? @"" :
		    q > 0 ? [NSString stringWithFormat:@"%@ of %@", SVBytes(used),
		    SVBytes(q)] : [NSString stringWithFormat:@"%@ · no limit",
		    SVBytes(used)];
		NSMutableArray *bs = [NSMutableArray array];

		if ([u objectForKey:@"used"] != [NSNull null])
			[bs addObject:SVButton(@"Limit Space…", self,
			    @selector(quota:), u)];
		[bs addObject:SVCheck(@"Administrator", [[u objectForKey:@"admin"]
		    boolValue], self, @selector(toggleAdmin:), name)];
		[bs addObject:SVButton(@"Password…", self, @selector(password:), name)];
		[bs addObject:SVButton(@"Delete…", self, @selector(deleteUser:), name)];
		[p row:[NSString stringWithFormat:@"%@ (%@)",
		    S([u objectForKey:@"full_name"]), name]
		    detail:space buttons:bs];
	}
}

- (void)dirPromote:(id)sender
{
	if (SVConfirm(@"Share this computer's accounts?", @"Other NextBSD "
	    "computers on this network can then use them. Home folders stay "
	    "here and are shared from here.", @"Share Accounts"))
		[self change:[NSArray arrayWithObjects:@"directory", @"promote", nil]
		    on:current busy:@"Sharing accounts"];
}

- (void)dirDemote:(id)sender
{
	if (SVConfirm(@"Stop sharing accounts?", @"Computers that use these "
	    "accounts won't be able to sign people in with them.", @"Stop Sharing"))
		[self change:[NSArray arrayWithObjects:@"directory", @"demote", nil]
		    on:current busy:@"Stopping"];
}

- (void)dirLeave:(id)sender
{
	if (SVConfirm(@"Stop using these accounts?", @"Only accounts on this "
	    "computer will be able to sign in here.", @"Stop Using Them"))
		[self change:[NSArray arrayWithObjects:@"directory", @"leave", nil]
		    on:current busy:@"Stopping"];
}

- (void)dirJoin:(id)sender
{
	NSString *h = O(sender);

	if (SVConfirm([NSString stringWithFormat:@"Use %@'s accounts?", h],
	    @"People with an account there can then sign in here, with their "
	    "home folder from there.", @"Use Them"))
		[self change:[NSArray arrayWithObjects:@"directory", @"join", h, nil]
		    on:current busy:@"Joining"];
}

- (void)addUser:(id)sender
{
	SVForm *f = [[[SVForm alloc] initWithTitle:@"Add a User" text:nil]
	    autorelease];
	NSTextField *full = [f field:@"Full name" value:@"" secure:NO];
	NSTextField *acct = [f field:@"Account name" value:@"" secure:NO];
	NSButton *adm = [f check:@"Can administer this computer" on:NO];
	NSTextField *pw = [f field:@"Password (optional)" value:@"" secure:YES];
	NSString *name, *pass;

	if (![f runWithButton:@"Add User"])
		return;
	name = [[acct stringValue] lowercaseString];
	pass = [pw stringValue];
	[self change:[NSArray arrayWithObjects:@"users", @"add", name,
	    [full stringValue], [adm state] == NSOnState ? @"--admin" : nil, nil]
	    on:current busy:@"Adding the account" then:^(id json) {
		if ([pass length])
			[current run:[NSArray arrayWithObjects:@"users", @"password",
			    name, nil] input:[[pass stringByAppendingString:@"\n"]
			    dataUsingEncoding:NSUTF8StringEncoding]
			    done:^(id j, NSString *err) {
				if (err)
					SVInform(@"Password", err);
			}];
	}];
}

- (void)password:(id)sender
{
	NSString *name = O(sender);
	SVForm *f = [[[SVForm alloc] initWithTitle:[NSString stringWithFormat:
	    @"New password for %@", name] text:nil] autorelease];
	NSTextField *pw = [f field:@"Password" value:@"" secure:YES];

	if (![f runWithButton:@"Set Password"])
		return;
	[self setBusy:@"Setting the password" for:current];
	[current run:[NSArray arrayWithObjects:@"users", @"password", name, nil]
	    input:[[[pw stringValue] stringByAppendingString:@"\n"]
	    dataUsingEncoding:NSUTF8StringEncoding] done:^(id json, NSString *err) {
		[self setBusy:nil for:current];
		if (err)
			SVInform(@"Password", err);
	}];
}

- (void)toggleAdmin:(id)sender
{
	[self change:[NSArray arrayWithObjects:@"users", @"admin", O(sender),
	    [(NSButton *)sender state] == NSOnState ? @"on" : @"off", nil] on:current
	    busy:@"Changing"];
}

- (void)deleteUser:(id)sender
{
	if (SVConfirm([NSString stringWithFormat:@"Delete %@?", O(sender)],
	    @"The account and its home folder are removed.", @"Delete"))
		[self change:[NSArray arrayWithObjects:@"users", @"remove",
		    O(sender), nil] on:current busy:@"Deleting the account"];
}

- (void)quota:(id)sender
{
	NSDictionary *u = O(sender);
	NSArray *items = [NSArray arrayWithObjects:@"No limit", @"10 GB",
	    @"50 GB", @"100 GB", @"250 GB", @"500 GB", @"1 TB", nil];
	NSArray *vals = [NSArray arrayWithObjects:@"none", @"10G", @"50G",
	    @"100G", @"250G", @"500G", @"1T", nil];
	SVForm *f = [[[SVForm alloc] initWithTitle:[NSString stringWithFormat:
	    @"Space for %@", S([u objectForKey:@"name"])] text:[NSString
	    stringWithFormat:@"Using %@ now. When the limit is reached, saving "
	    "new files fails until something is deleted. Nobody else is "
	    "affected.", SVBytes(D([u objectForKey:@"used"]))]] autorelease];
	NSPopUpButton *pop = [f popup:@"Can use up to" items:items];

	if (![f runWithButton:@"Set"])
		return;
	[self change:[NSArray arrayWithObjects:@"quota", @"set",
	    [u objectForKey:@"name"], [vals objectAtIndex:
	    [pop indexOfSelectedItem]], nil] on:current busy:@"Setting the limit"];
}

/* ---- Updates ----------------------------------------------------------- */

/* The update channel the shown computer follows ("beta"), or nil: an older NextBSD, or a
 * repository config of its own. */
- (NSString *)channel
{
	NSEnumerator *e = [[[self cached:@"channels"] objectForKey:@"channels"]
	    objectEnumerator];
	NSDictionary *ch;

	while ((ch = [e nextObject]) != nil)
		if ([[ch objectForKey:@"current"] boolValue])
			return S([ch objectForKey:@"name"]);
	return nil;
}

/* "Update channel", with every channel published for that computer. Not
 * while an update runs or waits for its restart: serveradmin refuses then. */
- (void)renderChannel:(SVPage *)p update:(NSDictionary *)u
{
	NSString *now = [self channel];
	NSEnumerator *e = [[[self cached:@"channels"] objectForKey:@"channels"]
	    objectEnumerator];
	NSDictionary *ch;
	NSPopUpButton *pop;

	if (now == nil)
		return;
	pop = [[[NSPopUpButton alloc] initWithFrame:
	    NSMakeRect(0, 0, 130, SV_FIELD_H) pullsDown:NO] autorelease];
	while ((ch = [e nextObject]) != nil)
		[pop addItemWithTitle:[S([ch objectForKey:@"name"])
		    capitalizedString]];
	[pop selectItemWithTitle:[now capitalizedString]];
	[pop setTarget:self];
	[pop setAction:@selector(channelChanged:)];
	[pop setEnabled:![[u objectForKey:@"state"] isEqual:@"running"] &&
	    ![[u objectForKey:@"restart"] isEqual:@"pending"]];
	[p row:@"Update channel" detail:nil buttons:
	    [NSArray arrayWithObject:pop]];
}

- (void)channelChanged:(id)sender
{
	NSString *name = [[sender titleOfSelectedItem] lowercaseString];
	SVConnection *c = current;

	if ([name isEqual:[self channel]])
		return;
	[self change:[NSArray arrayWithObjects:@"update", @"channel", name, nil]
	    on:c busy:@"Changing the update channel" then:^(id j) {
		[self change:[NSArray arrayWithObjects:@"update", @"check", nil]
		    on:c busy:nil];
	}];
}

- (void)renderUpdates:(SVPage *)p
{
	NSDictionary *u = [self cached:@"update"], *st = [current status];
	NSString *state = S([u objectForKey:@"state"]), *job = S([u objectForKey:@"job"]);
	NSEnumerator *e;
	NSDictionary *v;

	[p title:@"Updates"];
	[self errorLine:p key:@"update"];
	if (u == nil) {
		[p note:@"Loading…"];
		return;
	}
	[p beginCard:[NSString stringWithFormat:@"NextBSD on %@",
	    [current isLocal] ? @"this computer" : [current name]]];
	if ([state isEqual:@"running"]) {
		[p text:[job isEqual:@"check"] ? @"Checking for updates…" :
		    [job isEqual:@"download"] ? @"Downloading…" : @"Installing…"];
		if (D([u objectForKey:@"total"]) > 0)
			[p bar:D([u objectForKey:@"done"]) / D([u objectForKey:@"total"])
			    label:S([u objectForKey:@"line"])];
		if (![job isEqual:@"install"])
			[p buttons:[NSArray arrayWithObject:SVButton(@"Cancel", self,
			    @selector(updateDo:), @"cancel")]];
	} else if ([[u objectForKey:@"restart"] isEqual:@"pending"]) {
		[p text:[NSString stringWithFormat:@"Restart to finish: NextBSD %@ "
		    "starts after the restart.", S([u objectForKey:@"restart_version"])]];
		[p buttons:[NSArray arrayWithObject:SVButton(@"Restart Now…", self,
		    @selector(updateRestart:), nil)]];
	} else if ([job isEqual:@"download"] && [state isEqual:@"done"]) {
		[p text:[NSString stringWithFormat:@"NextBSD %@ is ready to "
		    "install. It installs as a new version beside this one.",
		    S([u objectForKey:@"available"])]];
		[p buttons:[NSArray arrayWithObject:SVButton(@"Install Now…", self,
		    @selector(updateInstall:), nil)]];
	} else if ([[u objectForKey:@"pending"] boolValue]) {
		NSString *have = [NSString stringWithFormat:@"%@.%@",
		    S([st objectForKey:@"version"]), S([st objectForKey:@"build"])];
		[p text:[NSString stringWithFormat:@"NextBSD %@ · %@ · replaces all "
		    "of NextBSD at once. Needs a restart.",
		    S([u objectForKey:@"available"]), SVBytes(D([u objectForKey:@"size"]))]];
		/* After a change of channel it can be a lower build. */
		if ([self channel] != nil && [S([u objectForKey:@"available"])
		    compare:have options:NSNumericSearch] == NSOrderedAscending)
			[p note:[NSString stringWithFormat:@"The %@ channel has "
			    "this earlier version. This computer has %@.",
			    [[self channel] capitalizedString], have]];
		[p buttons:[NSArray arrayWithObject:SVButton(@"Download", self,
		    @selector(updateDo:), @"download")]];
	} else {
		[p text:[NSString stringWithFormat:@"NextBSD %@-%@",
		    S([st objectForKey:@"version"]), S([st objectForKey:@"build"])]];
		[p note:[job isEqual:@"check"] && [state isEqual:@"done"] ?
		    @"NextBSD is up to date." : [state isEqual:@"failed"] ?
		    @"The last check couldn't reach the update server." :
		    @"Server only checks when you ask."];
		[p buttons:[NSArray arrayWithObject:SVButton(@"Check for Updates",
		    self, @selector(updateDo:), @"check")]];
	}
	[self renderChannel:p update:u];
	[p endCard];

	[p heading:@"Installed Versions"];
	[p note:@"Every update goes into a new version, and the one you're using "
	    "isn't touched until you restart. If something is wrong after an "
	    "update, restart into the version before it."];
	e = [[u objectForKey:@"versions"] objectEnumerator];
	while ((v = [e nextObject]) != nil) {
		NSString *n = S([v objectForKey:@"name"]);
		BOOL run = [[v objectForKey:@"running"] boolValue];
		BOOL next = [[v objectForKey:@"next"] boolValue];
		NSMutableArray *bs = [NSMutableArray array];
		NSString *tags = run && next ? @"Running" : run ? @"Running" :
		    next ? @"Starts next" : @"";

		if (!next)
			[bs addObject:SVButton(@"Restart Into…", self,
			    @selector(versionStart:), n)];
		if (!run && !next)
			[bs addObject:SVButton(@"Remove…", self,
			    @selector(versionRemove:), n)];
		[p row:[@"NextBSD " stringByAppendingString:n] detail:
		    [tags length] ? tags : nil buttons:bs];
	}
	{
		NSPopUpButton *keep = [[[NSPopUpButton alloc] initWithFrame:
		    NSMakeRect(0, 0, 70, SV_FIELD_H) pullsDown:NO] autorelease];
		int k = [[u objectForKey:@"keep"] intValue];
		[keep addItemsWithTitles:[NSArray arrayWithObjects:@"2", @"3", @"4",
		    @"5", @"10", nil]];
		[keep selectItemWithTitle:[NSString stringWithFormat:@"%d", k]];
		[keep setTarget:self];
		[keep setAction:@selector(keepChanged:)];
		[p row:@"An update keeps" detail:nil buttons:
		    [NSArray arrayWithObject:keep]];
	}
}

- (void)updateDo:(id)sender
{
	NSString *what = O(sender);

	[self change:[NSArray arrayWithObjects:@"update", what, nil] on:current
	    busy:nil then:^(id j) {
		[self loadSection:@"software" for:current];
	}];
}

- (void)updateInstall:(id)sender
{
	if (SVConfirm(@"Install the update?", @"It installs as a new version; "
	    "the one running now stays in Installed Versions.", @"Install Now"))
		[self change:[NSArray arrayWithObjects:@"update", @"install", nil]
		    on:current busy:nil];
}

- (void)updateRestart:(id)sender
{
	if (SVConfirm(@"Restart now?", @"Anyone signed in there is told first.",
	    @"Restart Now"))
		[self change:[NSArray arrayWithObjects:@"update", @"restart", nil]
		    on:current busy:@"Restarting"];
}

- (void)versionStart:(id)sender
{
	if (SVConfirm([NSString stringWithFormat:@"Restart into NextBSD %@?",
	    O(sender)], @"The computer restarts now and keeps starting that "
	    "version until you choose another.", @"Restart"))
		[self change:[NSArray arrayWithObjects:@"update", @"start-version",
		    O(sender), nil] on:current busy:@"Restarting"];
}

- (void)versionRemove:(id)sender
{
	if (SVConfirm([NSString stringWithFormat:@"Remove NextBSD %@?",
	    O(sender)], @"You won't be able to restart into it again. Files and "
	    "settings aren't affected.", @"Remove"))
		[self change:[NSArray arrayWithObjects:@"update", @"remove-version",
		    O(sender), nil] on:current busy:@"Removing"];
}

- (void)keepChanged:(id)sender
{
	[self change:[NSArray arrayWithObjects:@"update", @"keep",
	    [sender titleOfSelectedItem], nil] on:current busy:nil];
}

/* ---- Storage ----------------------------------------------------------- */

- (void)renderStorage:(SVPage *)p
{
	NSDictionary *pl = [self cached:@"pools"];
	NSArray *disks = [[self cached:@"disks"] objectForKey:@"disks"];
	NSEnumerator *e, *g, *d;
	NSDictionary *pool, *grp, *dk;

	[p title:@"Storage"];
	[self errorLine:p key:@"pools"];
	if (pl == nil) {
		[p note:@"Loading…"];
		return;
	}
	e = [[pl objectForKey:@"pools"] objectEnumerator];
	while ((pool = [e nextObject]) != nil) {
		NSString *name = S([pool objectForKey:@"name"]);
		BOOL main = [[pool objectForKey:@"main"] boolValue];
		BOOL scrubbing = [[pool objectForKey:@"scrubbing"] boolValue];
		NSString *scan = S([pool objectForKey:@"scan"]);

		[p beginCard:[NSString stringWithFormat:@"%@%@  ·  %@", name,
		    main ? @" (NextBSD and your files)" : @"",
		    [[pool objectForKey:@"health"] isEqual:@"ONLINE"] ? @"Healthy" :
		    S([pool objectForKey:@"health"])]];
		[p bar:D([pool objectForKey:@"used"]) / MAX(1, D([pool objectForKey:
		    @"size"])) label:[NSString stringWithFormat:@"%@ used of %@",
		    SVBytes(D([pool objectForKey:@"used"])),
		    SVBytes(D([pool objectForKey:@"size"]))]];
		g = [[pool objectForKey:@"groups"] objectEnumerator];
		while ((grp = [g nextObject]) != nil) {
			NSString *lay = S([grp objectForKey:@"layout"]);
			NSUInteger nd = [[grp objectForKey:@"disks"] count];
			[p text:[lay isEqual:@"mirror"] ? @"Mirror: every disk holds "
			    "the same data; any one can fail." : [lay isEqual:@"raidz"] ?
			    @"RAID-Z: spread over the disks with parity; any one can fail." :
			    nd == 1 ? @"One disk: no spare copy." : @"Disks"];
			d = [[grp objectForKey:@"disks"] objectEnumerator];
			while ((dk = [d nextObject]) != nil) {
				NSString *line = [NSString stringWithFormat:
				    @"    %@  ·  %@  ·  %@", S([dk objectForKey:@"disk"]),
				    SVBytes(D([dk objectForKey:@"size"])),
				    [[dk objectForKey:@"state"] isEqual:@"ONLINE"] ?
				    @"Healthy" : S([dk objectForKey:@"state"])];

				/* A mirror can give up a disk while another keeps a
				   copy (nextbsd/nextbsd#964). */
				if ([lay isEqual:@"mirror"] && nd > 1)
					[p row:line detail:@"" buttons:[NSArray
					    arrayWithObject:SVButton(@"Remove…", self,
					    @selector(removeDisk:), [NSArray
					    arrayWithObjects:name, S([dk objectForKey:
					    @"disk"]), nil])]];
				else
					[p note:line];
			}
		}
		if (scrubbing)
			[p note:@"Checking every block for errors… you can keep working."];
		else
			[p note:[self scanText:scan]];
		[p buttons:[NSArray arrayWithObjects:
		    scrubbing ? SVButton(@"Stop", self, @selector(scrubStop:), name) :
		    SVButton(@"Check for Errors", self, @selector(scrub:), name),
		    SVButton(@"Add Disks…", self, @selector(addDisks:), pool), nil]];
		[p endCard];
	}
	[p heading:@"Disks not in use"];
	if ([disks count] == 0)
		[p note:@"Every disk is in a pool. Plug in a disk to add it to a "
		    "pool or make a new one."];
	e = [disks objectEnumerator];
	while ((dk = [e nextObject]) != nil)
		[p row:S([dk objectForKey:@"name"]) detail:[NSString stringWithFormat:
		    @"%@ %@", SVBytes(D([dk objectForKey:@"size"])),
		    S([dk objectForKey:@"description"])] buttons:nil];
	if ([disks count])
		[p buttons:[NSArray arrayWithObject:SVButton(@"New Pool…", self,
		    @selector(newPool:), nil)]];
}

/* zpool's "scrub repaired 0B in 00:00:01 with 0 errors on Sat Nov 28
 * 03:24:43 2026" in plain words. */
- (NSString *)scanText:(NSString *)scan
{
	NSRange on = [scan rangeOfString:@" on "], with = [scan rangeOfString:@"with "];
	NSString *when, *errs;

	if (![scan length])
		return @"Never checked for errors.";
	/* A disk just added to a mirror being given its copy. */
	if ([scan hasPrefix:@"resilver in progress"])
		return @"Copying everything to the new disk… you can keep working.";
	if ([scan hasPrefix:@"resilvered"] && on.location != NSNotFound)
		return [NSString stringWithFormat:@"New disk copied %@",
		    [scan substringFromIndex:on.location + 4]];
	if (![scan hasPrefix:@"scrub repaired"] || on.location == NSNotFound ||
	    with.location == NSNotFound)
		return [@"Last check: " stringByAppendingString:scan];
	when = [scan substringFromIndex:on.location + 4];
	errs = [[[scan substringFromIndex:with.location + 5]
	    componentsSeparatedByString:@" "] objectAtIndex:0];
	return [NSString stringWithFormat:@"Last checked for errors %@ · %@",
	    when, [errs isEqual:@"0"] ? @"none found" : [NSString
	    stringWithFormat:@"%@ found and repaired", errs]];
}

- (void)scrub:(id)sender
{
	[self change:[NSArray arrayWithObjects:@"pool", @"scrub", O(sender), nil]
	    on:current busy:nil];
}

- (void)scrubStop:(id)sender
{
	[self change:[NSArray arrayWithObjects:@"pool", @"scrub-stop", O(sender),
	    nil] on:current busy:nil];
}

/* Pick disks and a layout; YES with them filled in. */
- (BOOL)pickDisks:(NSString *)title text:(NSString *)text name:(NSString **)name
	  layouts:(NSArray *)layouts layout:(NSString **)layout
	    disks:(NSMutableArray *)out
{
	NSArray *disks = [[self cached:@"disks"] objectForKey:@"disks"];
	SVForm *f = [[[SVForm alloc] initWithTitle:title text:text] autorelease];
	NSTextField *nf = name ? [f field:@"Name" value:@"data" secure:NO] : nil;
	NSMutableArray *checks = [NSMutableArray array];
	NSEnumerator *e = [disks objectEnumerator];
	NSDictionary *d;
	NSPopUpButton *lp;
	NSArray *titles = [NSArray arrayWithObjects:@"One disk", @"Mirror (any "
	    "one disk can fail)", @"RAID-Z (3 or more disks; any one can fail)",
	    @"Add the space (no spare copy)", @"Make it a mirror", nil];
	NSArray *keys = [NSArray arrayWithObjects:@"single", @"mirror", @"raidz",
	    @"stripe", @"attach", nil];
	NSMutableArray *shown = [NSMutableArray array];

	while ((d = [e nextObject]) != nil)
		[checks addObject:[f check:[NSString stringWithFormat:@"%@  ·  %@",
		    S([d objectForKey:@"name"]), SVBytes(D([d objectForKey:@"size"]))]
		    on:YES]];
	e = [layouts objectEnumerator];
	while ((d = [e nextObject]) != nil)
		[shown addObject:[titles objectAtIndex:[keys indexOfObject:d]]];
	lp = [f popup:@"How" items:shown];
	[f note:@"Everything on the disks you pick is erased."];
	if (![f runWithButton:name ? @"Create Pool" : @"Add Disks"])
		return NO;
	for (NSUInteger i = 0; i < [checks count]; i++)
		if ([(NSButton *)[checks objectAtIndex:i] state] == NSOnState)
			[out addObject:[[disks objectAtIndex:i] objectForKey:@"name"]];
	*layout = [layouts objectAtIndex:[lp indexOfSelectedItem]];
	if (name)
		*name = [nf stringValue];
	return [out count] > 0;
}

- (void)newPool:(id)sender
{
	NSString *name = nil, *layout = nil;
	NSMutableArray *disks = [NSMutableArray array];
	NSMutableArray *args;

	if (![self pickDisks:@"New Pool" text:nil name:&name layouts:
	    [NSArray arrayWithObjects:@"mirror", @"single", @"raidz", nil]
	    layout:&layout disks:disks])
		return;
	args = [NSMutableArray arrayWithObjects:@"pool", @"create", name, layout, nil];
	[args addObjectsFromArray:disks];
	[self change:args on:current busy:@"Creating the pool"];
}

- (void)removeDisk:(id)sender
{
	NSArray *a = O(sender);
	NSString *pool = [a objectAtIndex:0], *disk = [a objectAtIndex:1];

	if (!SVConfirm([NSString stringWithFormat:@"Remove %@ from %@?", disk,
	    pool], [NSString stringWithFormat:@"%@ keeps working on its other "
	    "disk, but %@ no longer holds a copy. Nothing is erased: %@ is "
	    "then a disk not in use, which you can add again or use for "
	    "something else.", pool, disk, disk], @"Remove"))
		return;
	[self change:[NSArray arrayWithObjects:@"pool", @"detach", pool, disk,
	    nil] on:current busy:@"Removing the disk"];
}

- (void)addDisks:(id)sender
{
	NSDictionary *pool = O(sender);
	NSArray *groups = [pool objectForKey:@"groups"];
	NSString *layout = nil, *name = S([pool objectForKey:@"name"]);
	NSMutableArray *disks = [NSMutableArray array], *args;
	BOOL oneDisk = [groups count] == 1 && [[[groups objectAtIndex:0]
	    objectForKey:@"disks"] count] == 1;
	NSString *now = [groups count] ? S([[groups objectAtIndex:0]
	    objectForKey:@"layout"]) : @"single";

	if ([[[self cached:@"disks"] objectForKey:@"disks"] count] == 0) {
		SVInform(@"Add Disks", @"There are no disks that aren't in use.");
		return;
	}
	if (![self pickDisks:[NSString stringWithFormat:@"Add Disks to %@", name]
	    text:@"Nothing already on the pool moves or stops." name:NULL
	    layouts:oneDisk ? [NSArray arrayWithObjects:@"attach", @"stripe", nil] :
	    [NSArray arrayWithObject:now] layout:&layout disks:disks])
		return;
	if ([layout isEqual:@"attach"]) {
		NSDictionary *d0 = [[[groups objectAtIndex:0] objectForKey:@"disks"]
		    objectAtIndex:0];
		args = [NSMutableArray arrayWithObjects:@"pool", @"attach", name,
		    [d0 objectForKey:@"disk"], [disks objectAtIndex:0], nil];
	} else {
		args = [NSMutableArray arrayWithObjects:@"pool", @"add", name,
		    [layout isEqual:@"stripe"] ? @"single" : layout, nil];
		[args addObjectsFromArray:disks];
	}
	[self change:args on:current busy:@"Adding the disks"];
}

/* ---- Jails ------------------------------------------------------------- */

- (void)renderJails:(SVPage *)p
{
	NSDictionary *jb = [self cached:@"jailbase"], *jl = [self cached:@"jails"];
	NSDictionary *base, *j;
	NSEnumerator *e;

	[p title:@"Jails"];
	[self errorLine:p key:@"jailbase"];
	/* A setup, upgrade or create in progress: its card, and nothing that
	 * could start a second one (nextbsd/apps-server#15). */
	if ([self progressFor:current] != nil) {
		[self renderProgress:p state:[self progressFor:current]];
		return;
	}
	if (jb == nil) {
		[p note:@"Loading…"];
		return;
	}
	if (![[jb objectForKey:@"wired"] boolValue]) {
		[p heading:@"Jails are not supported on this system"];
		[p text:[NSString stringWithFormat:@"%@ has no connected Ethernet. "
		    "Jails join your network over a wired connection; WLAN can't "
		    "be shared with them.", [self displayName:current]]];
		[p note:@"Plug in an Ethernet cable to use jails here."];
		return;
	}
	base = [jb objectForKey:@"base"];
	if (![base isKindOfClass:[NSDictionary class]]) {
		[p heading:@"Set up the base system first"];
		[p text:[NSString stringWithFormat:@"Every jail here shares one "
		    "FreeBSD base system: %@, the release NextBSD is built from. "
		    "You upgrade it in one place later, and every jail follows.",
		    S([jb objectForKey:@"release"])]];
		[p note:@"Installs FreeBSD's base system from its packages "
		    "(pkgbase). It takes a few minutes."];
		[p buttons:[NSArray arrayWithObject:SVButton(@"Set Up Base System",
		    self, @selector(baseSetup:), nil)]];
		return;
	}
	[p beginCard:@"Base System"];
	[p text:[NSString stringWithFormat:@"FreeBSD %@ · shared by %lu jail%@",
	    S([base objectForKey:@"version"]),
	    (unsigned long)[[jl objectForKey:@"jails"] count],
	    [[jl objectForKey:@"jails"] count] == 1 ? @"" : @"s"]];
	{
		NSString *avail = [self cached:@"baseAvailable"];
		NSMutableArray *bs = [NSMutableArray array];
		if ([avail length]) {
			[p note:[NSString stringWithFormat:@"FreeBSD %@ is available.",
			    avail]];
			[bs addObject:SVButton(@"Upgrade…", self,
			    @selector(baseUpgrade:), nil)];
		} else
			[bs addObject:SVButton(@"Check for Upgrade", self,
			    @selector(baseCheck:), nil)];
		/* While the snapshot before an upgrade is there; going
		 * back removes it (nextbsd/nextbsd-userland#785). */
		if ([[base objectForKey:@"can_revert"] boolValue])
			[bs addObject:SVButton(@"Go Back…", self,
			    @selector(baseRevert:),
			    [base objectForKey:@"revert_version"])];
		/* No jails left: it can go (nextbsd/nextbsd-userland#722). */
		if ([[jl objectForKey:@"jails"] count] == 0 &&
		    [current supports:@"progress"])
			[bs addObject:SVButton(@"Remove Base System…", self,
			    @selector(baseRemove:), nil)];
		[p buttons:bs];
	}
	[p endCard];

	[p buttons:[NSArray arrayWithObject:SVButton(@"+ Create Jail…", self,
	    @selector(createJail:), nil)]];
	if ([[jl objectForKey:@"jails"] count] == 0)
		[p note:@"No jails yet. A jail is a separate FreeBSD system on this "
		    "computer, with its own name on the network: install nginx in "
		    "a jail named nginx and open http://nginx.local."];
	e = [[jl objectForKey:@"jails"] objectEnumerator];
	while ((j = [e nextObject]) != nil) {
		NSString *n = S([j objectForKey:@"name"]);
		BOOL run = [[j objectForKey:@"running"] boolValue];
		NSMutableArray *bs = [NSMutableArray array];
		NSString *detail = [NSString stringWithFormat:@"%@  ·  FreeBSD %@",
		    run ? @"Running" : @"Stopped", S([j objectForKey:@"release"])];

		if (run) {
			[bs addObject:SVButton(@"Stop", self, @selector(jailStop:), n)];
			[bs addObject:SVButton(@"Restart", self, @selector(jailRestart:), n)];
			[bs addObject:SVButton(@"Console", self, @selector(jailConsole:), n)];
		} else
			[bs addObject:SVButton(@"Start", self, @selector(jailStart:), n)];
		[bs addObject:SVButton(@"Security…", self, @selector(jailSecurity:), j)];
		[bs addObject:SVButton(@"Move or Clone…", self,
		    @selector(jailMove:), j)];
		[bs addObject:SVButton(@"Delete…", self, @selector(jailDelete:), n)];
		/* Dragged onto another computer in the sidebar: Move or Clone. */
		[p row:[n stringByAppendingString:@".local"] detail:detail buttons:bs
		    drag:[NSString stringWithFormat:@"%@\n%@", [current name], n]];
	}
	e = [[jl objectForKey:@"unmanaged"] objectEnumerator];
	while ((j = [e nextObject]) != nil)
		[p row:S([j objectForKey:@"name"]) detail:@"Not made by Server "
		    "(defined in /etc/jail.conf) - limited management available"
		    buttons:nil];
	/* org.nextbsd.serverd starts them when Ethernet gets its link, however
	 * late that is in startup (nextbsd-userland#709). */
	if ([[jl objectForKey:@"jails"] count] > 0)
		[p note:@"Jails set to start do so when the computer starts, as "
		    "soon as its Ethernet connection is up. A jail you stop stays "
		    "stopped until you start it or restart the computer."];
}

- (void)baseSetup:(id)sender
{
	[self job:[NSArray arrayWithObjects:@"jailbase", @"setup", nil]
	    on:current busy:@"Setting up the base system" then:nil];
}

/* "about 40 seconds left" */
static NSString *
SVTimeLeft(double s)
{
	if (s < 60)
		return [NSString stringWithFormat:@"about %d seconds left",
		    s < 5 ? 5 : (int)(s / 5 + 0.5) * 5];
	if (s < 3600)
		return [NSString stringWithFormat:@"about %d minute%@ left",
		    (int)(s / 60 + 0.5), (int)(s / 60 + 0.5) == 1 ? @"" : @"s"];
	return [NSString stringWithFormat:@"about %.1f hours left", s / 3600];
}

- (void)renderProgress:(SVPage *)p state:(NSMutableDictionary *)st
{
	NSString *phase = [st objectForKey:@"phase"];
	NSString *pkg = S([st objectForKey:@"package"]);
	NSString *host = [st objectForKey:@"host"];
	int n = [[st objectForKey:@"n"] intValue];
	int of = [[st objectForKey:@"of"] intValue];
	double bytes = [[st objectForKey:@"bytes"] doubleValue];
	double size = [[st objectForKey:@"size"] doubleValue];
	double done = [[st objectForKey:@"done"] doubleValue];
	double total = [[st objectForKey:@"total"] doubleValue];
	double rate = [[st objectForKey:@"rate"] doubleValue];
	NSDate *slow = [st objectForKey:@"slowSince"];
	NSMutableArray *bs = [NSMutableArray array];

	[p beginCard:S([st objectForKey:@"title"])];
	if ([st objectForKey:@"stepLabel"] != nil)
		[p note:[NSString stringWithFormat:@"Step %@ of %@  ·  %@",
		    [st objectForKey:@"stepN"], [st objectForKey:@"stepOf"],
		    [st objectForKey:@"stepLabel"]]];
	if ([phase isEqual:@"download"]) {
		[p text:[NSString stringWithFormat:@"Downloading %d of %d  ·  %@",
		    n, of, pkg]];
		if (size > 0)
			[p bar:bytes / size label:[NSString stringWithFormat:
			    @"%@ of %@", SVBytes(bytes), SVBytes(size)]];
		if (total > 0) {
			NSString *r = rate > 0 ? [NSString stringWithFormat:
			    @"  ·  %@/s  ·  %@", SVBytes(rate),
			    SVTimeLeft((total - done) / rate)] : @"";
			[p bar:done / total label:[NSString stringWithFormat:
			    @"Overall %@ of %@%@", SVBytes(done), SVBytes(total), r]];
		}
		if ([host length])
			[p note:[@"From " stringByAppendingString:host]];
	} else if ([phase isEqual:@"catalogue"])
		[p text:@"Updating the list of packages"];
	else if ([phase isEqual:@"install"]) {
		[p text:[NSString stringWithFormat:@"Installing %d of %d  ·  %@",
		    n, of, pkg]];
		if (of > 0)
			[p bar:(double)n / of label:nil];
	} else if ([phase isEqual:@"check"])
		[p text:@"Checking the packages"];
	else
		[p text:@"Getting ready…"];

	if (slow != nil && [[NSDate date] timeIntervalSinceDate:slow] >= 120 &&
	    ![[st objectForKey:@"keepWaiting"] boolValue]) {
		[p heading:@"This download is slow"];
		[p text:[NSString stringWithFormat:@"It has stayed under 1 MB/s for "
		    "2 minutes%@. Packages already downloaded are kept.",
		    [host length] ? [@" from " stringByAppendingString:host] : @""]];
		[p buttons:[NSArray arrayWithObject:SVButton(@"Keep Waiting",
		    self, @selector(progressKeepWaiting:), nil)]];
	}
	if ([[st objectForKey:@"details"] boolValue]) {
		NSArray *log = [st objectForKey:@"log"];
		NSUInteger from = [log count] > 12 ? [log count] - 12 : 0;
		[p note:[[log subarrayWithRange:NSMakeRange(from, [log count] -
		    from)] componentsJoinedByString:@"\n"]];
	}
	[bs addObject:SVButton([[st objectForKey:@"details"] boolValue] ?
	    @"Hide Details" : @"Show Details", self,
	    @selector(progressDetails:), nil)];
	if ([current supports:@"cancel"]) {
		NSButton *c = SVButton([[st objectForKey:@"cancelling"] boolValue] ?
		    @"Cancelling…" : @"Cancel", self, @selector(progressCancel:), nil);
		[c setEnabled:![[st objectForKey:@"cancelling"] boolValue]];
		[bs addObject:c];
	}
	[p buttons:bs];
	[p endCard];
	[p note:@"You can leave this section; it keeps going."];
}

- (void)progressDetails:(id)sender
{
	NSMutableDictionary *st = [self progressFor:current];

	[st setObject:[NSNumber numberWithBool:![[st objectForKey:@"details"]
	    boolValue]] forKey:@"details"];
	[self render];
}

- (void)progressKeepWaiting:(id)sender
{
	[[self progressFor:current] setObject:[NSNumber numberWithBool:YES]
	    forKey:@"keepWaiting"];
	[self render];
}

- (void)progressCancel:(id)sender
{
	NSMutableDictionary *st = [self progressFor:current];

	if (st == nil || !SVConfirm([NSString stringWithFormat:@"Stop %@?",
	    [[st objectForKey:@"title"] lowercaseString]], @"What's half done is "
	    "undone. Packages already downloaded are kept for next time.",
	    @"Stop"))
		return;
	[st setObject:[NSNumber numberWithBool:YES] forKey:@"cancelling"];
	[current run:[NSArray arrayWithObjects:@"job", @"cancel", nil]
	    done:^(id json, NSString *err) { }];
	[self render];
}

- (void)baseRemove:(id)sender
{
	if (SVConfirm(@"Remove the base system?", [NSString stringWithFormat:
	    @"FreeBSD's base system and its downloaded packages are removed "
	    "from %@, and jails stop being started there. Set it up again any "
	    "time.", [current isLocal] ? @"this computer" :
	    [self displayName:current]], @"Remove"))
		[self job:[NSArray arrayWithObjects:@"jailbase", @"remove", nil]
		    on:current busy:@"Removing the base system" then:nil];
}

- (void)baseCheck:(id)sender
{
	[self change:[NSArray arrayWithObjects:@"jailbase", @"check", nil]
	    on:current busy:@"Checking" then:^(id json) {
		NSString *a = [json objectForKey:@"available"];
		[self store:a key:@"baseAvailable" for:current];
		if (![a length])
			SVInform(@"Base System", @"The base system is up to date.");
	}];
}

- (void)baseUpgrade:(id)sender
{
	if (SVConfirm(@"Upgrade the base system?", @"Every jail here uses it. "
	    "Each restarts once to switch; their own files stay as they are. "
	    "You can go back afterwards.", @"Upgrade"))
		[self job:[NSArray arrayWithObjects:@"jailbase", @"upgrade", nil]
		    on:current busy:@"Upgrading the base system" then:^(id j) {
			[self store:nil key:@"baseAvailable" for:current];
		}];
}

- (void)baseRevert:(id)sender
{
	NSString *v = O(sender);
	NSString *q = [v isKindOfClass:[NSString class]] && [v length] ?
	    [NSString stringWithFormat:@"Go back to FreeBSD %@?", v] :
	    @"Go back to the version before the upgrade?";

	if (SVConfirm(q, @"Every jail here restarts once on it. Their own "
	    "files stay as they are. Afterwards there's nothing more to go "
	    "back to until the next upgrade.", @"Go Back"))
		[self change:[NSArray arrayWithObjects:@"jailbase", @"revert", nil]
		    on:current busy:@"Going back"];
}

- (void)createJail:(id)sender
{
	SVForm *f = [[[SVForm alloc] initWithTitle:@"Create Jail" text:@"It's "
	    "found on the network as <name>.local, with an address from your "
	    "router: install nginx in a jail named nginx and open "
	    "http://nginx.local."] autorelease];
	NSTextField *nf = [f field:@"Jail Name" value:@"" secure:NO];
	NSString *name;

	for (;;) {
		if (![f runWithButton:@"Create"])
			return;
		name = [[nf stringValue] lowercaseString];
		/* The same name check serveradmin makes, before the wait. */
		__block NSString *problem = nil;
		__block BOOL answered = NO;
		[current run:[NSArray arrayWithObjects:@"jail", @"name-check", name,
		    nil] done:^(id json, NSString *err) {
			problem = [err ? err : [[json objectForKey:@"ok"] boolValue] ?
			    nil : [json objectForKey:@"problem"] retain];
			answered = YES;
		}];
		while (!answered)
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
			    beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
		if (problem == nil)
			break;
		[f setMessage:[problem autorelease]];
	}
	[self job:[NSArray arrayWithObjects:@"jail", @"create", name, nil]
	    on:current busy:[NSString stringWithFormat:@"Creating %@", name]
	    then:nil];
}

- (void)jailStart:(id)sender
{
	[self change:[NSArray arrayWithObjects:@"jail", @"start", O(sender), nil]
	    on:current busy:[@"Starting " stringByAppendingString:O(sender)]];
}

- (void)jailStop:(id)sender
{
	if (SVConfirm([NSString stringWithFormat:@"Stop %@?", O(sender)],
	    [NSString stringWithFormat:@"Are you sure you want to stop '%@'?",
	    O(sender)], @"Stop"))
		[self change:[NSArray arrayWithObjects:@"jail", @"stop", O(sender),
		    nil] on:current busy:[@"Stopping " stringByAppendingString:O(sender)]];
}

- (void)jailRestart:(id)sender
{
	if (SVConfirm([NSString stringWithFormat:@"Restart %@?", O(sender)],
	    [NSString stringWithFormat:@"Are you sure you want to restart '%@'?",
	    O(sender)], @"Restart"))
		[self change:[NSArray arrayWithObjects:@"jail", @"restart", O(sender),
		    nil] on:current busy:[@"Restarting " stringByAppendingString:O(sender)]];
}

- (void)jailDelete:(id)sender
{
	NSEnumerator *e = [[[self cached:@"jails"] objectForKey:@"jails"]
	    objectEnumerator];
	NSDictionary *j;
	BOOL running = NO;

	while ((j = [e nextObject]) != nil)
		if ([S([j objectForKey:@"name"]) isEqual:O(sender)])
			running = [[j objectForKey:@"running"] boolValue];
	if (SVConfirm([NSString stringWithFormat:@"Delete %@?", O(sender)],
	    [NSString stringWithFormat:@"%@%@.local and everything in it are "
	    "deleted: its files, its installed packages and its settings. "
	    "This can't be undone.", running ? [NSString stringWithFormat:
	    @"%@ is running; it's stopped first. ", O(sender)] : @"",
	    O(sender)], @"Delete"))
		[self change:[NSArray arrayWithObjects:@"jail", @"delete", O(sender),
		    nil] on:current busy:[@"Deleting " stringByAppendingString:O(sender)]];
}

- (void)jailSecurity:(id)sender
{
	NSDictionary *j = O(sender);
	NSString *n = S([j objectForKey:@"name"]);
	SVForm *f = [[[SVForm alloc] initWithTitle:[NSString stringWithFormat:
	    @"Security Options · %@", n] text:nil] autorelease];
	NSButton *raw = [f check:@"Allow Raw Sockets" on:[[j objectForKey:
	    @"raw_sockets"] boolValue]];
	NSButton *sysv, *proc = nil;

	[f note:@"Enables ping and other ICMP utilities inside the jail. "
	    "Required for network diagnostics."];
	sysv = [f check:@"Allow SysV IPC" on:[[j objectForKey:@"sysvipc"] boolValue]];
	[f note:@"Some databases, such as PostgreSQL, need it to share memory. "
	    "That memory is also shared with this computer and other jails "
	    "that have it on."];
	/* A computer whose serveradmin doesn't know it doesn't list it. */
	if ([j objectForKey:@"procfs"] != nil) {
		proc = [f check:@"Provide proc" on:
		    [[j objectForKey:@"procfs"] boolValue]];
		[f note:@"Some programs need /proc. Linux programs get theirs too, "
		    "if the jail has a /compat/linux folder. Programs in "
		    "the jail can see each other's details there."];
	}
	[f note:@"Restart the jail for changes to take effect."];
	if (![f runWithButton:@"Save"])
		return;
	[current run:[NSArray arrayWithObjects:@"jail", @"security", n,
	    @"raw_sockets", [raw state] == NSOnState ? @"on" : @"off", nil]
	    done:^(id json, NSString *err) {
		if (err)
			SVInform(@"Security", err);
	}];
	if (proc != nil)
		[current run:[NSArray arrayWithObjects:@"jail", @"security", n,
		    @"procfs", [proc state] == NSOnState ? @"on" : @"off", nil]
		    done:^(id json, NSString *err) {
			if (err)
				SVInform(@"Security", err);
		}];
	[self change:[NSArray arrayWithObjects:@"jail", @"security", n, @"sysvipc",
	    [sysv state] == NSOnState ? @"on" : @"off", nil] on:current busy:nil];
}

/* A shell on `c`, in Terminal: Terminal runs $SHELL, so SHELL is a small
 * script that runs ssh with Server's own connection settings. */
- (void)openTerminalOn:(SVConnection *)c command:(NSString *)remote
{
	NSMutableArray *a = [c sshArguments];
	[c ensureMaster];
	NSMutableString *script = [NSMutableString stringWithString:
	    @"#!/bin/sh\n# Written by Server.app for one Terminal session.\nexec /usr/bin/ssh -t"];
	NSString *path = [SVSupportDirectory() stringByAppendingPathComponent:
	    [NSString stringWithFormat:@"terminal-%@.sh", [c name]]];
	NSEnumerator *e;
	NSString *s;
	NSTask *t = [[NSTask new] autorelease];
	NSMutableDictionary *env = [NSMutableDictionary dictionaryWithDictionary:
	    [[NSProcessInfo processInfo] environment]];

	[a removeObject:@"BatchMode=yes"];
	if (remote)
		[a addObject:remote];
	e = [a objectEnumerator];
	while ((s = [e nextObject]) != nil) {
		[script appendString:@" '"];
		[script appendString:[s stringByReplacingOccurrencesOfString:@"'"
		    withString:@"'\\''"]];
		[script appendString:@"'"];
	}
	[script appendString:@"\n"];
	[script writeToFile:path atomically:YES encoding:NSUTF8StringEncoding
	    error:NULL];
	[[NSFileManager defaultManager] setAttributes:[NSDictionary
	    dictionaryWithObject:[NSNumber numberWithShort:0700]
	    forKey:NSFilePosixPermissions] ofItemAtPath:path error:NULL];
	[env setObject:path forKey:@"SHELL"];
	[t setLaunchPath:@"/System/Applications/Terminal.app/Terminal"];
	[t setCurrentDirectoryPath:NSHomeDirectory()];
	[t setEnvironment:env];
	NS_DURING
		[t launch];
	NS_HANDLER
		SVInform(@"Terminal", @"Terminal couldn't be opened.");
	NS_ENDHANDLER
}

- (void)jailConsole:(id)sender
{
	[self openTerminalOn:current command:[NSString stringWithFormat:
	    @"/usr/sbin/jexec %@ /bin/sh -l", O(sender)]];
}

- (void)jailMove:(id)sender
{
	[self moveJail:O(sender) to:nil];
}

/* A processor architecture in words: "Intel and AMD processors (amd64)",
   or as what a computer is, "an ARM computer (arm64)". */
static NSString *
SVProcessorName(NSString *arch, BOOL computer)
{
	if ([arch isEqual:@"amd64"])
		return computer ? @"an Intel or AMD computer (amd64)"
		    : @"Intel and AMD processors (amd64)";
	if ([arch isEqual:@"aarch64"] || [arch isEqual:@"arm64"])
		return computer ? @"an ARM computer (arm64)"
		    : @"ARM processors (arm64)";
	return computer ? [NSString stringWithFormat:@"a %@ computer", arch]
	    : [NSString stringWithFormat:@"%@ processors", arch];
}

- (void)moveJail:(NSDictionary *)j to:(SVConnection *)preset
{
	NSString *n = S([j objectForKey:@"name"]);
	NSArray *others = [self otherConnected];
	NSMutableArray *names = [NSMutableArray array];
	NSEnumerator *e = [others objectEnumerator];
	SVConnection *c, *to;
	SVForm *f;
	NSPopUpButton *where, *how;
	NSTextField *newName;
	NSString *mode, *dest;
	SVConnection *from = current;

	while ((c = [e nextObject]) != nil)
		[names addObject:[self displayName:c]];
	if ([others count] == 0) {
		SVInform(@"Move or Clone", @"Open another NextBSD computer in the "
		    "sidebar first; jails move between computers Server is "
		    "connected to.");
		return;
	}
	f = [[[SVForm alloc] initWithTitle:[NSString stringWithFormat:
	    @"Move or clone %@", n] text:@"Only the jail's own files and settings "
	    "are sent, not the base system. A clone gets new SSH host keys and "
	    "its own address."] autorelease];
	where = [f popup:@"To" items:names];
	if (preset != nil && [others indexOfObject:preset] != NSNotFound)
		[where selectItemAtIndex:[others indexOfObject:preset]];
	how = [f popup:@"How" items:[NSArray arrayWithObjects:@"Move (keeps its "
	    "name)", @"Clone (needs a new name)", nil]];
	newName = [f field:@"Name of the clone" value:[n stringByAppendingString:
	    @"-2"] secure:NO];
	for (;;) {
		if (![f runWithButton:@"Continue"])
			return;
		to = [others objectAtIndex:[where indexOfSelectedItem]];
		mode = [how indexOfSelectedItem] == 0 ? @"move" : @"clone";
		dest = [mode isEqual:@"move"] ? n : [[newName stringValue]
		    lowercaseString];
		if ([mode isEqual:@"clone"] && [dest isEqual:n]) {
			[f setMessage:[NSString stringWithFormat:@"A clone needs a new "
			    "name, not %@.", n]];
			continue;
		}
		break;
	}
	/* The other computer's base must be the same FreeBSD release. */
	[self setBusy:[NSString stringWithFormat:@"%@ %@ to %@",
	    [mode isEqual:@"move"] ? @"Moving" : @"Cloning", n, [to name]] for:from];
	[to run:[NSArray arrayWithObjects:@"jailbase", @"status", nil]
	    done:^(id js, NSString *err) {
		NSString *rel = S([j objectForKey:@"release"]);
		/* No base on the other computer is "base": null (NSNull), which
		 * has no objectForKey:. Asking it raised an exception that the run
		 * loop swallowed, so this block stopped here: the move stayed at
		 * "Moving..." and the "set up the base system" message below never
		 * showed (apps-server#31). */
		id base = [js isKindOfClass:[NSDictionary class]] ?
		    [js objectForKey:@"base"] : nil;
		NSString *theirs = [base isKindOfClass:[NSDictionary class]] ?
		    S([base objectForKey:@"version"]) : @"";
		NSRange pr = [theirs rangeOfString:@"-p"];

		if (pr.location != NSNotFound)
			theirs = [theirs substringToIndex:pr.location];
		if (err != nil || ![[js objectForKey:@"wired"] boolValue] ||
		    ![[js objectForKey:@"base"] isKindOfClass:[NSDictionary class]]) {
			[self setBusy:nil for:from];
			SVInform(@"Move or Clone", err ? err : ![[js objectForKey:
			    @"wired"] boolValue] ? [NSString stringWithFormat:@"%@ "
			    "has no connected Ethernet, so it can't run jails.",
			    [to name]] : [NSString stringWithFormat:@"Set up the base "
			    "system on %@ first (Jails).", [to name]]);
			return;
		}
		if (![theirs isEqual:rel]) {
			[self setBusy:nil for:from];
			SVInform([NSString stringWithFormat:@"Can't move %@ to %@", n,
			    [to name]], [NSString stringWithFormat:@"%@ runs FreeBSD %@ "
			    "and %@'s jails run %@. Update the older computer to the "
			    "same NextBSD release first; its jails are upgraded with it.",
			    n, rel, [to name], theirs]);
			return;
		}
		/* And the same kind of processor: what's installed in a jail
		 * is built for one, and nothing runs the other's
		 * (nextbsd/nextbsd#840). The jail says what it's built for
		 * when its computer's serveradmin lists that; otherwise it's
		 * the computer it is on. */
		NSString *arch = S([j objectForKey:@"arch"]);
		NSString *theirArch = S([js objectForKey:@"arch"]);

		if ([arch length] == 0)
			arch = S([[from status] objectForKey:@"arch"]);
		if ([theirArch length] == 0)
			theirArch = S([[to status] objectForKey:@"arch"]);
		if ([arch length] > 0 && [theirArch length] > 0 &&
		    ![arch isEqual:theirArch]) {
			[self setBusy:nil for:from];
			SVInform([NSString stringWithFormat:@"Can't %@ %@ to %@",
			    [mode isEqual:@"move"] ? @"move" : @"clone", n, [to name]],
			    [NSString stringWithFormat:@"What's installed in %@ is "
			    "built for %@, and %@ is %@. A jail can move or be cloned "
			    "only between computers with the same kind of processor.",
			    n, SVProcessorName(arch, NO), [to name],
			    SVProcessorName(theirArch, YES)]);
			return;
		}
		void (^send)(void) = ^{
			/* The receiver checks the architecture again, where its
			 * serveradmin takes it. */
			SVPipe(from, [NSArray arrayWithObjects:@"jail", @"send", n, nil],
			    to, [to supports:@"jail-arch"] && [arch length] > 0 ?
			    [NSArray arrayWithObjects:@"jail", @"receive", dest, mode,
			    rel, arch, nil] :
			    [NSArray arrayWithObjects:@"jail", @"receive", dest, mode,
			    rel, nil], ^(id json, NSString *e2) {
				if (e2 != nil) {
					[self setBusy:nil for:from];
					SVInform(@"Move or Clone", e2);
					if ([mode isEqual:@"move"])
						[from run:[NSArray arrayWithObjects:@"jail",
						    @"start", n, nil] done:^(id x, NSString *y) {
							[self loadSection:@"jails" for:from];
						}];
					return;
				}
				/* A moved jail is deleted here only after it has
				 * started there. */
				if ([mode isEqual:@"move"])
					[from run:[NSArray arrayWithObjects:@"jail", @"delete",
					    n, nil] done:^(id x, NSString *y) {
						[self setBusy:nil for:from];
						[self loadSection:@"jails" for:from];
					}];
				else {
					[self setBusy:nil for:from];
					[self loadSection:@"jails" for:from];
				}
			});
		};
		if ([mode isEqual:@"move"])
			/* Stopped first, so two copies never answer the same
			 * name.local. */
			[from run:[NSArray arrayWithObjects:@"jail", @"stop", n, nil]
			    done:^(id x, NSString *e3) {
				if (e3 != nil) {
					[self setBusy:nil for:from];
					SVInform(@"Move", e3);
					return;
				}
				send();
			}];
		else
			send();
	}];
}

/* ---- drag and drop ------------------------------------------------------ */

- (BOOL)canDropOn:(SVConnection *)c
{
	return c != nil && c != current && [c state] == SVStateConnected;
}

- (void)dropJail:(NSString *)payload on:(SVConnection *)c
{
	NSArray *parts = [payload componentsSeparatedByString:@"\n"];
	NSEnumerator *e;
	NSDictionary *j;

	if ([parts count] != 2 || ![[parts objectAtIndex:0] isEqual:[current name]])
		return;
	e = [[[self cached:@"jails"] objectForKey:@"jails"] objectEnumerator];
	while ((j = [e nextObject]) != nil)
		if ([[j objectForKey:@"name"] isEqual:[parts objectAtIndex:1]]) {
			[self moveJail:j to:c];
			return;
		}
}

/* Files dragged from Workspace onto a computer: copied there with sftp. */
- (void)dropFiles:(NSArray *)files on:(SVConnection *)c
{
	NSString *me = NSUserName();
	SVForm *f = [[[SVForm alloc] initWithTitle:[NSString stringWithFormat:
	    @"Copy %lu item%@ to %@", (unsigned long)[files count],
	    [files count] == 1 ? @"" : @"s", [c name]] text:@"Folders are copied "
	    "with everything in them. Anything already there with the same name "
	    "is replaced."] autorelease];
	NSTextField *to = [f field:[NSString stringWithFormat:@"Folder on %@",
	    [c name]] value:[@"/Local/Users/" stringByAppendingString:me]
	    secure:NO];
	NSMutableArray *a;
	NSString *target;
	NSMutableString *batch;
	NSEnumerator *e;
	NSString *path;
	NSTask *t;
	NSPipe *in;

	if (![f runWithButton:@"Copy"])
		return;
	a = [c sshArguments];
	[c ensureMaster];
	target = [a lastObject];
	[a removeLastObject];
	[a insertObject:@"-b" atIndex:0];
	[a insertObject:@"-" atIndex:1];
	[a addObject:target];
	batch = [NSMutableString stringWithFormat:@"cd \"%@\"\n", [to stringValue]];
	e = [files objectEnumerator];
	while ((path = [e nextObject]) != nil)
		[batch appendFormat:@"put -R \"%@\"\n", path];
	t = [[NSTask new] autorelease];
	in = [NSPipe pipe];
	[t setLaunchPath:@"/usr/bin/sftp"];
	[t setCurrentDirectoryPath:@"/"];
	[t setArguments:a];
	[t setStandardInput:in];
	[self setBusy:[NSString stringWithFormat:@"Copying to %@", [c name]] for:current];
	NS_DURING
		[t launch];
		[[in fileHandleForWriting] writeData:[batch dataUsingEncoding:
		    NSUTF8StringEncoding]];
		[[in fileHandleForWriting] closeFile];
		[t waitUntilExit];
		if ([t terminationStatus] != 0)
			SVInform(@"Copy", [NSString stringWithFormat:@"Couldn't copy "
			    "everything to %@:%@.", [c name], [to stringValue]]);
	NS_HANDLER
		SVInform(@"Copy", @"sftp couldn't be started.");
	NS_ENDHANDLER
	[self setBusy:nil for:current];
}

/* ---- Network Boot ------------------------------------------------------ */

- (void)renderNetboot:(SVPage *)p
{
	NSDictionary *nb = [self cached:@"netboot"];
	NSArray *images = [nb objectForKey:@"images"];
	NSString *edition = S([nb objectForKey:@"edition"]);
	NSEnumerator *e;
	NSDictionary *d;
	BOOL on = [[nb objectForKey:@"on"] boolValue];

	[p title:@"Network Boot"];
	if (![current supports:@"netboot"]) {
		[p text:@"Network Boot needs a newer NextBSD on this computer. "
		    "Install it in Updates."];
		return;
	}
	if (nb == nil) {
		[p note:@"Loading…"];
		[self errorLine:p key:@"netboot"];
		return;
	}
	if (![[nb objectForKey:@"available"] boolValue]) {
		[p text:@"Network Boot needs netbootd, which isn't installed on "
		    "this computer."];
		return;
	}
	if ([self progressFor:current] != nil) {
		[self renderProgress:p state:[self progressFor:current]];
		return;
	}
	[p beginCard:on ? @"On" : @"Off"];
	if (on) {
		[p text:@"Computers on the same wired network can start NextBSD "
		    "from this one. In the computer's start-up menu, choose its "
		    "network port (PXE, IPv4)."];
		[p note:@"What's on that computer's disks stays as it is."];
	} else
		[p text:@"Start other computers on the wired network with NextBSD "
		    "from this one: no USB stick, and nothing changes on their "
		    "disks."];
	if (![[nb objectForKey:@"wired"] boolValue])
		[p note:@"This computer has no connected Ethernet. Network Boot "
		    "needs it; WLAN can't be used."];
	if ([self busyFor:current] == nil) {
		if (on)
			[p buttons:[NSArray arrayWithObjects:
			    SVButton(@"Turn Off", self, @selector(netbootOff:), nil),
			    SVButton(@"Update", self, @selector(netbootOn:), edition),
			    nil]];
		else {
			NSButton *b = SVButton(@"Turn On", self,
			    @selector(netbootOn:), [edition length] ? edition :
			    @"desktop");
			[b setEnabled:[[nb objectForKey:@"wired"] boolValue]];
			[p buttons:[NSArray arrayWithObject:b]];
		}
	}
	[p endCard];
	if ([images count] == 0) {
		[p note:@"Turning it on downloads NextBSD for 64-bit PCs and for "
		    "64-bit ARM computers, and iPXE, which starts them. The "
		    "network keeps its own router: this computer gives out no "
		    "addresses."];
		return;
	}
	[p heading:@"What computers start"];
	e = [images objectEnumerator];
	while ((d = [e nextObject]) != nil)
		[p row:[S([d objectForKey:@"arch"]) isEqual:@"arm64"] ?
		    @"64-bit ARM computers" : @"64-bit PCs"
		    detail:[NSString stringWithFormat:@"%@ · %@",
		    S([d objectForKey:@"name"]), SVBytes(D([d objectForKey:@"size"]))]
		    buttons:nil];
	if ([self busyFor:current] == nil) {
		BOOL server = [edition isEqual:@"server"];
		[p buttons:[NSArray arrayWithObjects:
		    SVButton(server ? @"Use the Desktop Instead" :
		    @"Use the Text Console Instead", self, @selector(netbootOn:),
		    server ? @"desktop" : @"server"),
		    SVButton(@"Delete Downloads…", self, @selector(netbootRemove:),
		    nil), nil]];
	}
}

- (void)netbootOn:(id)sender
{
	[self job:[NSArray arrayWithObjects:@"netboot", @"on",
	    O(sender), nil] on:current busy:@"Setting up Network Boot" then:nil];
}

- (void)netbootOff:(id)sender
{
	[self change:[NSArray arrayWithObjects:@"netboot", @"off", nil]
	    on:current busy:@"Turning off Network Boot"];
}

- (void)netbootRemove:(id)sender
{
	if (!SVConfirm(@"Delete the downloads?", @"Network Boot is turned off. "
	    "Turning it on again downloads NextBSD again.", @"Delete"))
		return;
	[self change:[NSArray arrayWithObjects:@"netboot", @"remove", nil]
	    on:current busy:@"Deleting the downloads"];
}

/* ---- Logs -------------------------------------------------------------- */

- (void)renderLogs:(SVPage *)p
{
	NSDictionary *cs = [self cached:@"crash"];
	NSArray *dumps = [[self cached:@"dumps"] objectForKey:@"dumps"];
	NSArray *sess = [[self cached:@"sessions"] objectForKey:@"sessions"];
	NSArray *lines = [[self cached:@"recent"] objectForKey:@"lines"];
	NSEnumerator *e;
	NSDictionary *d;
	NSString *l;

	[p title:@"Logs"];
	[p beginCard:@"Crash dumps"];
	if (cs == nil)
		[p note:@"Loading…"];
	else if (![[cs objectForKey:@"available"] boolValue])
		[p text:@"Crash dumps over the network need netdumpd, which isn't "
		    "installed on this computer yet."];
	else if ([[cs objectForKey:@"collecting"] boolValue]) {
		NSArray *others = [self otherConnected];
		SVConnection *o;

		[p text:@"Collecting: other computers send their kernel crash "
		    "dumps here when they crash."];
		e = [others objectEnumerator];
		while ((o = [e nextObject]) != nil) {
			NSDictionary *oc = [[cache objectForKey:[o name]]
			    objectForKey:@"crash"];
			BOOL sends = [S([oc objectForKey:@"sending_to"]) isEqual:
			    [current isLocal] ? [[S([[current status] objectForKey:
			    @"hostname"]) componentsSeparatedByString:@"."]
			    objectAtIndex:0] : [current name]];
			[p row:[o name] detail:sends ? @"Sends here" : @"Keeps its own"
			    buttons:[NSArray arrayWithObject:SVCheck(@"Sends here", sends,
			    self, @selector(toggleSender:), o)]];
			if (oc == nil)
				[o run:[NSArray arrayWithObjects:@"crashdumps", @"status",
				    nil] done:^(id json, NSString *err) {
					if (json) {
						[self store:json key:@"crash" for:o];
						[self render];
					}
				}];
		}
		[p buttons:[NSArray arrayWithObject:SVButton(@"Stop Collecting…",
		    self, @selector(collect:), @"off")]];
		[p heading:@"Crash dumps received"];
		if ([dumps count] == 0)
			[p note:@"None yet."];
		e = [dumps objectEnumerator];
		while ((d = [e nextObject]) != nil) {
			NSDictionary *sv = [self savingFor:[d objectForKey:@"vmcore"]];
			double total = D([d objectForKey:@"size"]);

			[p row:[NSString stringWithFormat:@"%@ · %@",
			    S([d objectForKey:@"computer"]), S([d objectForKey:@"panic"])]
			    detail:[NSString stringWithFormat:@"%@ · %@",
			    S([d objectForKey:@"when"]), SVBytes(total)]
			    buttons:sv ? nil : [NSArray arrayWithObjects:
			    SVButton(@"Save…", self, @selector(saveDump:), d),
			    SVButton(@"Delete", self, @selector(deleteDump:), d), nil]];
			if (sv != nil) {
				double got = [self savedBytes:sv];
				[p bar:total > 0 ? MIN(got / total, 1.0) : 0
				    label:[NSString stringWithFormat:
				    @"Saving to Downloads… %@ of %@", SVBytes(got),
				    SVBytes(total)]];
			}
		}
	} else {
		NSString *to = S([cs objectForKey:@"sending_to"]);
		if ([to length])
			[p text:[NSString stringWithFormat:@"If this computer crashes, "
			    "the dump goes to %@ over the network.", to]];
		else
			[p text:@"If this computer crashes, the dump is saved on its "
			    "own disk."];
		[p buttons:[NSArray arrayWithObject:SVButton(@"Collect Them Here…",
		    self, @selector(collect:), @"on")]];
	}
	[p endCard];

	[p heading:@"Who's connected now"];
	if ([sess count] == 0)
		[p note:@"Nobody is signed in at the console or a terminal."];
	e = [sess objectEnumerator];
	while ((d = [e nextObject]) != nil)
		[p row:S([d objectForKey:@"user"]) detail:[NSString stringWithFormat:
		    @"%@%@ · since %@", S([d objectForKey:@"line"]),
		    [S([d objectForKey:@"from"]) length] ? [@" from " stringByAppendingString:
		    S([d objectForKey:@"from"])] : @"", S([d objectForKey:@"since"])]
		    buttons:nil];

	[p heading:@"Recent events"];
	{
		NSTextField *search = [[[NSTextField alloc] initWithFrame:
		    NSMakeRect(0, 0, 220, SV_FIELD_H)] autorelease];
		[search setStringValue:logSearch ? logSearch : @""];
		[search setTarget:self];
		[search setAction:@selector(searchLog:)];
		[[search cell] setPlaceholderString:@"Search…"];
		[p buttons:[NSArray arrayWithObjects:search, SVButton(@"Save…", self,
		    @selector(saveLog:), nil), nil]];
		if ([self savingFor:[@"log:" stringByAppendingString:
		    [current name]]] != nil)
			[p note:@"Saving system.log to Downloads…"];
	}
	/* Newest first. */
	e = [lines reverseObjectEnumerator];
	while ((l = [e nextObject]) != nil)
		[p note:l];
}

- (void)collect:(id)sender
{
	BOOL on = [O(sender) isEqual:@"on"];

	if (on && !SVConfirm(@"Collect crash dumps here?", @"When another "
	    "computer crashes, it sends its kernel memory here over the "
	    "network, so you can look at it even if its own disk is the "
	    "problem.", @"Collect Here"))
		return;
	if (!on && !SVConfirm(@"Stop collecting crash dumps?", @"Dumps already "
	    "received stay until you delete them.", @"Stop Collecting"))
		return;
	[self change:[NSArray arrayWithObjects:@"crashdumps", @"collect",
	    on ? @"on" : @"off", nil] on:current busy:nil];
}

/* A computer's own host name, first label, case kept ("Macmini7",
 * "ROG-STRIX-G16CHR"): what it calls itself on the network and what its crash
 * dumps are filed under (net.netdump.path is its gethostname()). Its name in
 * the sidebar can differ ("This computer"); that is only for show. */
static NSString *
SVHostLabel(SVConnection *c)
{
	NSString *h = S([[c status] objectForKey:@"hostname"]);

	if ([h length] == 0)
		return ([c name]);
	return ([[h componentsSeparatedByString:@"."] objectAtIndex:0]);
}

- (void)toggleSender:(id)sender
{
	SVConnection *o = O(sender), *col = current;
	BOOL on = [(NSButton *)sender state] == NSOnState;
	NSString *me = SVHostLabel(col);

	[self setBusy:@"Setting up" for:col];
	/* The collector makes the sender's directory first: netdumpd only
	 * uses one that exists. */
	[col run:[NSArray arrayWithObjects:@"crashdumps", @"expect", SVHostLabel(o), nil]
	    done:^(id x, NSString *e1) {
		if (on && e1 != nil) {
			/* Without its directory the collector would drop the
			 * dumps; say so rather than set up the sender. */
			[self setBusy:nil for:col];
			SVInform(@"Crash dumps", e1);
			[self render];
			return;
		}
		[o run:[NSArray arrayWithObjects:@"crashdumps", @"send",
		    on ? me : @"off", nil] done:^(id json, NSString *err) {
			[self setBusy:nil for:col];
			if (err)
				SVInform(@"Crash dumps", err);
			else
				[self store:json key:@"crash" for:o];
			[self render];
		}];
	}];
}

- (void)deleteDump:(id)sender
{
	NSDictionary *d = O(sender);
	NSString *dir = [[d objectForKey:@"info"] stringByDeletingLastPathComponent];

	[self change:[NSArray arrayWithObjects:@"crashdumps", @"delete",
	    [dir isEqual:@"/var/crash"] ? @"-" : [dir lastPathComponent],
	    S([d objectForKey:@"host"]), S([d objectForKey:@"number"]), nil]
	    on:current busy:nil];
}

/* ---- saving into ~/Downloads ------------------------------------------ */

/* Copy files from the computer into ~/Downloads, as `names`, with
 * `ssh … cat`: the same login every other command uses. (sftp -b runs ssh
 * in BatchMode, which turns off server-askpass, so a root with no password
 * refused it whenever there was no shared connection.) Each file arrives
 * as NAME.part, one after another, and they are renamed when all are in,
 * so Downloads never holds half a file under its real name. `key` names
 * the save for savingFor: (the page shows its progress against `total`
 * bytes); the result is reported when the last copy ends. */
- (void)download:(NSArray *)remotes as:(NSArray *)names total:(double)total
	     key:(NSString *)key title:(NSString *)title from:(SVConnection *)c
{
	NSString *down = [NSHomeDirectory() stringByAppendingPathComponent:
	    @"Downloads"];
	NSMutableArray *parts = [NSMutableArray array];
	NSMutableDictionary *st;
	NSUInteger i;

	if ([saves objectForKey:key] != nil)
		return;		/* already saving that */
	[[NSFileManager defaultManager] createDirectoryAtPath:down
	    withIntermediateDirectories:YES attributes:nil error:NULL];
	for (i = 0; i < [remotes count]; i++)
		[parts addObject:[[down stringByAppendingPathComponent:
		    [names objectAtIndex:i]] stringByAppendingString:@".part"]];
	st = [NSMutableDictionary dictionaryWithObjectsAndKeys:remotes,
	    @"remotes", parts, @"parts", names, @"names", down, @"down",
	    title, @"title", [NSNumber numberWithDouble:total], @"total",
	    c, @"connection", [c name], @"computer",
	    [NSNumber numberWithUnsignedInt:0], @"next", nil];
	[saves setObject:st forKey:key];
	[c ensureMaster];
	if (![self copyNext:st]) {
		[saves removeObjectForKey:key];
		[self finishSave:st ok:NO];
		return;
	}
	if (saveTimer == nil)
		saveTimer = [[NSTimer scheduledTimerWithTimeInterval:1 target:self
		    selector:@selector(saveTick:) userInfo:nil repeats:YES] retain];
	[self render];
}

/* Start copying the save's next file; NO if ssh couldn't be started. */
- (BOOL)copyNext:(NSMutableDictionary *)st
{
	SVConnection *c = [st objectForKey:@"connection"];
	NSUInteger i = [[st objectForKey:@"next"] unsignedIntValue];
	NSString *remote = [[st objectForKey:@"remotes"] objectAtIndex:i];
	NSString *part = [[st objectForKey:@"parts"] objectAtIndex:i];
	NSMutableArray *a = [c sshArguments];
	NSMutableDictionary *env = [NSMutableDictionary dictionaryWithDictionary:
	    [[NSProcessInfo processInfo] environment]];
	NSTask *t = [[NSTask new] autorelease];
	NSPipe *err = [NSPipe pipe];
	NSFileHandle *out;

	[[NSFileManager defaultManager] createFileAtPath:part contents:nil
	    attributes:nil];
	if ((out = [NSFileHandle fileHandleForWritingAtPath:part]) == nil) {
		[st setObject:[@"Can't write to Downloads." dataUsingEncoding:
		    NSUTF8StringEncoding] forKey:@"errors"];
		return NO;
	}
	[env addEntriesFromDictionary:[c sshEnvironment]];
	[a addObject:[NSString stringWithFormat:@"cat -- '%@'",
	    [remote stringByReplacingOccurrencesOfString:@"'"
	    withString:@"'\\''"]]];
	[t setLaunchPath:@"/usr/bin/ssh"];
	[t setCurrentDirectoryPath:@"/"];
	[t setArguments:a];
	[t setEnvironment:env];
	[t setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
	[t setStandardOutput:out];
	[t setStandardError:err];
	[st setObject:t forKey:@"task"];
	[st setObject:err forKey:@"err"];
	[st removeObjectForKey:@"errors"];
	[[NSNotificationCenter defaultCenter] addObserver:self
	    selector:@selector(downloadEnded:)
	    name:NSTaskDidTerminateNotification object:t];
	NS_DURING
		[t launch];
		[out closeFile];	/* ssh has its own copy */
		/* ssh's messages: read as they come, so a full pipe can't
		 * stop it. */
		[[NSNotificationCenter defaultCenter] addObserver:self
		    selector:@selector(downloadErrors:)
		    name:NSFileHandleReadToEndOfFileCompletionNotification
		    object:[err fileHandleForReading]];
		[[err fileHandleForReading] readToEndOfFileInBackgroundAndNotify];
	NS_HANDLER
		[[NSNotificationCenter defaultCenter] removeObserver:self
		    name:NSTaskDidTerminateNotification object:t];
		[out closeFile];
		[st setObject:[@"ssh couldn't be started." dataUsingEncoding:
		    NSUTF8StringEncoding] forKey:@"errors"];
		return NO;
	NS_ENDHANDLER
	return YES;
}

- (void)downloadErrors:(NSNotification *)n
{
	NSEnumerator *e = [saves objectEnumerator];
	NSMutableDictionary *st;

	while ((st = [e nextObject]) != nil)
		if ([[st objectForKey:@"err"] fileHandleForReading] == [n object])
			[st setObject:[[n userInfo] objectForKey:
			    NSFileHandleNotificationDataItem] forKey:@"errors"];
	[[NSNotificationCenter defaultCenter] removeObserver:self
	    name:NSFileHandleReadToEndOfFileCompletionNotification
	    object:[n object]];
}

/* The state of a save running now, or nil. */
- (NSDictionary *)savingFor:(NSString *)key
{
	return [saves objectForKey:key];
}

/* Bytes in so far. */
- (double)savedBytes:(NSDictionary *)st
{
	NSEnumerator *e = [[st objectForKey:@"parts"] objectEnumerator];
	NSString *f;
	double n = 0;

	while ((f = [e nextObject]) != nil)
		n += [[[NSFileManager defaultManager] attributesOfItemAtPath:f
		    error:NULL] fileSize];
	return n;
}

- (void)saveTick:(NSTimer *)timer
{
	if ([saves count] == 0) {
		[saveTimer invalidate];
		DESTROY(saveTimer);
		return;
	}
	if ([section isEqual:@"logs"])
		[self render];
}

- (void)downloadEnded:(NSNotification *)n
{
	NSTask *t = [n object];
	NSString *key = nil, *k;
	NSEnumerator *e = [saves keyEnumerator];
	NSMutableDictionary *st;
	NSUInteger next;

	[[NSNotificationCenter defaultCenter] removeObserver:self
	    name:NSTaskDidTerminateNotification object:t];
	while ((k = [e nextObject]) != nil)
		if ([[saves objectForKey:k] objectForKey:@"task"] == t)
			key = k;
	if (key == nil)
		return;
	st = [saves objectForKey:key];
	next = [[st objectForKey:@"next"] unsignedIntValue] + 1;
	if ([t terminationStatus] == 0 &&
	    next < [[st objectForKey:@"remotes"] count]) {
		[st setObject:[NSNumber numberWithUnsignedInt:next]
		    forKey:@"next"];
		if ([self copyNext:st])
			return;
	}
	/* ssh's stderr may still be on its way: wait for it, briefly. */
	if ([t terminationStatus] != 0 && [st objectForKey:@"errors"] == nil)
		[[NSRunLoop currentRunLoop] runUntilDate:
		    [NSDate dateWithTimeIntervalSinceNow:0.3]];
	st = [[st retain] autorelease];
	[saves removeObjectForKey:key];
	[self finishSave:st ok:[t terminationStatus] == 0];
}

/* Rename the .part files (or remove them) and say how it went. */
- (void)finishSave:(NSDictionary *)st ok:(BOOL)ok
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *parts = [st objectForKey:@"parts"];
	NSArray *names = [st objectForKey:@"names"];
	NSString *why;
	NSUInteger i;

	for (i = 0; ok && i < [parts count]; i++)
		if (![fm fileExistsAtPath:[parts objectAtIndex:i]])
			ok = NO;
	for (i = 0; i < [parts count]; i++) {
		NSString *part = [parts objectAtIndex:i];
		NSString *dest = [[st objectForKey:@"down"]
		    stringByAppendingPathComponent:[names objectAtIndex:i]];
		if (ok) {
			[fm removeItemAtPath:dest error:NULL];	/* an older copy */
			[fm moveItemAtPath:part toPath:dest error:NULL];
		} else
			[fm removeItemAtPath:part error:NULL];
	}
	[self render];
	if (ok) {
		SVInform([st objectForKey:@"title"], [NSString stringWithFormat:
		    @"Saved %@ to Downloads.", [names componentsJoinedByString:
		    @" and "]]);
		return;
	}
	why = [[[NSString alloc] initWithData:[st objectForKey:@"errors"]
	    encoding:NSUTF8StringEncoding] autorelease];
	why = [why stringByTrimmingCharactersInSet:
	    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
	SVInform([st objectForKey:@"title"], [NSString stringWithFormat:
	    @"Couldn't copy it from %@%@", [st objectForKey:@"computer"],
	    [why length] ? [@": " stringByAppendingString:why] : @"."]);
}

- (void)saveDump:(id)sender
{
	NSDictionary *d = O(sender);
	NSString *pre = [NSString stringWithFormat:@"%@-",
	    S([d objectForKey:@"computer"])];
	NSString *num = S([d objectForKey:@"number"]);

	[self download:[NSArray arrayWithObjects:[d objectForKey:@"vmcore"],
	    [d objectForKey:@"info"], nil] as:[NSArray arrayWithObjects:
	    [NSString stringWithFormat:@"%@vmcore.%@", pre, num],
	    [NSString stringWithFormat:@"%@info.%@", pre, num], nil]
	    total:D([d objectForKey:@"size"]) key:[d objectForKey:@"vmcore"]
	    title:@"Crash dump" from:current];
}

- (void)searchLog:(id)sender
{
	NSString *s = [sender stringValue];

	ASSIGN(logSearch, [s length] ? s : nil);
	[self loadSection:@"logs" for:current];
}

- (void)saveLog:(id)sender
{
	[self download:[NSArray arrayWithObject:@"/private/var/log/system.log"]
	    as:[NSArray arrayWithObject:[NSString stringWithFormat:
	    @"%@-system.log", [current name]]] total:0
	    key:[@"log:" stringByAppendingString:[current name]]
	    title:@"Logs" from:current];
}

@end
