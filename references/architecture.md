# Architecture Reference

## Why This Setup Avoids Claude Detection

### The Problem with Airport/Shared Proxies

| Factor | Airport (机场) | This Setup |
|--------|:---:|:---:|
| Exit IP | Datacenter (shared by hundreds) | Residential (dedicated per user) |
| IP range | Known AI blacklist | Clean ISP range |
| Detection | Easily identified as proxy | Looks like home broadband |
| Abuse history | Heavily flagged | None |

### Traffic Flow

```
User's Phone/Computer
    │
    ▼  (VLESS+REALITY or VLESS+WS, encrypted tunnel)
VPS (BandwagonHost, CN2 GIA line)
    │
    ├── CN/private domains → direct (no proxy, fast)
    │
    └── Everything else → IPRoyal HTTP proxy
                            │
                            ▼  (residential IP, clean ISP)
                        Claude / OpenAI / etc.
```

### What Claude Sees

```
Claude's server sees:
  Source IP:     89.40.82.148 (IPRoyal residential IP)
  ISP:           Residential ISP (not a datacenter)
  ASN:           Residential ASN (not cloud provider)
  Reverse DNS:   None (clean)
  Abuse history: Clean

Claude CANNOT see:
  VPS IP (95.169.8.174) — the VPS is a transparent relay
  Other users sharing the same VPS — they exit through different IPs
  The fact that Xray is involved — TLS looks like normal HTTPS
```

### Team Mode Isolation

Even with a shared VPS, each team member is isolated:

```
          ┌─────────────────────────────────────┐
          │        VPS (95.169.8.174)           │
          │                                     │
Member A ─┤ Port 10000 (WS)  →  IPRoyal Port A  ├─→ Residential IP A
Member B ─┤ Port 10001 (WS)  →  IPRoyal Port B  ├─→ Residential IP B
Member C ─┤ Port 10002 (WS)  →  IPRoyal Port C  ├─→ Residential IP C
          │                                     │
          └─────────────────────────────────────┘
```

Claude sees three different residential IPs from different ISPs. No correlation possible.

### What Could Still Go Wrong

1. **IPRoyal IP quality**: If IPRoyal reuses the IP across unrelated customers who abuse it. Solution: buy Dedicated Static Residential (not shared).
2. **Behavioral patterns**: If all team members use identical automation patterns (e.g., API calls at the same rate). Solution: use normal browser usage patterns.
3. **Registration clustering**: Registering multiple accounts within minutes from different IPs. Solution: stagger registrations.

## Speed Expectations

| Metric | Direct (VPS) | Via IPRoyal |
|--------|:---:|:---:|
| Claude latency | ~30ms | ~280ms |
| Throughput | ~150 MB/s | ~6 MB/s |
| YouTube 4K | ✅ | ✅ (>20Mbps needed, 6MB/s=48Mbps) |
| Claude API | ✅ instant | ✅ 280ms |

The VPS (CN2 GIA) is already optimal. IPRoyal is the bottleneck — this is inherent to residential proxies.
