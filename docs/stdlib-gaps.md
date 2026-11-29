# Stdlib gaps the harness needs

Each row is something briev-agent needs that Briev's stdlib does not yet
provide. The rule: **fix it upstream**, never carry a private copy. Work lands
in a Briev worktree, is upstreamed, and reaches the harness through the pin in
`toolchain.toml`.

Status legend: ☐ not started · ◐ in progress · ☑ upstreamed

| # | Need | Proposed stdlib path | Status | Notes |
|---|---|---|---|---|
| 1 | CSPRNG | `std/os/rand.bv` (extend) | ☐ | `getrandom(2)` syscall 318; `std/os/rand.bv` is currently deterministic splitmix64 only. |
| 2 | SHA-256 | `std/crypto/sha256.bv` | ☐ | Only SHA-1 exists today (`std/net/sha1.bv`). |
| 3 | HMAC | `std/crypto/hmac.bv` | ☐ | |
| 4 | HKDF | `std/crypto/hkdf.bv` | ☐ | TLS 1.3 key schedule. |
| 5 | AES-GCM | `std/crypto/aes_gcm.bv` | ☐ | AES-128/256 + GHASH. |
| 6 | X25519 | `std/crypto/x25519.bv` | ☐ | RFC 7748. |
| 7 | Ed25519 | `std/crypto/ed25519.bv` | ☐ | Certificate signature verification (phase 3, later). |
| 8 | DNS resolver | `std/net/dns.bv` | ☐ | `/etc/resolv.conf` + UDP A-record query. |
| 9 | TCP client helper | `std/net/socket.bv` (exists) | ☑ | `sock_connect` already present. |
| 10 | HTTP client | `std/net/http_client.bv` | ☐ | Server exists; client does not. Chunked + Content-Length. |
| 11 | TLS 1.3 client | `std/net/tls.bv` | ☐ | The large one. |
| 12 | ASN.1 / X.509 | `std/crypto/asn1.bv`, `std/crypto/x509.bv` | ☐ | DER parse, chain verification. |

When a gap is closed upstream, replace its row status and record the upstream
commit here.
