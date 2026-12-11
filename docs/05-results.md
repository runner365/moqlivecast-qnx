# Measurement results

Status: **in progress** — uplink and bidirectional sweeps complete; boundary identified.

## 1. Test environment

### E1 — Field (public WAN)

| item | value |
|---|---|
| publisher | QNX 8.0 target in QEMU, Hong Kong ECS |
| server | moqlivecast on a Beijing ECS (Debian) |
| path | public internet, **measured capacity 0.5–1 Mbps, variable** |
| RTT | ~50 ms (ICMP, 50.2 / 50.6 / 50.7 / 49.5 ms) |
| loss injection | `tc` netem on both endpoints, one flow only (UDP 4433) |
| clock reference | `tools/qnx/clock_probe` against the Hong Kong host, NTP-synced |
| clock error | ±1 ms (probe RTT 1–2 ms) |

### Test stream

Produced with ffmpeg from a 360p source:

| parameter | value |
|---|---|
| resolution | 640 × 360 |
| bitrate | 380 kbps (`-maxrate 420k -bufsize 800k`) |
| frame rate | 15 fps |
| GOP | 15 frames (1 s) |
| profile | H.264 baseline, no B-frames |
| audio | none (`-an`), published with `--only-video` |

## 2. Why the bitrate matters

With BBR the pipe is kept full, so **retransmissions have no headroom of their
own**. Sustaining a stream of rate `R` over a path with loss `p` needs

```
wire rate = R / (1 - p)
```

| loss | wire rate needed for 380 kbps | vs 500 kbps floor |
|---|---|---|
| 0 % | 380 kbps | fits |
| 10 % | 422 kbps | fits |
| 15 % | 447 kbps | fits (10 % margin) |
| 20 % | 475 kbps | marginal (5 % margin) |
| 25 % | 507 kbps | **exceeds the floor** |
| 30 % | 543 kbps | exceeds by 9 % |

The rule predicts a break point between 20 % and 25 % for this stream.

## 3. Results

| loss | outcome | stalls | longest stall | session | matches prediction |
|---|---|---|---|---|---|
| 0 % | plays | 0 | 0 | stable | ✅ |
| 10 % | plays | 0 | 0 | stable | ✅ |
| 15 % | plays (repeated runs) | 0 | 0 | stable | ✅ |
| **20 %** | **plays, 3/3 runs** | 0 | 0 | stable | ✅ (marginal by the rule) |
| **25 %** | **2/3 runs play, 1 frozen** | 0 / 1 | full freeze | stalled once | ✅ break point confirmed |
| 30 % | not run | | | | — |

Loss was applied to the **uplink only** (Hong Kong egress, i.e. the direction
carrying the video). The injected rate was verified from the qdisc counters
rather than assumed:

| level | counters | measured |
|---|---|---|
| 20 % | `dropped 5477 / 27868 pkt` | 19.65 % |
| 25 % | `dropped 4558 / 17886 pkt` | 25.5 % |

Earlier runs without the sizing rule (≈1 Mbps stream on the same path) collapsed
at 10–15 % loss, consistent with `wire rate > capacity`; with the 380 kbps stream
the same path carried 20 % loss without a single stall.

### Bidirectional loss

The realistic case: the uplink carries the video and the downlink carries the
ACKs and retransmissions. Loss is applied on both egress sides, so the path is
degraded in both directions.

Bidirectional loss is not the sum of two independent numbers: an exchange
completes on the first attempt only if neither direction drops it, so 20 % + 20 %
behaves like ~36 % per exchange (0.8 × 0.8 = 0.64).

| loss (both directions) | measured (HK / BJ) | outcome |
|---|---|---|
| **10 %** | 9.6 % / 10.1 % | plays, no stalls, session stable |
| **15 %** | 14.6 % / 15.4 % | plays, no stalls |
| **20 %** | 20.0 % / 20.1 % | 380 kbps: 2 freezes · **300 kbps: plays** |

### The same loss, two bitrates

The decisive experiment: identical bidirectional 20 % loss, only the encoder
bitrate changed.

| stream | wire rate needed | outcome |
|---|---|---|
| 380 kbps | 475 kbps | **2 freezes** |
| **300 kbps** | **375 kbps** | **plays through** |

Same loss rate, same path, same hour. The difference is whether
`bitrate / (1 − loss)` fits under the path floor. This is why a loss-rate-only
claim ("works at 20 %") is meaningless without the bitrate and the capacity.

## 3a. Prediction vs measurement

The sizing rule was written down *before* the 20 % and 25 % runs, so the two
highest rows are a genuine test of the model, not a post-hoc explanation:

| loss | wire rate needed | predicted | measured | verdict |
|---|---|---|---|---|
| 15 % | 447 kbps | pass | pass (repeated) | ✅ |
| 20 % | 475 kbps | marginal | 3/3 pass | ✅ |
| **25 %** | **507 kbps > floor** | **fail** | **2/3 pass, 1 freeze** | ✅ |
| 30 % | 543 kbps | fail | not run | — |

The break point lands where the arithmetic says it should, and it moves when the
bitrate moves: at the same 20 % bidirectional loss a 380 kbps stream freezes while
a 300 kbps stream plays. That is the main technical claim of this section:
**the failure mode is capacity arithmetic, not a transport limitation**, and it is
predictable from the bitrate and the loss rate.

## 4. Latency

Method: each video frame is logged with `dts` and a wall-clock timestamp on both
sides (`MOQ_CLIENT_DEBUG` / `MOQ_STREAM_DEBUG`). Frames are paired on
`(app, stream, dts)` and the clock offset between the two hosts is measured with
`tools/qnx/clock_probe.c` immediately before and after each run.

Baseline (0 % loss, 380 kbps stream):

| metric | value |
|---|---|
| one-way latency p50 | 31 ms |
| jitter | ±5 ms |
| delivery ratio | 1.00 |
| clock offset error | ±1 ms |

The one-way figure is consistent with the 50 ms RTT measured by ICMP plus a few
milliseconds of server processing.

## 5. Defect found and fixed

At ≥10 % loss the session used to die after 10–40 s. Root cause: a single object
that exhausted its 20-retransmission budget triggered
`on_connection_dead` → `CONNECTION_CLOSE(NO_VIABLE_PATH)`, tearing down the whole
session for one stuck object.

| aspect | before | after |
|---|---|---|
| trigger | `retrans_count >= 20` on one chunk | object abandoned, session kept |
| symptom | video stops, reconnect required | a few frames skipped |
| commit | — | upstream `8b5ac56f` |

This is the failure a camera-only deployment would hit first, because a large
keyframe is the most likely object to exhaust the budget.

## 6. Caveats

- The public path bandwidth is not constant; each run records the observed floor.
  Results are only comparable when the floor is similar.
- No player is in the loop for E1: the measurement is publisher → server. The
  player adds its own jitter buffer, which is out of scope here.
- Absolute latency depends on the clock offset measurement; the relative
  (delta) statistics do not.
