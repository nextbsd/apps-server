/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * SVBrowser: the NextBSD computers on this network, from Bonjour. Every
 * NextBSD computer with Remote Login on advertises _nextbsd-admin._tcp
 * (nextbsd-userland sshd-mdns-register) with TXT model, version and
 * protocol. Nothing is ever added by hand.
 */

#import <Foundation/Foundation.h>

@protocol SVBrowserDelegate
/* name: "nb-server"; info: host ("nb-server.local"), model, version */
- (void)browserFound:(NSString *)name info:(NSDictionary *)info;
- (void)browserLost:(NSString *)name;
@end

@interface SVBrowser : NSObject
{
	id delegate;
	void *browseRef;		/* DNSServiceRef */
	NSMutableDictionary *resolving;	/* name -> NSValue(DNSServiceRef) */
	NSTimer *timer;
}
- (id)initWithDelegate:(id)d;
- (void)start;
- (void)stop;
/* Called by the dns_sd callbacks. */
- (void)found:(NSString *)name;
- (void)lost:(NSString *)name;
- (void)resolved:(NSString *)name host:(NSString *)host txt:(NSDictionary *)txt;
@end
