/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SVBrowser.h"

#include <sys/select.h>
#include <arpa/inet.h>
#include <dns_sd.h>
#include <string.h>

#define	SV_SERVICE	"_nextbsd-admin._tcp"

static void
browse_cb(DNSServiceRef ref, DNSServiceFlags flags, uint32_t ifi,
    DNSServiceErrorType err, const char *name, const char *type,
    const char *domain, void *ctx)
{
	SVBrowser *b = (SVBrowser *)ctx;
	NSString *n;

	(void)ref; (void)ifi; (void)type; (void)domain;
	if (err != kDNSServiceErr_NoError)
		return;
	n = [NSString stringWithUTF8String:name];
	if (flags & kDNSServiceFlagsAdd)
		[b found:n];
	else
		[b lost:n];
}

static NSString *
txt_value(const unsigned char *txt, uint16_t len, const char *key)
{
	uint8_t vlen = 0;
	const void *v = TXTRecordGetValuePtr(len, txt, key, &vlen);

	if (v == NULL)
		return @"";
	return [[[NSString alloc] initWithBytes:v length:vlen
	    encoding:NSUTF8StringEncoding] autorelease];
}

static void
resolve_cb(DNSServiceRef ref, DNSServiceFlags flags, uint32_t ifi,
    DNSServiceErrorType err, const char *full, const char *host,
    uint16_t port, uint16_t txtlen, const unsigned char *txt, void *ctx)
{
	NSArray *pair = (NSArray *)ctx;
	SVBrowser *b = [pair objectAtIndex:0];
	NSString *name = [pair objectAtIndex:1];
	NSString *h;

	(void)ref; (void)flags; (void)ifi; (void)full; (void)port;
	if (err != kDNSServiceErr_NoError)
		return;
	h = [NSString stringWithUTF8String:host];
	if ([h hasSuffix:@"."])
		h = [h substringToIndex:[h length] - 1];
	[b resolved:name host:h txt:[NSDictionary dictionaryWithObjectsAndKeys:
	    txt_value(txt, txtlen, "model"), @"model",
	    txt_value(txt, txtlen, "version"), @"version",
	    txt_value(txt, txtlen, "protocol"), @"protocol", nil]];
}

@implementation SVBrowser

- (id)initWithDelegate:(id)d
{
	if ((self = [super init]) != nil) {
		delegate = d;
		resolving = [NSMutableDictionary new];
	}
	return self;
}

- (void)dealloc
{
	[self stop];
	[resolving release];
	[super dealloc];
}

- (void)start
{
	DNSServiceRef ref;

	if (browseRef != NULL)
		return;
	if (DNSServiceBrowse(&ref, 0, 0, SV_SERVICE, "local.", browse_cb, self)
	    != kDNSServiceErr_NoError)
		return;
	browseRef = ref;
	timer = [[NSTimer scheduledTimerWithTimeInterval:0.3 target:self
	    selector:@selector(poll:) userInfo:nil repeats:YES] retain];
}

- (void)stop
{
	NSEnumerator *e = [resolving objectEnumerator];
	NSValue *v;

	[timer invalidate];
	DESTROY(timer);
	while ((v = [e nextObject]) != nil)
		DNSServiceRefDeallocate([v pointerValue]);
	[resolving removeAllObjects];
	if (browseRef != NULL)
		DNSServiceRefDeallocate(browseRef);
	browseRef = NULL;
}

/* Process whatever mDNSResponder has sent, without blocking. */
static void
drain(DNSServiceRef ref)
{
	int fd = DNSServiceRefSockFD(ref);
	fd_set r;
	struct timeval tv = { 0, 0 };

	if (fd < 0)
		return;
	for (int i = 0; i < 16; i++) {
		FD_ZERO(&r);
		FD_SET(fd, &r);
		if (select(fd + 1, &r, NULL, NULL, &tv) <= 0)
			break;
		if (DNSServiceProcessResult(ref) != kDNSServiceErr_NoError)
			break;
	}
}

- (void)poll:(NSTimer *)t
{
	NSArray *refs;
	NSEnumerator *e;
	NSValue *v;

	if (browseRef != NULL)
		drain(browseRef);
	refs = [resolving allValues];
	e = [refs objectEnumerator];
	while ((v = [e nextObject]) != nil)
		drain([v pointerValue]);
}

- (void)found:(NSString *)name
{
	DNSServiceRef ref;
	NSArray *ctx;

	if ([resolving objectForKey:name] != nil)
		return;
	ctx = [[NSArray alloc] initWithObjects:self, name, nil];	/* kept */
	if (DNSServiceResolve(&ref, 0, 0, [name UTF8String], SV_SERVICE,
	    "local.", resolve_cb, ctx) != kDNSServiceErr_NoError)
		return;
	[resolving setObject:[NSValue valueWithPointer:ref] forKey:name];
}

- (void)lost:(NSString *)name
{
	NSValue *v = [resolving objectForKey:name];

	if (v != nil) {
		DNSServiceRefDeallocate([v pointerValue]);
		[resolving removeObjectForKey:name];
	}
	[delegate browserLost:name];
}

- (void)resolved:(NSString *)name host:(NSString *)host txt:(NSDictionary *)txt
{
	NSMutableDictionary *info = [NSMutableDictionary dictionaryWithDictionary:txt];
	NSValue *v = [[[resolving objectForKey:name] retain] autorelease];

	[info setObject:host forKey:@"host"];
	/* One answer is enough; drop the resolve. */
	if (v != nil) {
		[resolving removeObjectForKey:name];
		[self performSelector:@selector(dropRef:) withObject:v afterDelay:0];
	}
	[delegate browserFound:name info:info];
}

- (void)dropRef:(NSValue *)v
{
	DNSServiceRefDeallocate([v pointerValue]);
}
@end
