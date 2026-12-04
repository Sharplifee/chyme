# chime
Clock clone - AlarmKit alarms, timers, stopwatch with per-alarm auto-dismiss. iPhone + Apple Watch + Mac Catalyst.


## Devices are independent

- iPhone and Apple Watch each run their own alarms, timers and stopwatch. Neither needs the other.
- iPhone: AlarmKit schedules and rings; `AutoDismissWatcher` + `KeepAlive` stop the alert at the item's "Stop Ringing After" time.
- Watch: `Watch/WatchEngine.swift` schedules, rings and auto-stops by itself (Smart Alarm extended-runtime session for the next item, local notifications as backup for the rest).
- "Also on iPhone / Apple Watch" marks one alarm or timer as linked: both devices run their own copy and changes (save, delete, pause, resume, cancel, stop) are mirrored over WatchConnectivity (`Connect/ChymeConnectivity.swift`). Unlinked items never leave the device.
- Watch complications (`WatchWidgets/`) are live in all four accessory families. The watch app shares state with the complication extension through a shared keychain access group (`Shared/ComplicationState.swift`), so no App Group is required.

## Sound and vibration stop separately

- Every alarm, timer, stopwatch alert and watch timer button has two times: Stop Sound After and Stop Vibration After (default: same as sound).
- Watch: `WatchEngine` plays the tone and the vibration as separate channels and ends each at its own time. A watch vibration always carries its built-in tap sound unless the watch is in Silent Mode (Apple).
- iPhone: AlarmKit plays sound and vibration together with no per-channel control (Apple DTS, forum 824460). The system alert is ended at the earlier time; `Engine/TailRinger.swift` carries on the longer one (vibration pulses or the tone) with a notification and in-app Stop.

## Timer buttons and complications

- The All Timers grid is on both the watch and the iPhone. Press and hold any button to rearrange: tap a timer, then tap where it goes; the minus badge removes one; Sort orders them shortest first; Done finishes.
- The watch app opens on the Timers grid; Back goes to the menu.
- Complications: Timer (timers only), Stopwatch (stopwatch only), Alarms (next alarm only), Timer with Length (timers only, shows the chosen length when idle), Any Running (whichever is active).

## Dynamic Island (iPhone)

Every running timer and the stopwatch share one Live Activity, so the island shows them together instead of the system picking one.

- One thing running: the left side only, one line, sized to its digits (no empty gap after the time).
- Two: two stacked lines on the left.
- Three: two on the left, one on the top right.
- Four: two on each side. A fifth and beyond are counted in the expanded view ("+1 more running").
- Press and hold: every item with its name, time, and Pause/Resume and Cancel buttons for timers.
- Timers are scheduled as one-shot system alarms (no system countdown), because a system countdown adds its own Live Activity per timer. Pause removes the alarm and Resume schedules it again for the time left.
- Event log: ios.island.start / update / end / failed / disabled / tap, ios.timer.pause / resume.
