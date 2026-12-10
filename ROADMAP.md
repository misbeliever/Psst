# Later goals

## Opening speed & profiling

Keep hotkey-to-focused-search latency well under the `< 25 ms` budget in `DESIGN.md` while preserving the event-driven design with zero idle wakeups when closed. Run at least 20 trials on the same Mac with `--measure` (tracking median and 95th percentile) before keeping changes to the opening hot path.
