/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "SVConnection.h"

#include <string.h>

#include <unistd.h>

/* serveradmin's protocol this Server understands. */
#define	SV_PROTOCOL	1

NSString *
SVSupportDirectory(void)
{
	NSString *d = [NSHomeDirectory() stringByAppendingPathComponent:
	    @"Library/Server"];
	NSFileManager *fm = [NSFileManager defaultManager];

	[fm createDirectoryAtPath:[d stringByAppendingPathComponent:@"keys"]
	    withIntermediateDirectories:YES attributes:
	    [NSDictionary dictionaryWithObject:[NSNumber numberWithShort:0700]
	    forKey:NSFilePosixPermissions] error:NULL];
	return d;
}

/* One argument quoted for the remote shell: ssh joins its arguments. */
static NSString *
SVQuote(NSString *a)
{
	NSMutableString *m = [NSMutableString stringWithString:@"'"];

	[m appendString:[a stringByReplacingOccurrencesOfString:@"'"
	    withString:@"'\\''"]];
	[m appendString:@"'"];
	return m;
}

/* A finished task's outcome, handed back to the main thread. */
@interface SVResult : NSObject
{
@public
	SVDone done;
	NSData *out;
	NSString *err;
	int status;
}
@end
@implementation SVResult
- (void)dealloc
{
	[done release];
	[out release];
	[err release];
	[super dealloc];
}
@end

