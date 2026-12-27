# Zapret2 (`nfqws2`) Quick Reference — `bol-van/zapret2`

> Compact offline cheatsheet embedded in `netbypass-mcp v0.3.0`. Always cross-check exact flags against the live `nfqws2 --help` and installed `zapret2/lua/*.lua` list returned by `nb_dpi_docs`.

## Core CLI Pipeline
- `--filter-tcp=80,443` / `--filter-udp=443,50000-50099` — restrict rule block to target ports.
- `--new` — start a new independent strategy block (each block can have its own filters, hostlists, and `--lua-desync`).
- `--payload=<type>` — match detected protocol payload (`tls_client_hello`, `http_req`, `quic_initial`, `discord_ip_discovery`, `stun`, etc.).
- `--hostlist=<file>` / `--hostlist-exclude=<file>` — apply only to matching domains or exclude safe domains.
- `--ipset=<file>` / `--ipset-exclude=<file>` — restrict/exclude IP ranges.
- `--out-range=<expr>` — limit processing to first N outgoing packets/bytes (e.g. `-d10`).
- `--blob=<name>:@bin/<file>` — load fake packet payload binary (e.g. `tls_google`, `quic_google`).
- `--lua-desync=<func>[:arg=val[:arg2=val2]]` — chainable packet desynchronization function from `zapret2/lua/`.

## Common `lua-desync` Strategies
- **`fake`** — inject fake packet before real payload. Key args: `blob=<name>`, `repeats=<N>`, `ip_ttl=<N>`, `ip_autottl=<delta,min-max>`, `tcp_md5`, `tcp_seq=<offset>`, `tcp_ack=<offset>`, `tcp_ts=<offset>`.
- **`multisplit`** — split payload at one or more positions (`pos=1,midsld`, `pos=2,sniext+1`, `seqovl=<N>`, `seqovl_pattern=<blob>`).
- **`multidisorder`** — send split segments in reverse order (`pos=1,midsld`, `pos=sniext+1`).
- **`fakedsplit`** — combine fake segments with split of the real payload (`pattern=<blob>`, `pos=<pos>`, `tcp_ts=<offset>`, `tcp_seq=<offset>`).
- **`fakeddisorder`** — fake segments + out-of-order real segments.
- **`syndata`** — attach payload/fake to TCP SYN when supported.
- **`hostfakesplit`** — split HTTP/TLS around host/SNI with decoy host.
- **`pass`** — explicitly skip desync for matching traffic.

## Fooling Techniques (making DPI see fake while server drops it)
- **`tcp_md5`** — adds invalid TCP MD5 option (ignored by some middleboxes, dropped by many Linux servers).
- **`tcp_seq=-10000` / `tcp_ack=-66000`** — shift sequence/ack numbers out of server window (`badseq`).
- **`tcp_ts=-1000`** — decrement TCP timestamp (PAWS drop at server, accepted by DPI).
- **`ip_ttl=N` / `ip_autottl=-2,3-20`** — expire fake packet after DPI hop but before destination server.
- **`repeats=4..11`** — repeat fake packet (useful against stateless UDP/QUIC or packet loss).

## Failure Code → Suggested Adjustment
| Benchmark Code | Likely Cause | Candidate Adjustments |
| :--- | :--- | :--- |
| **`WHITELIST`** (from `ISP_RAW`) | ISP L3/L4 allowlist active | **Do NOT tune `nfqws2`.** Route via proxy/bridge or Wi-Fi. |
| **`RST`** | DPI sends TCP RST immediately after ClientHello | Try `fake` with different fooling (`tcp_ts=-1000` ↔ `tcp_md5` ↔ `ip_autottl`), add `multisplit:pos=1,midsld` or `multidisorder:pos=sniext+1`. |
| **`TLS`** | Handshake hang / corrupted response / server accepted fake | Fooling did NOT drop fake at server! Switch `ip_ttl` lower, try `tcp_seq=-10000` or `tcp_ts=-1000` instead of `tcp_md5`. |
| **`TMO`** | Silent packet drop / 16 KB TSPU cap / QUIC drop | Try `seqovl` + `multisplit`, different `blob` (`tls_google`/`tls4`/`tls7`), higher `repeats`, or block QUIC (`quic-block=1`) so apps fall back to TCP/443. |
| **`DNS`** | Poisoned or blocked DNS resolution | Verify DoH (`nb_dns_get`) and `MH_DNS_GUARD` (`nb_leak_audit`) before changing DPI preset. |
| **`SZ<bytes>`** (small/truncated) | 16 KB throttling or mid-stream DPI reset | Test `multidisorder` + `seqovl` or route heavy target through `Mihomo` proxy group. |
| **`HTTP403` / `HTTP451`** | Geo-block or server-side IP block (not DPI) | DPI bypass cannot fix server blocks — route domain via proxy group instead. |

## Safety Rules for Synthesis
1. Always save synthesized strategies as `custom_presets/ai_<name>.txt`.
2. Always run `nb_dpi_save_preset(op="validate")` (`nfqws2 --dry-run`) before saving.
3. Always test in isolated `BYPASS` mode (`NFQUEUE 201`, `uid 9998`) — never stop `mihomo` or overwrite active presets automatically.
