# Later goals

## Opening speed & profiling

Keep hotkey-to-focused-search latency well under the `< 25 ms` budget in `DESIGN.md` while preserving the event-driven design with zero idle wakeups when closed. Run at least 20 trials on the same Mac with `--measure` (tracking median and 95th percentile) before keeping changes to the opening hot path.

### Performance baseline (`d4278d4`, macOS 27.3)

| Benchmark | Command / Method | Median | p95 | Min | Budget (`DESIGN.md`) |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **Internal open → focused search** | `Psst --measure` (20 trials, 2 warmup) | **2.06 ms** | **4.26 ms** | 1.74 ms | `< 25 ms` |
| **Direct IPC reopen → visible window** | AppleEvent reopen + `CGWindowList` (20 trials) | **15.36 ms** | **27.43 ms** | 8.87 ms | — |
| **Search filter (200 apps + 34 panes)** | `./test.sh --benchmark-search` (500 queries) | **0.022 ms** | **0.272 ms** | — | `< 1 ms` *(enforced)* |

Internal open phase breakdown (median): `order_ms=1.88`, `display_ms=0.08`, `results_ms=0.07`, `position_ms=0.03`, `focus_ms=0.00` (`all_key=yes`, `all_focused=yes`).
