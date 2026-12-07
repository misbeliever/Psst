# Later goals

## Beat Raycast's opening speed

Measure both already-running launchers from global shortcut key-down to a visible panel with a focused search field. Run at least 20 trials per launcher on the same Mac, with the same power source and display settings. Compare the median and 95th percentile.

The matched macOS reopen test measured 54 ms median for Psst and 38 ms for Raycast. Psst's own hotkey reached focus in 25 ms in a separate test. Establish a matched hotkey baseline before optimizing.

Profile the time spent positioning the panel, preparing results, laying out views, and giving the search field focus. Keep changes that improve the measured opening speed. Repeat the closed-panel idle sample and preserve the event-driven design without adding polling or recurring timers.

## Add clipboard history
