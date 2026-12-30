# Server

Server manages this NextBSD computer and every other NextBSD computer on
your network, from one window. It's for people who have never used a
shell: nothing to configure, and nothing to type except, at most, root's
password once per computer.

It's E42 ([nextbsd/nextbsd#654](https://github.com/nextbsd/nextbsd/issues/654));
the plan is on the nextbsd-userland wiki,
[E42 Server.app — plan](https://github.com/nextbsd/nextbsd-userland/wiki/E42-Server-App-Plan),
and the decisions are recorded on the epic.

## How it works

- **The sidebar** is This computer, then every NextBSD computer Bonjour
  finds (`_nextbsd-admin._tcp`, advertised by nextbsd-userland's
  `sshd-mdns-register` while Remote Login is on). Nothing is ever added
  by hand. A computer opened once stays listed while it's away.
- **Every request** is `serveradmin <subcommand>` (nextbsd-userland,
  `serveradmin(8)`) run as **root over SSH**, this computer included
  (`root@localhost`), with the system's OpenSSH client and one
  `ControlMaster` connection per computer. `serveradmin` answers in JSON
  and does the work with NextBSD's own tools. Server never runs a
  privileged command itself.
- **Signing in**: Server's own key (`~/Library/Server/keys/<name>`), then
  keyboard-interactive answered with an empty password (a root with no
  password gets in). A root with a password is asked for it once,
  through `Resources/server-askpass`; Server then runs
  `serveradmin pair --add-key` so it's never asked again. Host keys are
  accepted the first time and a changed one stops the connection.
- **NextBSD only**: Server checks `serveradmin status` (`os`, `protocol`)
  and refuses anything else.

## Sections

| Section | What it does |
|---|---|
| Overview | Processor, memory, the main pool, accounts, jails |
| Users | Share this computer's accounts or use another's; accounts, administrators, passwords; per-person space limits (ZFS quota) |
| Updates | Update.app's flow (check, download, install, restart) and Installed Versions (boot environments) |
| Storage | Pools and their disks; Check for Errors (scrub); New Pool, Add Disks |
| Jails | One FreeBSD base system per computer (pkgbase); thin jails with a name only; Start, Stop, Restart, Console, Security, Move or Clone, Delete |
| Network Boot | Start other computers with NextBSD's live ISO over the wired network, for amd64 and arm64: Turn On, Turn Off, Update |
| Logs | Crash dumps over the network (netdump), who's connected, recent events |

The Help book is `Resources/Server.help`.

## Building

```sh
. /System/Library/Makefiles/GNUstep.sh
gmake
```

nextbsd/nextbsd-desktop builds and ships it like the other desktop apps.
It needs `serveradmin` and `sshd-mdns-register` from nextbsd-userland on
the computers it manages.

## Licence

BSD 2-Clause, see [LICENSE](LICENSE). The rack cube icon is NextBSD's.
