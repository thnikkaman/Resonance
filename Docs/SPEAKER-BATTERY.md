# Speaker battery meters for MeiKyo on iPhone

Apply the [418 device picker, charging check and earbud rules](BLUETOOTH-418.md) alongside this transport guide.

For Flip 7 stereo, use the [separate BLE report and charging contract](ANDROID-415.md#flip-7-stereo-and-charging) and [parser cases](FLIP7-CASES.json). Preserve the Xtreme and Pop Party behavior below.

Implementation handoff from Android test 415, 2026-12-30. iOS baseline `d312341` (crossfade test 1.2.3 build 410). This is a documentation and reference asset update. No iOS implementation, build, hardware validation or release is implied. Android test 415 has multiple revisions. The installed Pop Party revision had SHA-256 `c26da16bc0feec04d8ba99d73e69fbd5acd8a0ffbca6472f69691f887f2f3bc1`. The earlier Play bundle does not contain these changes.

## Start here on the Mac

1. Inspect [HeadphoneBatteryMonitor.swift](../Resonance/Services/HeadphoneBatteryMonitor.swift) and [PlayerViews.swift](../Resonance/Views/PlayerViews.swift). Keep transport, polling and state in the monitor. Keep drawing in `HeadphoneBatteryBackdrop` and `BatterySilhouette`. Preserve the player’s existing start/stop lifecycle, route reconciliation, diagnostics privacy and headset/earbud/case behavior.
2. **Prove a supported iPhone transport first** on an actual paired original Xtreme and Pop Party. Log discoverable services, read/notify capability, response type, battery source and timing without recording names, addresses, raw payloads or identifiers. Record model, firmware, iOS version and build in the test report. The Android probes used Classic Bluetooth serial (SPP UUID `00001101-0000-1000-8000-00805f9b34fb`). An A2DP route alone does not establish an app control channel. Do not assume iOS offers Android’s RFCOMM socket API. Check [Core Bluetooth](https://developer.apple.com/documentation/corebluetooth), [External Accessory](https://developer.apple.com/documentation/externalaccessory) for a supported MFi protocol, and public vendor SDK capabilities. Ask JLab for an iOS transport and a documented LabSync peer battery API if needed. No private APIs, pairing changes, audio routing changes or firmware writes.
3. Use the existing `JL_BLEMultiple` / `JL_EntityM` path when it identifies the routed JLab speaker. Check the existing `BluetoothLEBatteryBridge` for standard GATT Battery Service `180F`, Battery Level `2A19`, with notifications or reads where available. Its JBL Excelpoint command `0x25` is for Live headphones. Keep that path distinct from JBL Connect. If serial is unavailable, implement only capabilities demonstrated on iOS. Test the decoder and UI with fixtures separately from live transport.
4. Introduce an explicit speaker kind before the broad `isLikelyEarbudAccessory` JLab name check. Transport family (`isJieLiAccessory`) and form factor are independent. Preserve headphones including JBuds Lux, JLab earbuds including GO Pop, JBL Live, and existing cases. Use speaker-specific state with an optional local reading and optional linked reading. Each may have a level, channel, charging flag, display name, source and freshness. Never map a speaker to an unqualified earbud or infer a second speaker from a repeated value.

## Shared behavior and artwork

- Automatic on Now Playing. No new preference, visible percentage text, Cast badge, picker or extra navigation. Show the active Bluetooth audio sink only. Ignore unrelated connected watches, stale callbacks, built-in output, remote receivers and previously paired devices. Match route identity before accepting any reading. Prefer stable, public identity and verified vendor/model over display name. Allow renamed devices. A generic Bluetooth route is insufficient evidence of speaker type.
- Android clues for reference only. Loudspeaker class `0x0414` (observed full CoD `0x240414`) or an active BLE speaker route. For generic audio devices only, conservative name hints include speaker, loudspeaker, JBL Flip, Xtreme, Charge, Boombox, Clip, Go, PartyBox, Megaboom and Wonderboom. These are classification hints, not protocol compatibility claims. Android also recognized renamed original Xtremes by observed radio prefix `B8:D5:0B` and renamed Pop Party units by `A1:01:95` or `C1:01:95` plus service `fe010000-1234-5678-abcd-00805f9b34fb`. These examples are not universal identifiers. Avoid relying on MAC access on iOS.
- [Original transparent speaker artwork](SpeakerBattery.png), 1774 × 887 RGBA, SHA-256 `4c0be5ad5ce8854bacb61237f20f1eafe76fcd3f29389275bcecdf35f978d706`. Add to the iOS asset catalog as BatterySpeaker when implementing. Preserve aspect ratio and black outlines, grille, controls and transparency. Fill white areas bright green (#00FF00) from bottom up. Android selects pixels with all RGB channels above 220 and preserves alpha. Fill boundary as a fraction of image height from top is `0.95 − 0.74 × level/100`, fully green at 100%. Unknown and 0% both keep white artwork with distinct accessibility values. Never fabricate a charge.
- Single speaker centered. Verified pair uses the outer left/right anchors with the center empty. Center vertically in the gap **between** the play/skip row and bookmark/shuffle/repeat row. Android uses the bottom of the transport section, 30% opacity, and final scale `1.20 × min(1, 0.56 × rowHeight / fittedImageHeight)`. Use the equivalent measured SwiftUI geometry. The 20% increase is around the same center. No controls should be covered or moved. Never intercept touches. Preserve other battery positions.
- Read immediately on detection, then every **5 seconds for the first 120 seconds**, then **30 seconds** while visible, even if both batteries are available. Measure from initial detection with a monotonic clock. Speaker-to-speaker joins can happen without a phone connection event. Do not restart the window for duplicate profile callbacks. Only one vendor read at a time, with a 4.5 second timeout. Use the known device without a fresh scan per tick. Stop work on background, disconnect or route change. On return refresh immediately. Cancel stale completions, clear departed readings and restart fast polling for a new connection. Android allows 4 seconds for transient profile loss before clearing when no route remains.
- Prefer a validated direct reading, then a valid system/standard reading, then unknown. Accept 0–100 only. A missing second reading returns to one meter. Avoid blocking playback, repeatedly prompting for permissions or competing with the companion app. Use deferred diagnostic events for failures and changes.

### Accessible text

Use these exact examples with a localized integer in place of 50. Prefix a verified device name and “ · ” when available. Announce each meter separately, in visual order.

| Locale | Known | Unknown |
| --- | --- | --- |
| English | Speaker battery 50% | Speaker battery level unavailable |
| Spanish | Batería del altavoz al 50% | Nivel de batería del altavoz no disponible |
| French | Batterie de l’enceinte à 50 % | Niveau de batterie de l’enceinte indisponible |
| Japanese | スピーカーの電池残量 50% | スピーカーの電池残量は不明です |
| Simplified Chinese | 音箱电量 50% | 无法获取音箱电量 |

## JBL Connect • original Xtreme

The owner observed that two linked original JBL Xtremes report charge in steps of 25%, 50%, 75% and 100%. During playback on external power, 100% rarely appears, if ever. Phone logs confirmed two separate 75% readings and a changing power flag. The thresholds between steps have not been verified. Preserve the reported percentages and show external power independently. A 75% reading alone does not establish a battery fault or justify rescaling.

Two original Xtremes, firmware 7.7.0.0, in stereo. Android’s normal battery API returned −1. A single read-only serial connection to the active primary returned both speakers, twice, including their distinct names and levels. The linked speaker had no direct phone audio connection. Both meters were subsequently visible on the Samsung. A former 60-second poll delayed detection. Verify timing and geometry again on iPhone. Do not generalize this framing to later Xtreme, PartyBoost, Auracast or headphone models.

- On a confirmed compatible transport request speaker information with bytes `AA 11 00`. Read `AA 12 LL` then exactly LL payload bytes. Handle fragmented and concatenated frames. Skip unrelated frame types. Android bounds the read to 32 iterations and closes the socket after the exchange. Do not send configuration commands.
- First payload byte is speaker index, 0 primary or 1 linked. Following fields are tags with specific lengths. `C1` is a one-byte byte count then UTF-8 name. `42` is a two-byte big-endian model, observed `0024`. `43` color, `44` battery, `45` linked count, `46` channel and `47` audio source each take one byte. `48` takes six address bytes, skip without logging. Mask battery with `0x7F`, validate through 100. Do not infer charging from an unverified bit. Reject unknown tags, truncation, wrong model, missing battery or bad index.
- Deduplicate by index within this exchange. Wait for index 0. If it reports zero linked devices, discard index 1. If it reports a partner, accept a valid independent index 1 record even if levels happen to match. Timeouts with a valid primary can still display one. For stereo, channel 1 is left and 2 right. Reverse when primary is 2 and partner 1. For ambiguous channels, primary first with no invented L/R labels.
- Anonymized fixture with short names and recalculated lengths. Feed these frames together, fragmented, duplicated, and in reverse arrival order. Expect A at 45% left and B at 75% right.

```text
AA 12 11 00 C1 01 41 42 00 24 43 01 44 2D 45 01 46 01 47 01
AA 12 11 01 C1 01 42 42 00 24 43 01 44 4B 45 01 46 02 47 01
```

## JLab Pop Party • LabSync

Observed firmware 0.1.4.9, JieLi product ID 37 decimal. [JLab’s setup guide](https://help.jlab.com/pages/how-to-use-labsync-with-jlab-party-speakers) distinguishes the phone-connected Cast speaker and speakers in Receive mode. These roles are independent of audio channel. Synchronized lights, volume or shutdown do not prove a return channel.

- Android used the existing authenticated JieLi RCSP SDK, SPP preferred, and `getDeviceSettingsInfo(device, 0xffffffff, callback)`. The successful probe waited for ready state and about 350–400 ms. Resolve the equivalent public operation in the iOS SDK. Validate the returned product and active device. Use one local value from the first quantity field. The other two slots mirror it. No case or earbud UI. Keep the vendor value separate so rounded system events do not overwrite it. Release the control connection on stop. Busy, timed-out, unsupported and invalid responses fall back gracefully.
- On hardware, raw settings tag 0 contained three equal battery bytes. The SDK’s general device quantity agreed. The unplugged test gave 74/74/74, flags all false. With one speaker plugged in it gave 75/75/75, flags all true. Moving the cable gave 76/76/76, flags all false. No independent charge field responded. Individual direct queries returned 70% and 94% on different speakers at different times. The installed Meikyo build later repeatedly obtained **95% directly vs Android 90%**. The Android system value is coarse and can differ in either direction.
- Read-only LabSync custom payloads below are diagnostic evidence, unnecessary for normal battery polling. Sent using the authenticated RCSP custom-command wrapper. Values are hex. Both linked with the primary casting returned the following.

| Request | Example response | Meaning |
| --- | --- | --- |
| 01 1C | 04 1C 01 03 00 | Cast role and channel settings. Role 00 was seen on a standalone speaker. |
| 01 20 | 02 20 03 | Sync volume and lights flags |
| 01 22 | 03 22 01 19 | Lighting and battery saver threshold |
| 01 1E | 04 1E 00 1E 00 | Auto power-off settings |
| 01 26 | 02 26 02 | Current lighting mode |

None exposed partner identity, participant count or another charge. Turning one speaker off shut down both, so the standalone comparison involved the other device. With roles reversed and both audibly playing, the casting unit reported 94% and charging. A separate SDK read and a direct serial connection attempt to the receiving speaker failed. A 12.5-second BLE check filtered to the two known names and addresses found neither. That limited check does not rule out anonymous advertisements or other firmware. **Keep one meter** unless a verified independent source becomes available. Open research for 2.0. The owner has a JLab contact and may be able to request documentation or beta support.

## Acceptance checklist for the iOS agent

- First record which iPhone transport, services and vendor SDK callbacks actually work. Separate parser results from device results. Use the fixture with the primary alone, missing partner, channel reversal, invalid levels, timeouts and malformed lengths. Check 0%, unknown, 50% and 100% artwork and accessibility.
- Test original Xtreme alone, late join, stereo swap, party mode and partner departure. Test each Pop Party directly, then LabSync with both and with roles reversed. Verify exactly one Pop Party meter. Compare readings with vendor apps sequentially. Test busy control access, loss of permissions, background/resume, competing watch, phone output, earbuds and headphones.
- Check five-second reads at 0, 5, …, 115 seconds and reads at 120, 150, 180 seconds, without duplicate queries. Confirm route changes cancel old callbacks. Verify meter placement with touch, VoiceOver, different screen sizes and themes. No playback restart or audio route change.
- Record implementation commit, build, physical evidence and any iOS-only limitations in the work queue. Android reference files in Project Watch are `MainActivity.java`, `JblConnectBattery.java` and `drawable-nodpi/meikyo_speaker.png`. The tested Android working tree may be ahead of GitHub. The reference asset and examples here are self-contained.
