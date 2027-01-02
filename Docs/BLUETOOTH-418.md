# Bluetooth device type and partial battery reports

Implement in HeadphoneBatteryMonitor.swift (active route and readings), PlayerViews.swift (battery backdrop) and the Playback settings view. Baseline and rollback point c593d28. Preserve [speaker artwork and transports](SPEAKER-BATTERY.md), Flip 7 independent charging flags, playback and current player layout. Remove the new prompt and preference layer independently if needed.

## Exact interaction

Use [the Android labels](BLUETOOTH-418-STRINGS.json) in English, Spanish, French, Japanese and Simplified Chinese. Translate Android positional string substitutions to Swift equivalents. Use the existing themed settings button and teal/white action menu.

- In the foreground allow 1.5 seconds for identification after a Bluetooth media route becomes active. Only ask for the active, unknown audio output. Skip recognized accessories, cars, watches, hearing aids and unrelated nearby peripherals. Never interrupt another sheet. Recheck route identity on every response. Dismiss on route loss or leaving the foreground.
- Ask “What type of device is %1$s?” with the display name. Use “Bluetooth device type” without a name. Offer Headphones, Earbuds, Bluetooth speaker, Don’t ask again, then Cancel. Cancel defers for this connection. Persist choices locally per stable opaque device identifier. Never use a shared device name as a global preference. Don’t ask again retains automatic detection. No raw identifiers in diagnostics or cloud sync.
- Put **Bluetooth device type** at the top of Settings → Playback above Equalizer. Allow corrections for recognized and ignored devices. Same choices plus Automatic at the end to clear the override. With no active route show bt_connect. A choice affects presentation immediately and cannot create battery data, select a transport, or justify sending new device commands.
- Save Bluetooth speaker before offering the optional charging check. Show bt_test with bt_unplug, Next and Cancel. Next samples the main charge flag. Show bt_plug with Check and Cancel. Check reads the same speaker again. False → true gives bt_yes. True → true or unknown → true gives bt_already. Otherwise bt_no. Dismiss with OK. Cancellation leaves the speaker selection intact. Allow repeating via Settings. Keep tracking fresh reports after completion. A percentage increase never proves charging.
- Only pulse green and show a bolt for an actual charging report with a valid level. Preserve each speaker’s own status. Use supported iOS APIs and proven vendor channels only. No equivalent to Android metadata is assumed. Prefer notifications, otherwise reuse existing foreground polls (5 seconds for the first 2 minutes, then 30 seconds). No background scan.

## Acceptance tests

| Report | Expected meters |
|---|---|
| Left 50, right 70, no case | Two buds, no case |
| Left 50 only or right 70 only | Only the reported side |
| Left 50, right 70, case 60 | Both buds and case |
| Aggregate 80 only | One centered earbud reading labeled Earbuds 80%, no assigned side |
| Aggregate plus real sides | Prefer sides, no duplicate aggregate |
| Aggregate plus case only | Single shared reading and independent case |
| Missing case, invalid sentinel or Jieli absent-slot zero | Hide case. Preserve an explicitly reported real zero on protocols where valid |
| Unknown level after manual selection | Unfilled silhouette, battery unavailable, never invent 0% |

Test disconnect, reconnect, reset, route change between Next and Check, denied access, charging without a baseline, rising percent alone, and switching between two similarly named accessories. Preserve known JBuds Lux single-pack, Pop Party single-report and paired Flip 7 behavior. Test fixtures separately from transport. Report the device, OS, firmware and actual exposed fields before marking iPhone hardware parity complete.
