# Apple GPU recoveries during Fired Hearth review

Mac16,13, 24 GB, macOS 15.5. Times below are KST on 21 December 2026.
The GPU reset affects other apps on the desktop. Do not repeat the heavy trial on an active desktop.

| Time | Observation |
| --- | --- |
| 15:21:51 | One kernel GPURestartBegin during frame_draw.py. |
| 15:22:24–15:23:17 | final_views.py, 44 kernel restart events and 22 black readbacks. The retry loop accepted only two of seven images. |
| 15:52:10–11 | Four restart events during render_rank.sh. The 832×468 control lost an entire 32-row strip and several rectangles. |
| 15:52:27–47 | Four more during finish_hq.py. Apple Terminal and WezTerm reported Metal hangs. The batch was cancelled. |

The last two jobs used the fd98b410 renderer with 32-row bands. All 40 one-second samples
from 15:52:09 through 15:52:48 had normal pressure and zero swap-outs. Swap in use
ranged from 6827 to 6843 MiB. App names in Metal error messages identify affected command
buffers. The logs do not isolate a single faulty shader, process, or hardware component.

On this Mac the evidence is under `out/fired_hearth/rhino_review_2026-12-21/`, especially
`final_views.log`, `rank_render.log`, `finish_hq.log`, `pixels.jsonl` and
`band_32_trial/control_final.webp`. Compare the latter with `original.webp`.
Correlate `~/Library/Caches/agent-build/events.jsonl` with the kernel log, filtering
for process kernel and message GPURestartBegin. Count begins only. Diagnostic reports
stopped appearing even as the kernel logged more resets.

A successful readback or a nonzero image variance can miss a failed GPU submission.
On Apple silicon compare IOAccelerator PerformanceStatistics recoveryCount before and
after a still and fail before publication on a change. The counter is machine-wide,
so the conservative rejection may also discard a good render during another app's fault.
Do not automatically retry. Smaller submissions limit work per draw but cannot guarantee
device stability or bound the cost of a pixel. The next controlled experiment belongs on
an isolated machine. Compare the same camera, scene revision and renderer with the
shadow pass and camera pass isolated in turn. Gate on unchanged recovery count and
identical raw RGBA before considering speed.

## Follow-up

The 13×11 synthetic four-row scissor test passed on Metal, including the final three rows.
That test checks coverage and clear/load semantics. The archived production failure in
`band_32_trial` shows why the same test cannot certify driver stability. The revised
path drains preceding work, then waits for each strip and periodically samples the GPU
recovery counter. An earlier build queued two strips. No large rerun was requested
from this checkout after the failed control.

The mounted field is evaluated up to 240 times per shadow pixel in
`stdlib/engines/creature_shadow.wgsl` and up to 384 primary steps per camera sample
in `stdlib/engines/creature_continuum.wgsl`. The 2048² shadow alone allows up to
1,006,632,960 evaluations before early exits. This is a bound, not a measured count.
Conservative ray bounds need to cover the whole animated cast and its gear before
they can safely skip any of those samples.