static NSString *
SVTrim(NSString *s)
{
	return [s stringByTrimmingCharactersInSet:
	    [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* What ssh's own failure means, for a person. */
static NSString *
SVSSHProblem(NSString *err, NSString *name)
{
	if ([err rangeOfString:@"REMOTE HOST IDENTIFICATION HAS CHANGED"].location
	    != NSNotFound || [err rangeOfString:@"Host key verification failed"]
	    .location != NSNotFound)
		return [NSString stringWithFormat:@"%@ isn't the computer Server "
		    "knew by that name: its identity has changed. If it was "
		    "reinstalled, remove it from ~/Library/Server/known_hosts.", name];
	if ([err rangeOfString:@"Connection refused"].location != NSNotFound)
		return [NSString stringWithFormat:@"Remote Login is off on %@.", name];
	if ([err rangeOfString:@"Could not resolve"].location != NSNotFound ||
	    [err rangeOfString:@"timed out"].location != NSNotFound ||
	    [err rangeOfString:@"No route"].location != NSNotFound)
		return [NSString stringWithFormat:@"%@ isn't answering.", name];
	if ([err rangeOfString:@"Permission denied"].location != NSNotFound)
		return @"The password wasn't accepted.";
	err = SVTrim(err);
	return [err length] ? err : [NSString stringWithFormat:
	    @"Couldn't reach %@.", name];
}

/* When Server started: a socket older than that was left from before. */
static NSDate *SVLaunched;

@implementation SVConnection

+ (void)initialize
{
	if (self == [SVConnection class] && SVLaunched == nil)
		SVLaunched = [[NSDate date] retain];
}

- (id)initWithName:(NSString *)n host:(NSString *)h local:(BOOL)l
{
	if ((self = [super init]) != nil) {
		name = [n copy];
		host = [h copy];
		local = l;
		state = SVStateUnknown;
	}
	return self;
}

- (void)dealloc
{
	[name release];
	[host release];
	[problem release];
	[status release];
	[super dealloc];
}

- (NSString *)name { return name; }
- (NSString *)host { return host; }
- (BOOL)isLocal { return local; }
- (SVState)state { return state; }
- (NSString *)problem { return problem; }
- (NSDictionary *)status { return status; }
- (void)setStatus:(NSDictionary *)s { ASSIGN(status, s); }

- (void)setProblem:(NSString *)p
{
	ASSIGN(problem, p);
}

- (NSString *)keyPath
{
	NSString *safe = [[name componentsSeparatedByCharactersInSet:
	    [[NSCharacterSet alphanumericCharacterSet] invertedSet]]
	    componentsJoinedByString:@"-"];
	return [[SVSupportDirectory() stringByAppendingPathComponent:@"keys"]
	    stringByAppendingPathComponent:safe];
}

- (NSMutableArray *)baseArguments
{
	NSString *dir = SVSupportDirectory();

	/* Commands only ever use a shared connection (ensureMaster makes it);
	 * one that became the master itself would keep our pipe to it open
	 * for ControlPersist's 10 minutes, and Server would wait that long. */
	return [NSMutableArray arrayWithObjects:
	    @"-o", @"ControlMaster=no",
	    @"-o", [NSString stringWithFormat:@"ControlPath=%@/cm-%%C", dir],
	    @"-o", @"StrictHostKeyChecking=accept-new",
	    @"-o", [NSString stringWithFormat:@"UserKnownHostsFile=%@/known_hosts", dir],
	    @"-o", [NSString stringWithFormat:@"IdentityFile=%@", [self keyPath]],
	    @"-o", @"IdentitiesOnly=yes",
	    @"-o", @"ConnectTimeout=8",
	    @"-o", @"ServerAliveInterval=15",
	    @"-o", @"LogLevel=ERROR",
	    nil];
}

- (NSMutableArray *)sshArguments
{
	NSMutableArray *a = [self baseArguments];

	/* Server's key, then keyboard-interactive answered with an empty
	 * password by server-askpass: that's how a root with no password
	 * gets in (PAM accepts it). A root with a password fails here, and
	 * Server asks for it once. */
	[a addObjectsFromArray:[NSArray arrayWithObjects:
	    @"-o", @"PreferredAuthentications=publickey,keyboard-interactive",
	    @"-o", @"NumberOfPasswordPrompts=1",
	    [@"root@" stringByAppendingString:host], nil]];
	return a;
}

static int
SVRunQuiet(NSArray *args, NSDictionary *env)
{
	NSTask *t = [[NSTask new] autorelease];
	NSFileHandle *null = [NSFileHandle fileHandleWithNullDevice];
	int st = 255;

	[t setLaunchPath:@"/usr/bin/ssh"];
	[t setArguments:args];
	[t setEnvironment:env];
	[t setStandardInput:null];
	[t setStandardOutput:null];
	[t setStandardError:null];
	[t setCurrentDirectoryPath:@"/"];
	NS_DURING
		[t launch];
		[t waitUntilExit];
		st = [t terminationStatus];
	NS_HANDLER
	NS_ENDHANDLER
	return (st);
}

/* The shared connection's socket path, as ssh expands it (ssh -G). */
- (NSString *)controlPath:(NSDictionary *)env
{
	NSMutableArray *a = [self sshArguments];
	NSTask *t = [[NSTask new] autorelease];
	NSPipe *o = [NSPipe pipe];
	NSString *out = nil;
	NSEnumerator *e;
	NSString *l;

	[a insertObject:@"-G" atIndex:0];
	[t setLaunchPath:@"/usr/bin/ssh"];
	[t setArguments:a];
	[t setEnvironment:env];
	[t setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
	[t setStandardOutput:o];
	[t setStandardError:[NSFileHandle fileHandleWithNullDevice]];
	[t setCurrentDirectoryPath:@"/"];
	NS_DURING
		[t launch];
		out = [[[NSString alloc] initWithData:[[o fileHandleForReading]
		    readDataToEndOfFile] encoding:NSUTF8StringEncoding]
		    autorelease];
		[t waitUntilExit];
	NS_HANDLER
		out = nil;
	NS_ENDHANDLER
	e = [[out componentsSeparatedByString:@"\n"] objectEnumerator];
	while ((l = [e nextObject]) != nil)
		if ([l hasPrefix:@"controlpath /"])
			return [l substringFromIndex:12];
	return nil;
}

- (void)ensureMaster
{
	/* One at a time: commands run on several threads, and one mustn't
	 * clear the socket of a connection another has just made. */
	@synchronized (self) {
		[self ensureMasterLocked];
	}
}

- (void)ensureMasterLocked
{
	NSMutableDictionary *env = [NSMutableDictionary dictionaryWithDictionary:
	    [[NSProcessInfo processInfo] environment]];
	NSMutableArray *check = [self baseArguments];
	NSMutableArray *m = [self sshArguments];
	NSString *who = [m lastObject];
	NSString *sock;
	NSDictionary *at;

	[env addEntriesFromDictionary:[self sshEnvironment]];
	[check addObjectsFromArray:[NSArray arrayWithObjects:@"-O", @"check",
	    who, nil]];
	if (SVRunQuiet(check, env) == 0)
		return;
	/* No connection answers. A socket left from before Server started
	 * (the computer restarted, or Server was killed) would stop ssh making
	 * a new one ("already exists, disabling multiplexing"), and every
	 * command would then log in on its own: clear it. One made since is
	 * left alone: it may be a connection still starting up. */
	sock = [self controlPath:env];
	at = sock ? [[NSFileManager defaultManager] attributesOfItemAtPath:sock
	    error:NULL] : nil;
	if ([[at fileType] isEqual:NSFileTypeSocket] && SVLaunched != nil &&
	    [[at fileModificationDate] compare:SVLaunched] == NSOrderedAscending)
		[[NSFileManager defaultManager] removeItemAtPath:sock error:NULL];
	/* -f: ssh goes to the background once signed in; with no stdio of
	 * ours, nothing waits on it. A root with a password fails here, and
	 * commands then connect directly, as before. ssh keeps the first value
	 * of an option, so these go before baseArguments' ControlMaster=no. */
	[m removeLastObject];
	[m insertObjects:[NSArray arrayWithObjects:@"-o", @"ControlMaster=yes",
	    @"-o", @"ControlPersist=600", nil] atIndexes:[NSIndexSet
	    indexSetWithIndexesInRange:NSMakeRange(0, 4)]];
	[m addObjectsFromArray:[NSArray arrayWithObjects:@"-N", @"-f", who, nil]];
	(void)SVRunQuiet(m, env);
}

- (NSDictionary *)sshEnvironment
{
	NSString *askpass = [[NSBundle mainBundle] pathForResource:
	    @"server-askpass" ofType:nil];

	return [NSDictionary dictionaryWithObjectsAndKeys:
	    askpass ? askpass : @"/usr/bin/false", @"SSH_ASKPASS",
	    @"force", @"SSH_ASKPASS_REQUIRE",
	    @":0", @"DISPLAY",
	    @"", @"SERVER_ROOT_SECRET", nil];
}

/* Run ssh with args on a background thread; deliver to `done`. */
- (void)ssh:(NSArray *)args env:(NSDictionary *)env input:(NSData *)input
       done:(SVDone)done
{
	NSDictionary *job = [NSDictionary dictionaryWithObjectsAndKeys:
	    args, @"args", env ? env : [NSDictionary dictionary], @"env",
	    input ? input : [NSData data], @"input",
	    [[done copy] autorelease], @"done", nil];

	[NSThread detachNewThreadSelector:@selector(sshThread:) toTarget:self
	    withObject:job];
}

- (void)sshThread:(NSDictionary *)job
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	NSTask *t = [[NSTask new] autorelease];
	NSPipe *o = [NSPipe pipe], *e = [NSPipe pipe], *i = [NSPipe pipe];
	NSMutableDictionary *env = [NSMutableDictionary dictionaryWithDictionary:
	    [[NSProcessInfo processInfo] environment]];
	SVResult *r = [[SVResult new] autorelease];
	NSData *input = [job objectForKey:@"input"];

	[env addEntriesFromDictionary:[self sshEnvironment]];
	[env addEntriesFromDictionary:[job objectForKey:@"env"]];
	if ([[job objectForKey:@"env"] count] == 0)
		[self ensureMaster];
	[t setLaunchPath:@"/usr/bin/ssh"];
	[t setArguments:[job objectForKey:@"args"]];
	[t setEnvironment:env];
	[t setStandardOutput:o];
	[t setStandardError:e];
	[t setStandardInput:i];
	[t setCurrentDirectoryPath:@"/"];
	r->done = [[job objectForKey:@"done"] retain];
	NS_DURING
		[t launch];
		if ([input length])
			[[i fileHandleForWriting] writeData:input];
		[[i fileHandleForWriting] closeFile];
		if ([job objectForKey:@"progress"] != nil)
			r->out = [[self readProgress:[o fileHandleForReading]
			    to:[job objectForKey:@"progress"]] retain];
		else
			r->out = [[[o fileHandleForReading] readDataToEndOfFile]
			    retain];
		r->err = [[NSString alloc] initWithData:
		    [[e fileHandleForReading] readDataToEndOfFile]
		    encoding:NSUTF8StringEncoding];
		[t waitUntilExit];
		r->status = [t terminationStatus];
	NS_HANDLER
		r->out = [[NSData data] retain];
		r->err = [@"ssh couldn't be started" retain];
		r->status = 255;
	NS_ENDHANDLER
	[self performSelectorOnMainThread:@selector(deliver:) withObject:r
	    waitUntilDone:NO];
	[pool release];
}

- (void)deliver:(SVResult *)r
{
	id json = nil;
	NSString *error = nil;

	if (r->status == 255) {
		/* ssh itself failed, or the connection did. */
		error = SVSSHProblem(r->err ? r->err : @"", name);
	} else if ([r->out length]) {
		json = [NSJSONSerialization JSONObjectWithData:r->out options:0
		    error:NULL];
		if ([json isKindOfClass:[NSDictionary class]] &&
		    [json objectForKey:@"error"] != nil) {
			error = [json objectForKey:@"error"];
			if ([[json objectForKey:@"code"] isEqual:@"not-root"])
				error = @"serveradmin must run as root.";
		} else if (json == nil)
			error = @"The answer wasn't understood.";
	} else if (r->status == 127 || [r->err rangeOfString:@"not found"]
	    .location != NSNotFound)
		error = [NSString stringWithFormat:@"%@ has no serveradmin: it "
		    "isn't a NextBSD computer Server can manage.", name];
	else
		error = SVTrim(r->err);
	if (r->done != nil)
		r->done(json, error);
}

- (void)run:(NSArray *)args input:(NSData *)input done:(SVDone)done
{
	NSMutableArray *a = [self sshArguments];
	NSMutableArray *cmd = [NSMutableArray arrayWithObject:@"serveradmin"];
	NSEnumerator *en = [args objectEnumerator];
	NSString *s;

	while ((s = [en nextObject]) != nil)
		[cmd addObject:SVQuote(s)];
	[a addObject:[cmd componentsJoinedByString:@" "]];
	[self ssh:a env:nil input:input done:done];
}

- (void)run:(NSArray *)args done:(SVDone)done
{
	[self run:args input:nil done:done];
}

- (void)run:(NSArray *)args progress:(SVProgress)progress done:(SVDone)done
{
	NSMutableArray *a = [self sshArguments];
	NSMutableArray *cmd = [NSMutableArray arrayWithObjects:@"serveradmin",
	    @"--progress", nil];
	NSEnumerator *en = [args objectEnumerator];
	NSString *s;
	NSDictionary *job;

	while ((s = [en nextObject]) != nil)
		[cmd addObject:SVQuote(s)];
	[a addObject:[cmd componentsJoinedByString:@" "]];
	job = [NSDictionary dictionaryWithObjectsAndKeys:
	    a, @"args", [NSDictionary dictionary], @"env", [NSData data], @"input",
	    [[done copy] autorelease], @"done",
	    [[progress copy] autorelease], @"progress", nil];
	[NSThread detachNewThreadSelector:@selector(sshThread:) toTarget:self
	    withObject:job];
}

- (BOOL)supports:(NSString *)feature
{
	id f = [status objectForKey:@"features"];

	return ([f isKindOfClass:[NSArray class]] && [f containsObject:feature]);
}

- (void)deliverProgress:(NSArray *)a
{
	SVProgress p = [a objectAtIndex:0];

	p([a objectAtIndex:1]);
}

/* Read serveradmin's output as it comes: progress lines go to `p`, the
 * rest is the answer. */
- (NSData *)readProgress:(NSFileHandle *)h to:(SVProgress)p
{
	NSMutableData *answer = [NSMutableData data];
	NSMutableData *buf = [NSMutableData data];
	NSData *d;

	while ([(d = [h availableData]) length] > 0) {
		const char *b, *nl;
		NSUInteger off = 0;

		[buf appendData:d];
		b = [buf bytes];
		while ((nl = memchr(b + off, '\n', [buf length] - off)) != NULL) {
			NSUInteger len = (NSUInteger)(nl - (b + off));
			NSData *line = [NSData dataWithBytes:b + off length:len];

			if (len > 12 && memcmp(b + off, "{\"progress\":", 12) == 0) {
				id j = [NSJSONSerialization JSONObjectWithData:line
				    options:0 error:NULL];
				id pr = [j isKindOfClass:[NSDictionary class]] ?
				    [j objectForKey:@"progress"] : nil;
				if ([pr isKindOfClass:[NSDictionary class]])
					[self performSelectorOnMainThread:
					    @selector(deliverProgress:) withObject:
					    [NSArray arrayWithObjects:p, pr, nil]
					    waitUntilDone:NO];
			} else {
				[answer appendData:line];
				[answer appendBytes:"\n" length:1];
			}
			off += len + 1;
		}
		[buf replaceBytesInRange:NSMakeRange(0, off) withBytes:NULL
		    length:0];
	}
	[answer appendData:buf];
	return (answer);
}

/* After any sign-in: is it NextBSD, and a serveradmin we know? */
- (void)check:(void (^)(void))done
{
	[self run:[NSArray arrayWithObject:@"status"] done:^(id json, NSString *err) {
		if (err != nil) {
			if ([err rangeOfString:@"no serveradmin"].location != NSNotFound) {
				state = SVStateRefused;
				[self setProblem:[NSString stringWithFormat:@"%@ isn't a "
				    "NextBSD computer. Server only manages NextBSD.", name]];
			} else {
				state = SVStateFailed;
				[self setProblem:err];
			}
		} else if (![[json objectForKey:@"os"] isEqual:@"NextBSD"]) {
			state = SVStateRefused;
			[self setProblem:[NSString stringWithFormat:@"%@ isn't a "
			    "NextBSD computer. Server only manages NextBSD.", name]];
		} else if ([[json objectForKey:@"protocol"] intValue] > SV_PROTOCOL) {
			state = SVStateRefused;
			[self setProblem:[NSString stringWithFormat:@"%@ runs a newer "
			    "NextBSD. Update this computer to manage it.", name]];
		} else {
			state = SVStateConnected;
			[self setProblem:nil];
			[self setStatus:json];
		}
		done();
	}];
}

- (void)ensureKey:(void (^)(void))done
{
	NSString *k = [self keyPath];

	if ([[NSFileManager defaultManager] fileExistsAtPath:k]) {
		done();
		return;
	}
	[NSThread detachNewThreadSelector:@selector(keygenThread:) toTarget:self
	    withObject:[[done copy] autorelease]];
}

- (void)keygenThread:(id)done
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	NSTask *t = [[NSTask new] autorelease];
	NSString *me = [[NSProcessInfo processInfo] hostName];

	[t setLaunchPath:@"/usr/bin/ssh-keygen"];
	[t setCurrentDirectoryPath:@"/"];
	[t setArguments:[NSArray arrayWithObjects:@"-q", @"-t", @"ed25519",
	    @"-N", @"", @"-C", [NSString stringWithFormat:@"Server on %@",
	    [[me componentsSeparatedByString:@"."] objectAtIndex:0]],
	    @"-f", [self keyPath], nil]];
	[t setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
	NS_DURING
		[t launch];
		[t waitUntilExit];
	NS_HANDLER
	NS_ENDHANDLER
	[self performSelectorOnMainThread:@selector(callBlock:) withObject:done
	    waitUntilDone:NO];
	[pool release];
}

- (void)callBlock:(id)b
{
	((void (^)(void))b)();
}

- (void)connect:(void (^)(void))done
{
	void (^d)(void) = [[done copy] autorelease];

	state = SVStateConnecting;
	[self ensureKey:^{
		NSMutableArray *a = [self sshArguments];

		[a addObject:@"serveradmin status"];
		[self ssh:a env:nil input:nil done:^(id json, NSString *err) {
			if (err != nil && [err rangeOfString:@"password wasn't"].location
			    != NSNotFound) {
				state = SVStateNeedsPassword;
				[self setProblem:nil];
				d();
				return;
			}
			if (err != nil && [err rangeOfString:@"serveradmin"].location
			    == NSNotFound && [err rangeOfString:@"NextBSD"].location
			    == NSNotFound) {
				state = SVStateFailed;
				[self setProblem:err];
				d();
				return;
			}
			[self check:d];
		}];
	}];
}

- (void)connectWithPassword:(NSString *)password done:(void (^)(void))done
{
	void (^d)(void) = [[done copy] autorelease];
	NSMutableArray *a = [self baseArguments];
	NSString *askpass = [[NSBundle mainBundle] pathForResource:
	    @"server-askpass" ofType:nil];
	NSDictionary *env = [NSDictionary dictionaryWithObjectsAndKeys:
	    askpass ? askpass : @"/usr/bin/false", @"SSH_ASKPASS",
	    @"force", @"SSH_ASKPASS_REQUIRE",
	    @":0", @"DISPLAY",
	    password, @"SERVER_ROOT_SECRET", nil];
	NSString *pub = [NSString stringWithContentsOfFile:
	    [[self keyPath] stringByAppendingString:@".pub"]
	    encoding:NSUTF8StringEncoding error:NULL];

	state = SVStateConnecting;
	pub = SVTrim(pub ? pub : @"");
	[a addObjectsFromArray:[NSArray arrayWithObjects:
	    @"-o", @"PreferredAuthentications=keyboard-interactive,password",
	    @"-o", @"NumberOfPasswordPrompts=1",
	    [@"root@" stringByAppendingString:host],
	    [@"serveradmin pair --add-key " stringByAppendingString:SVQuote(pub)],
	    nil]];
	[self ssh:a env:env input:nil done:^(id json, NSString *err) {
		if (err != nil) {
			state = [err rangeOfString:@"password wasn't"].location !=
			    NSNotFound ? SVStateNeedsPassword : SVStateFailed;
			[self setProblem:err];
			d();
			return;
		}
		/* The key is there now: from here on, no password. */
		[self check:d];
	}];
}
@end

/* ---- send | receive -------------------------------------------------- */

@interface SVPipeJob : NSObject
{
@public
	SVConnection *from, *to;
	NSArray *sendArgs, *receiveArgs;
	SVDone done;
}
@end
@implementation SVPipeJob
@end

@interface SVPiper : NSObject
+ (void)run:(SVPipeJob *)j;
@end

@implementation SVPiper
+ (void)run:(SVPipeJob *)j
{
	NSAutoreleasePool *pool = [NSAutoreleasePool new];
	NSTask *a = [[NSTask new] autorelease], *b = [[NSTask new] autorelease];
	NSPipe *mid = [NSPipe pipe], *bout = [NSPipe pipe], *aerr = [NSPipe pipe],
	    *berr = [NSPipe pipe];
	NSMutableArray *aa = [j->from sshArguments], *ba = [j->to sshArguments];

	[j->from ensureMaster];
	[j->to ensureMaster];
	NSData *out;
	NSString *e1, *e2;
	SVResult *r = [[SVResult new] autorelease];

	{
		NSMutableArray *sq = [NSMutableArray arrayWithObject:@"serveradmin"];
		NSMutableArray *rq = [NSMutableArray arrayWithObject:@"serveradmin"];
		NSEnumerator *en = [j->sendArgs objectEnumerator];
		NSString *x;
		while ((x = [en nextObject]) != nil)
			[sq addObject:SVQuote(x)];
		en = [j->receiveArgs objectEnumerator];
		while ((x = [en nextObject]) != nil)
			[rq addObject:SVQuote(x)];
		[aa addObject:[sq componentsJoinedByString:@" "]];
		[ba addObject:[rq componentsJoinedByString:@" "]];
	}
	{
		NSMutableDictionary *env = [NSMutableDictionary dictionaryWithDictionary:
		    [[NSProcessInfo processInfo] environment]];
		[env addEntriesFromDictionary:[j->from sshEnvironment]];
		[a setEnvironment:env];
		[b setEnvironment:env];
	}
	[a setLaunchPath:@"/usr/bin/ssh"];
	[a setArguments:aa];
	[a setStandardOutput:mid];
	[a setStandardError:aerr];
	[a setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
	[b setLaunchPath:@"/usr/bin/ssh"];
	[b setArguments:ba];
	[b setStandardInput:mid];
	[b setStandardOutput:bout];
	[b setStandardError:berr];
	/* As sshThread does: never inherit a working folder the user can't
	 * read (NSTask then refuses to start). */
	[a setCurrentDirectoryPath:@"/"];
	[b setCurrentDirectoryPath:@"/"];
	r->done = [j->done retain];
	NS_DURING
		[a launch];
		[b launch];
		[[mid fileHandleForReading] closeFile];
		[[mid fileHandleForWriting] closeFile];
		out = [[bout fileHandleForReading] readDataToEndOfFile];
		e1 = [[[NSString alloc] initWithData:[[aerr fileHandleForReading]
		    readDataToEndOfFile] encoding:NSUTF8StringEncoding] autorelease];
		e2 = [[[NSString alloc] initWithData:[[berr fileHandleForReading]
		    readDataToEndOfFile] encoding:NSUTF8StringEncoding] autorelease];
		[a waitUntilExit];
		[b waitUntilExit];
		r->out = [out retain];
		r->err = [[NSString stringWithFormat:@"%@%@", e1, e2] retain];
		r->status = [b terminationStatus] ? [b terminationStatus] :
		    [a terminationStatus];
	NS_HANDLER
		r->out = [[NSData data] retain];
		r->err = [[NSString stringWithFormat:@"ssh couldn't be started (%@: %@)",
		    [localException name], [localException reason]] retain];
		r->status = 255;
	NS_ENDHANDLER
	[j->to performSelectorOnMainThread:@selector(deliver:) withObject:r
	    waitUntilDone:NO];
	[j release];
	[pool release];
}
@end

void
SVPipe(SVConnection *from, NSArray *sendArgs, SVConnection *to,
    NSArray *receiveArgs, SVDone done)
{
	SVPipeJob *j = [SVPipeJob new];

	j->from = from;
	j->to = to;
	j->sendArgs = [sendArgs retain];
	j->receiveArgs = [receiveArgs retain];
	j->done = [done copy];
	[NSThread detachNewThreadSelector:@selector(run:) toTarget:[SVPiper class]
	    withObject:j];
}
