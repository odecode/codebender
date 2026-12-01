# TLS relay

**Decision D7 (2026-11-30):** Codebender does **not** handroll TLS 1.3. A local
TLS relay terminates TLS; the harness speaks plain HTTP/1.1 to loopback.

## Why

TLS 1.3 done by hand is the one subsystem where a subtle error is silent until it
is catastrophic (nonce reuse, a mis-fed transcript hash, an unchecked tag), and it
drags in SHA-256, HMAC, HKDF, AES-GCM, X25519, and X.509/ASN.1. Outsourcing it:

- removes the highest-risk work in the project, and its entire crypto dependency;
- puts certificate validation in a mature stack (OpenSSL) instead of ours;
- keeps what is safe and useful in Briev: the HTTP/1.1 client and the SSE parser,
  including **incremental token streaming**.

The cost is one external runtime dependency. That is the only one.

## Shape

```
  Briev harness ──plain HTTP/1.1──▶ 127.0.0.1:8443
                                       │  (relay: stunnel / socat)
                                       ▼
                              TLS 1.3 ──▶ provider:443
```

## Setup — stunnel

Install once: `sudo apt-get install stunnel4`.

`~/.config/codebender/relay.conf`:

```
foreground = yes

[openrouter]
client  = yes
accept  = 127.0.0.1:8443
connect = openrouter.ai:443
sni     = openrouter.ai
```

Run: `stunnel ~/.config/codebender/relay.conf`

One relay stanza per provider host; use a distinct `accept` port each. The
harness's base URL becomes `http://127.0.0.1:8443` in place of
`https://openrouter.ai`.

## Setup — socat (no install beyond socat)

```
socat TCP-LISTEN:8443,fork,reuseaddr OPENSSL:openrouter.ai:443,verify=1,snihost=openrouter.ai
```

## Local models

A local server (llama.cpp, VITRIUL, any OpenAI-compatible endpoint on localhost)
is already plain HTTP. It needs **no relay** — point the harness straight at it.

## Lifecycle (D9)

A **wrapper script** starts and supervises the relay — not the harness. The
harness must not manage a security component; it only connects to the port and
fails clearly when the port is closed.

The script (`scripts/relay.sh`, once written) should:

- start the relay for the configured provider host(s), and be idempotent;
- refuse to start if the port is already taken by something else;
- log to a file so failures are diagnosable;
- be usable as a systemd user unit later, if we want it always-on.

## Trust and verification

- Certificate validation is the relay's job (`verify=1` for socat; for stunnel
  `verifyChain = yes` plus a CA store and `checkHost`). **`verifyChain` defaults
  to `no`** — without it stunnel forwards the connection unverified and warns
  `needs authentication to prevent MITM attacks`. We do not build a trust store;
  we point stunnel at the system CA bundle. See `scripts/relay.conf.example`.
- The relay is a **transparent TCP/TLS pipe**: it does not rewrite HTTP headers.
  Cloudflare-fronted providers (OpenRouter, OpenAI, …) reject the request when
  the `Host` header is the loopback address — observed as **421 Misdirected
  Request** today, **403** in earlier notes; either way the harness must send the provider's
  own `Host` (e.g. `Host: openrouter.ai`) while connecting to the loopback port.
- The relay is a **development and single-user** convenience, not a security
  boundary for untrusted input. It listens on loopback only.
- Smoke test: `curl -s http://127.0.0.1:8443/v1/models -H "Authorization: Bearer $KEY"`
  should return the provider's model list. Send the provider's `Host` too; note
  OpenRouter's base is `/api/v1`, not `/v1`.

## Briev smoke test

`tests/tier1/relay_smoke.bv` checks the client half of the diagram. It is
**gated** so the default `scripts/test.sh` stays offline: the default run
asserts only the relay-down path — a GET to a reserved, closed loopback port —
and pins the result in `relay_smoke.golden`
(`relay_down err=true msg=[connect_failed]`). The live path is enabled with
`CODEBENDER_RELAY_SMOKE=1` and needs the relay up. `CODEBENDER_OPENROUTER_KEY`
adds an `Authorization: Bearer` header when set; OpenRouter's `/api/v1/models`
is public, so the relay path can be proven without a key.

```
scripts/relay.sh start
brievc build tests/tier1/relay_smoke.bv \
    --stdlib-path "$BRIEV_STDLIB_PATH" --out /tmp/relay-smoke
CODEBENDER_RELAY_SMOKE=1 /tmp/relay-smoke/relay_smoke
scripts/relay.sh stop
```

2026-12-01 (#5): through the relay the client reported
`relay_up ok=true status=200 bytes=917167 json=true`; `curl` returned 200 with
the same 917167-byte model list.

## Limits

- The relay must be running; the harness should fail with a clear message when
  the port is closed.
- One stanza per host. A provider that redirects across hosts (CDN) needs a
  matching stanza.
- If we ever want to remove the dependency, the fallbacks are: shell out to
  `curl` for the TLS hop, or revisit a native client. Neither is planned.
