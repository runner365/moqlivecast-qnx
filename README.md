# moqlivecast on QNX 8.0

A **QNX 8.0 port of [moqlivecast](https://github.com/runner365/moqlivecast)** — a
from-scratch C implementation of QUIC / HTTP/3 / WebTransport carrying MoQ
Transport (`draft-ietf-moq-transport-22`) — plus a C ABI for camera SDKs and a
measurement harness that reports what the transport actually does under loss.

> **Upstream relationship.** `moqlivecast` is an open-source project maintained by
> the same author, public since September 2026 (MIT, ~40 stars). This repository
> is **not a fork**: it references the upstream by URL at a pinned commit
> ([`scripts/bootstrap.sh`](scripts/bootstrap.sh)) and contains the port, the C
> ABI, the fixes contributed back upstream, and the evidence.
> See [`docs/02-porting-notes.md` §8](docs/02-porting-notes.md) for every change.

---

## What works today

Verified on a QNX 8.0 x86_64 target running in QEMU:

| | status |
|---|---|
| full `moqlivecast` server on QNX (`[wt-server] listening on 0.0.0.0:4433`) | ✅ |
| publish from QNX over the public internet to a remote server | ✅ |
| C ABI for camera SDKs (`moq_source_*`) + reference FLV feeder | ✅ |
| per-frame latency measurement with a ±1 ms clock reference | ✅ |
| loss sweep with `tc` scoped to one flow (SSH stays usable) | ✅ |

Not done yet, and not claimed: `SCHED_FIFO`/APS integration for the media threads
(`port/qnx/` is a skeleton), a real camera SDK on QNX hardware, and the
prioritised control-stream experiment.

---

## Measured results

Publisher in Hong Kong (QNX in QEMU) → server in Beijing, public internet,
measured capacity **0.5–1 Mbps**. Loss injected with `tc` on both endpoints,
scoped to UDP 4433 only. Full data: [`docs/05-results.md`](docs/05-results.md).

### Uplink loss, 380 kbps stream

| loss | outcome | wire rate required |
|---|---|---|
| 0 % | plays | 380 kbps |
| 10 % | plays | 422 kbps |
| 15 % | plays (repeated) | 447 kbps |
| **20 %** | **plays, 3/3 runs** | 475 kbps |
| 25 % | 2/3 runs play, one freezes | 507 kbps |

### Bidirectional loss

| loss | 380 kbps | 300 kbps |
|---|---|---|
| 10 % | plays | — |
| 15 % | plays | — |
| **20 %** | **freezes twice** | **plays through** |

The last row is the point: same loss, same path, same hour — only the bitrate
changed. The boundary is not a loss rate:

```
wire rate = bitrate / (1 − loss)      must stay under the path capacity
```

380 kbps at 20 % loss needs 475 kbps; 300 kbps needs 375 kbps. On a ~500 kbps
floor the first freezes and the second plays. A loss-rate claim without a bitrate
and a capacity is not a measurement.

---

## Repository layout

| Path | What it is |
|---|---|
| `cmake/toolchain-qnx800-*.cmake` | CMake toolchain files for `qcc` (x86_64 / aarch64) |
| `scripts/` | bootstrap, build, QEMU, deploy, loss injection, analysis |
| `tools/qnx/clock_probe.c` | ±1 ms clock-offset probe (NTP-style over HTTP, no dependencies) |
| `port/qnx/` | QNX platform layer (priorities, affinity, monotonic clock) — skeleton |
| `upstream-contrib/media_source/` | the C ABI and its reference feeder, as merged upstream |
| `ports/yaml-cpp/` | `qnx-ports` recipe contributed to the QNX ecosystem |
| `patches/` | record of the source-level changes merged upstream |
| `docs/01-why-qnx.md` | why QNX, and why MoQ rather than RTSP/WebRTC/AVTP |
| `docs/02-porting-notes.md` | every change required, and the upstream contributions |
| `docs/03-build-guide.md` | cross-compilation, step by step |
| `docs/04-test-plan.md` | measurement method: topology, clock discipline, metrics |
| `docs/05-results.md` | the measurements, with predictions and caveats |

---

## Quick start

QNX SDP 8.0 is **Linux-host only** (free non-commercial licence).

```bash
export QNX_SDP=/opt/qnx800        # the directory containing qnxsdp-env.sh

./scripts/env.sh                  # source the QNX environment
./scripts/bootstrap.sh            # fetch upstream at the pinned commit
./scripts/build.sh x86_64         # -> build-qnx-x86_64/bin/
```

Run it in QEMU:

```bash
./scripts/qemu-image.sh           # build the QNX image (~5-10 min, ~5 GB)
./scripts/qemu-run.sh             # boot headless; forwards 4433/udp and 4433/tcp
```

Deploy into the VM — the generated image has no working sshd (`/usr` is
read-only), so files are fetched over HTTP from the host at `10.0.2.2`:

```bash
cd ~/share && python3 -m http.server 8000 &
# in the QNX console:
curl -o /data/moq/moqlivecast http://10.0.2.2:8000/moqlivecast
```

Details: [`docs/03-build-guide.md`](docs/03-build-guide.md).

---

## Measuring

```bash
# 1. clock reference on one host
python3 scripts/time_probe_server.py 9001

# 2. align the target's clock (±1 ms), then verify
./clock_probe --sync 10.0.2.2 9001 5
./clock_probe 10.0.2.2 9001 9

# 3. degrade one flow only, so SSH keeps working
sudo ./scripts/netem-target.sh apply 20 any 4433 eth0

# 4. publish with per-frame logging
MOQ_CLIENT_DEBUG=1 ./flv2moqtransport_client ./test360_300k.flv <host> 4433 live demo --only-video

# 5. pair the logs and report
python3 scripts/analyze_stream_debug.py client.log server.log --offset-ms <measured>
```

The method, including why the clock offset is measured twice per run, is in
[`docs/04-test-plan.md`](docs/04-test-plan.md).

---

## Upstream contributions

Thirteen changes landed upstream during this port — see
[`docs/02-porting-notes.md` §8](docs/02-porting-notes.md). The two that mattered
in the field:

| commit | what |
|---|---|
| `2f207eaa` | a video-only source (what a camera sends) could not publish at all |
| `8b5ac56f` | retransmissions bypassed cwnd/pacing, so a lossy second became a storm that could close the session |

## License

MIT, matching upstream.
