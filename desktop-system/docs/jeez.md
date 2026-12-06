# JEEZ on Merlin

Merlin imports JEEZ's system modules with `services.jeez.enable = false`
and `services.jeez-proxy.enable = false`. Both its system and home
manager derivations are unchanged with those defaults.

The standby is a system unit under its own static `jeez` account, not a
user unit. Unlike the personal UI and desktop daemons, it authenticates
other system services by SO_PEERCRED and uses a database role limited to
consume, file and freeze. Sharing the desktop account would collapse
that boundary. Merlin's tailnet serving and SSH infrastructure are also
system services.

## Before enabling

1. The input is the r2 server with its Postgres store (G1b head 7535258)
   plus the units lane's certificate-pinning commit, bac8665. Enable only
   after the Knight's read of G1b passes.
2. Have the executor install `/var/lib/jeez-pg/pgpass`, root-owned, mode
   0400, without printing its contents. The database lane owns that
   handoff, Spain's `jeez_merlin` role and the `jeez_standby` role it
   inherits. Nothing here creates a password or a database replica.
3. The connection uses Spain's tailnet address with the server's
   certificate pinned and channel-bound SCRAM: `rootCert` adds
   `sslrootcert=<credential dir>/root.crt sslmode=verify-full`, and the
   DSN carries `channel_binding=require`. The executor copies Spain's
   `/var/lib/postgresql/jeez-tls/server.crt` (SAN IP 100.103.40.20) to
   `/var/lib/jeez-pg/root.crt` after Spain's deploy. There is no password
   in Nix; passfile and certificate reach the unit by LoadCredential.
4. `services.jeez.owners = [ "user:admin" ]` is confirmed by the
   database lane (the lldap account `admin`). Only `jeez-admin` tokens
   can freeze this front.
5. Supply `services.jeez.listeners.decide.uids` for local services
   needing decide and request filing: numeric UIDs, account names, or
   both (`users` is an alias). Until then that socket is closed.
6. Flip `services.jeez.enable`. It sets `standby: true` and serves only
   decide, requests and freeze. The only tailnet listener is
   `https://merlin.tail34d120.ts.net:9119`, OIDC-only, freeze-only. The
   database role independently forbids policy, grant and approval writes.
7. `jeez-cert.service` mints the node's tailnet certificate into
   `/var/lib/jeez-cert/`, with daily renewal. JEEZ starts after it; the
   unit receives the certificate and key by LoadCredential. A renewal
   queues a nonblocking restart of JEEZ. No key enters the Nix store.

There is no relay on Merlin, no admin write API, no local database, no
replica and no copied grant journal. Both nodes run against Spain's one
store. If Spain's database is unreachable, decides fail closed.

## Forward proxy

The `services.jeez-proxy` options come from JEEZ's module, disabled by
default. Enabling requires the sandbox lane's per-sandbox interface,
address, source and SPIFFE ID. `hosts = { }` is CONNECT-only and needs no
proxy CA, SVID or JEEZ front. Listed-host interception additionally needs
the sandbox-only CA, workload socket and JEEZ front; the listed host's
field is `api` after the G2 contract update. No proxy configuration or
sandbox environment variable is changed in this packet.

## Restarts and rollback

Installing this disabled packet restarts nothing. Enabling JEEZ adds
`jeez.service`, `jeez-cert.service` and its timer. It changes no home
manager service and restarts no personal daemon. It does not change
Authelia or PostgreSQL on this host.

Immediate fail-closed rollback, for the executor:

```sh
sudo systemctl stop jeez.service jeez-proxy.service
```

Disable the corresponding options in the next configuration to keep
them stopped. No production state is deleted. Certificate files and the
passfile may remain in place.
