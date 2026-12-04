/*
 * Copyright (C) 2026 Joseph Maloney <pkgdemonteam@gmail.com>
 * SPDX-License-Identifier: BSD-2-Clause
 *
 * SVConnection: one NextBSD computer, reached as root over SSH with the
 * system's OpenSSH client (this computer too, as root@localhost). Every
 * request is `serveradmin <args>` on the far side; answers are JSON.
 *
 * Sign-in (E42 plan, "Finding and connecting"), tried in order:
 *   1. Server's own key (~/Library/Server/keys/<name>), then "none" for a
 *      root with no password: nothing is asked;
 *   2. otherwise root's password, once, through SSH_ASKPASS; Server then
 *      adds its key (serveradmin pair --add-key), so it's never asked
 *      again.
 * Host keys are accepted quietly the first time (accept-new) and a
 * changed one stops everything. One ControlMaster connection per
 * computer carries all requests.
 */

#import <Foundation/Foundation.h>

typedef enum {
	SVStateUnknown,		/* not tried yet */
	SVStateConnecting,
	SVStateNeedsPassword,	/* root has a password, Server's key isn't there */
	SVStateConnected,
	SVStateRefused,		/* not NextBSD, or too new */
	SVStateFailed		/* unreachable, host key changed, ... */
} SVState;

typedef void (^SVDone)(id json, NSString *error);
/* One {"progress":{...}} line from serveradmin --progress. */
typedef void (^SVProgress)(NSDictionary *progress);

@interface SVConnection : NSObject
{
	NSString *name;		/* "nb-server", or the local host name */
	NSString *host;		/* "nb-server.local" or "localhost" */
	BOOL local;
	SVState state;
	NSString *problem;	/* why Refused or Failed, in plain words */
	NSDictionary *status;	/* the last serveradmin status */
}
- (id)initWithName:(NSString *)n host:(NSString *)h local:(BOOL)l;
- (NSString *)name;
- (NSString *)host;
- (BOOL)isLocal;
- (SVState)state;
- (NSString *)problem;
- (NSDictionary *)status;
- (void)setStatus:(NSDictionary *)s;

/* Connect without asking; then state is Connected, NeedsPassword, Refused
 * or Failed. */
- (void)connect:(void (^)(void))done;
/* Connect with root's password, then add Server's key. */
- (void)connectWithPassword:(NSString *)password done:(void (^)(void))done;

/* serveradmin <args> on the far side. */
- (void)run:(NSArray *)args done:(SVDone)done;
/* The same, with `input` on its standard input (users password). */
- (void)run:(NSArray *)args input:(NSData *)input done:(SVDone)done;
/* serveradmin <args> --progress: `progress` gets each progress line on
 * the main thread as it arrives (nextbsd-userland#711). */
- (void)run:(NSArray *)args progress:(SVProgress)progress done:(SVDone)done;
/* Does its serveradmin offer this feature (status "features")? */
- (BOOL)supports:(NSString *)feature;

/* The ssh argument vector for this computer (for Terminal and pipes),
 * ending with root@host; append the remote command. */
- (NSMutableArray *)sshArguments;
/* Make sure a shared connection (ssh control master) to this computer is
 * running, started on its own with no stdio, so no command's output pipe is
 * held open by it. Call off the main thread, before running ssh. */
- (void)ensureMaster;
- (NSDictionary *)sshEnvironment;
@end

/* Pipe `serveradmin jail send` on one computer into `serveradmin jail
 * receive` on another. */
void SVPipe(SVConnection *from, NSArray *sendArgs, SVConnection *to,
    NSArray *receiveArgs, SVDone done);

/* ~/Library/Server, made if needed. */
NSString *SVSupportDirectory(void);
