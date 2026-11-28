/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * Server.app: manage this NextBSD computer and every other one on the
 * network (E42, nextbsd/nextbsd#654).
 */

#import <AppKit/AppKit.h>
#import "SVController.h"

int
main(int argc, const char **argv)
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	SVController *c;

	[NSApplication sharedApplication];
	c = [[SVController alloc] init];
	[NSApp setDelegate:c];
	[NSApp run];
	[c release];
	[pool release];
	return 0;
}
