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
