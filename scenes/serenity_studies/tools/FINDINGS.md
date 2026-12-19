# Fast clips through a live renderer: findings (18 Dec 2026)

Binaries as found: `target/lab/loft` (17 Dec), `target/lab/loft-tools` (10 Dec). No Rust was built.
All GPU numbers were taken with other jobs sharing the GPU (`agent-build --gpu-share`; the status line at the start of each job
showed two or three other holders, e.g. another study's render at 50% GPU). Treat them as contended; they are not clean numbers.

## 1. Where the 1.5 s of one frame goes (`loft render`, 1200x520, same tables as `fitted-native.cjs`, two runs each)

| run | wall |
|---|---|
| all 9 tables, no preroll | 1.45 to 1.51 s |
| all 9 tables, preroll collect=144 (t=0.05) | 1.15 to 1.42 s |
| all 9 tables, preroll collect=523 (t=4) | 1.54 to 1.57 s |
| all 9 tables, preroll collect=1771 (t=17) | 2.36 to 2.51 s |
| `Lens`, `Dials`, `Gear` only (the six static tables left out; the scene still renders) | 1.12 to 1.18 s |

- **Fixed start-up is about 1.1 s** (device, pipeline creation, scene compile), the same for every t.
- The six static tables (158 MB) cost about 0.3 to 0.4 s per frame.
- **Simulation replay is cheap**: about 0.5 ms per tick (1771 ticks add 0.9 to 1.0 s; 144 ticks vanish in the noise).
- Through `fitted-native.cjs` the frame wall times were 1.7 to 2.8 s (t=0.05: 2.77, t=4: 1.75, t=17: 2.59), which includes about 0.2 s of Node.
- A 120-frame clip (0 to 5 s at 24 fps) by the per-frame path: **214.9 s, 1.79 s per frame**.

So the 1.1 s is almost all start-up that a live process pays once; replay is not what makes frames slow.

## 2. Can `loft-tools serve` load the scene with the older binary? Yes

`target/lab/loft-tools serve scenes/orbital_burn/fitted.loft --port P --size 1200x520` printed `ready` with `compile_ms` 0.8 to 2.4
(it loads a Beauty and a Normal instance). `/passes` lists `feed, drift, signal, collect` (waves 0 to 3), then the image passes (waves 4 to 39).
`/tables` lists all of them. No syntax or flag errors.

## 3. Driving it: what works (all of it with today's server)

- **Static tables**: `POST /table` accepts only JSON (`words` or `rows`), no file path. Sent as `{"u32": n}` words (exact bits whatever the
  row type) in 32768-word chunks: **14 to 20 s for the 158 MB, once** (it was 38 s with one request at a time).
- **Per frame**: `Lens` (44 words) and `Dials` (20 words) and `Gear` (179k words) as changed spans only. After the first frame this is about 1 to 3 small requests.
- **Stepping the simulation**: `POST /dump {"table":"Dials","format":"raw","t":T,"omit_pass":[all passes after collect]}` runs one tick of the
  four simulation passes and nothing else (server time 1.7 ms) and returns 80 bytes. `skip_render:true` alone is not enough: it omits only the passes marked
  `is_render`, and compute passes such as `radiance_*` would still run. A `/render` request then runs the last tick and the image passes, as `loft render` does.
- **Reset for a seek** (a time earlier than the last one): `POST /table {"table":T,"replace":true,"rows":[]}` zero-fills `Flies, Inbox, Cells, Vessel, Sprites`,
  then replay from tick 0. Verified: after t=10.25, t=2 gives the same pixels as a fresh process.
- Ticks all use the frame's `t`, as `--time t --preroll collect=N` does (the swarm reads `seconds()` for its power and valve ramps).
- **`size` in a render request is a string `"1200x520"`**. An array is silently ignored and the server renders its default 1280x720.
  (This cost one wrong run; it is the only trap.)
- **Latency**: each request costs about 30 ms whatever it does (`GET /health` measured 31 ms from Node `fetch`, the server polls for connections every
  8 ms and closes after each reply). Sent one at a time, 330 ticks took 11 s. `serve-clip.cjs` opens a frame's connections in order, then waits for all replies;
  the server accepts them back to back in that order. This brought 11 s to well under a second.

## 4. Pixel match: yes

Decoded RGBA hashes (ffmpeg `-pix_fmt rgba`, first 16 hex digits of sha256), server vs `fitted-native.cjs Flight t 1200x520`:

| t | server | per-frame |
|---|---|---|
| 2 | 58c3f91a8705336b | 58c3f91a8705336b |
| 5.6 | 59454cfc65cdf622 | 59454cfc65cdf622 |
| 10.25 | 8a52b3431b147b67 | 8a52b3431b147b67 |
| 2 again after 10.25 (reset and replay) | 58c3f91a8705336b | |

And **all 120 frames of the 0 to 5 s clip at 24 fps match** (0 differing hashes of 120).

## 5. Timing of the 120-frame clip, same contended machine

| | per-frame path | one live server |
|---|---|---|
| total | 214.9 s | 72.8 s wall: 1.1 s compile + 20.2 s static upload + 43.4 s for 120 frames + the rest is hashing of the checking run |
| per frame | 1.79 s | **362 ms mean** (first frame 1.19 s, it replays 140 ticks; median of the rest 281 ms; fastest 117 ms) |

A second run (48 frames, 0 to 2 s, no hashing): 314 ms mean, 303 ms median; of that the render request took 262 ms median on the server, of which the GPU
timestamps account for 13 ms median (8 to 216 ms). The 3 simulation ticks plus the uploads and the ~30 ms latency add about 40 ms.

**It is a 5x speedup (3.6x counting the static upload), not the tens of milliseconds the owner expects.** The remaining time is inside the `/render`
handler, outside the GPU frame: pixel readback and PNG encoding of 1200x520 (an empty frame through the same handler takes 47 ms server time
with 27 ms GPU; real frames, whose PNGs are 270 KB to 1 MB, take about 260 ms). I did not split readback from encoding; that needs a profile of `run_render`.
Dumping a full frame without readback (`/dump` with `t`, no omit) takes 19 ms server time on an empty scene.

## 6. What did not work or was not tried

- `target/lab/loft clip`, `profile`, `--repeat`: not needed, the server path works. Not tried.
- `--set K=V` per request: not tried. A request with a different `set` selects a different loaded instance; whether it keeps the tables was not tested.
- Webp output (`out` ending `.webp`) is slower than PNG (126 ms vs 86 ms per request on the empty frame).

## 7. The smallest additions, if the owner wants them (nothing was implemented in `tools/` or `crates/`)

1. **Per-request latency and PNG cost (the 5x to 20x gap).** A `"raw": true` or `"out": "pipe"` option in `run_render` mode 4
   (`tools/loft-tools/src/render.rs`, where `write_still(&out_path, size, &px)` is called near the end of the function) that returns the RGBA bytes
   (as `write_bytes` in `serve.rs` does for `/dump`) instead of encoding a PNG: about 8 lines. The client can then hand them to ffmpeg, and the PNG encode
   that sits on the render path disappears. Whether PNG encoding is really the 200 ms needs the profile above first.
2. **Static tables from files.** In `upload_table` (`serve.rs`, line 66) accept `"file": "path.bin"` and use `std::fs::read` in place of
   `pack_table_rows`: about 5 lines. The 14 to 20 s upload becomes about 0.3 s. Only matters for short clips.
3. **Several ticks per request.** An optional `"repeat": N` on `/dump` (`dump_table`, `serve.rs`, around the `try_frame_omitting` call):
   a 3 line loop. Today the client pipelines the ticks, so this saves only requests, not time.
4. **Server polling.** `serve.rs` sleeps 8 ms when no connection is waiting; a blocking `accept` would remove that part of the ~30 ms per request.
   Pipelining already hides it, so only worth it if frames get below 100 ms.
