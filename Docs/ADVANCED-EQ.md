# Advanced EQ • iOS implementation handoff

Follow-up after dd1239d: [AutoEq profile library](AUTOEQ-LIBRARY.md) supersedes the single-profile limit and replaces the file confirmation flow.

Android reference is MeiKyo Test 415. iOS baseline 74c1510 still has the Basic controls. This is a specification, not a new iOS build. Preserve the existing user preset, master state, audio routes and crossfade behavior. Keep Basic as the rollback path.

## Layout and behavior

Settings → Playback → Equalizer, before ReplayGain. Use the existing settings theme. Keep the localized strings below, including capitalization. The master switch changes from “Enable system equalizer” to **Enable equalizer**. Default off for new installs. Directly below it, place equal-width **Basic** and **Advanced** buttons with the active option outlined and tinted. Both remain editable when bypassed. Switching modes never changes the master switch. Persist the mode, preamp and every band across launches, toggles, interruptions and output changes. One global profile. No automatic device selection.

- **Basic** is the default. Retain the current graph, Flat (default), Bass, Treble, Vocal and User in order, user controls and 150 ms debounce. Keep the existing iOS output caption because Android’s system EQ caption is platform-specific.
- **Advanced** replaces that graph and preset area. Display the combined curve including preamp, the maximum and any clipping warning, then ten numbered buttons in two rows of five. Start on band 1 when creating the editor. Let the user select disabled bands for editing. Selection and enablement are independent.
- Next show **Enable band**, a row of **Peak**, **Low shelf**, **High shelf**, then **Frequency**, **Gain**, **Q**, **Preamp**. Preamp is shared by all bands. Each control has its name on the left and value on the right, then a slider between − and + fine buttons. Use the current locale. VoiceOver announces band number, selected state, switch state, slider name and formatted value, and the increase/decrease labels.
- Then **Reset band**, the hint, and **Import AutoEq**. Outline Reset band and tint Import AutoEq with the settings accent. Reset only the selected band, including its enabled state. Preserve preamp and other bands. No reset-all, device picker or download catalog.

| Control | Initial value | Limits and steps |
|---|---|---|
| Enable band / type | All on / Peak | One type per band |
| Frequency | 31, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000 Hz | 20–20000 Hz, integer. Slider position t from 0 to 1 maps to round(20 × 1000^t). Buttons step 1 Hz |
| Gain | +0.0 dB | −12.0 to +12.0, 0.1 dB |
| Q | 1.00 | 0.30 to 10.00, 0.01 |
| Preamp | +0.0 dB | −24.0 to +6.0, 0.1 dB |

Preview 301 log-spaced points from 20 Hz to 20 kHz at 48 kHz, grid labels 20 Hz, 200, 2k, 20k. Plot ±15 dB with zero centered. Compute the maximum before drawing limits. When above +0.05 dB, show the warning with the maximum rounded **up** to the next tenth. No automatic gain adjustment. The preview is an estimate.

## Import and cancellation

Open system Files for text or binary documents. Read at most 16 KiB UTF-8, accepting BOM, tabs, CRLF, blank lines and whole-line # comments. Case-insensitive keywords. Require one Preamp and 1–10 unique filter indices in 1–10. Accept ON/OFF and PK, LSC, HSC respectively for peak, low and high shelves. Require Fc, Gain and Q in this order. Validate finite decimal values against the ranges before rounding to control precision. Never silently truncate or clamp. Unsupported data, duplicate entries or read errors show eq_invalid and leave everything untouched.

```text
Preamp: 0 dB
Filter 1: ON PK Fc 58 Hz Gain -6.0 dB Q 1.00
Filter 2: OFF PK Fc 97 Hz Gain -6.0 dB Q 1.00
Filter 3: OFF HSC Fc 6000 Hz Gain -6.0 dB Q 0.71
```

Use a teal (#006699) and white confirmation including buttons. Title eq_import, message eq_replace with total filter count including OFF, localized system Cancel and eq_apply. Cancel at either step changes nothing. Replace commits all fields together, resets unused slots to disabled defaults, selects band 1 and refreshes the curve. Preserve Basic and master enablement. No network lookup, upload or metadata write.

## Audio and validation

SettingsView.swift owns controls. PlaybackEqualizer.swift owns persistent configuration and the AVPlayer tap. Check PlayerController.swift routing and GaplessAudioEngine.swift for the other playback path. Apply only one EQ per audible stream. Use the actual PCM sample rate, after ReplayGain and before output saturation. Keep local and streamed playback equivalent, including both decks during overlap. Bypass remote Cast. Preserve limiter, channel mapping, gapless, queue, car controls and interruption handling.

Use normalized audio EQ cookbook biquads. For all types use A = 10^(gainDB/40), w = 2πf/sampleRate, alpha = sin(w)/(2Q). Shelves use 2√A × alpha in the shelf equations. Avoid treating Q as octave bandwidth or shelf slope. Preamp multiplier is 10^(preampDB/20). Skip disabled, zero-gain and at/above-Nyquist filters. Isolate state per channel and decoder, flush on discontinuities, smooth live updates over 10 ms. Skip processing when flat and unity. Avoid allocations in the per-sample loop.

Android emulator PCM reference checks for iOS comparison, tolerance 0.08 dB:

- Off or Basic yields 0 dB contribution from Advanced. A single 1 kHz Peak, −6 dB, Q 1, preamp 0, measured −6.00 dB at center with silence in the other five channels. At 1.5 kHz and 44.1 kHz sampling, expect −3.51 dB at Q 1 and −0.35 dB at Q 5.
- With preamp −6, LSC 300 Hz +6 and HSC 3000 Hz −3, both Q 0.71, at 48 kHz expect about 0, −5.98 and −9.00 dB at 50, 1000 and 15000 Hz respectively.
- Verify live two-deck ramps, Nyquist skip, no double processing, both import cancellation paths, malformed files, fine steps, persistence and Basic restoration. Compare localized layouts, light/dark themes and VoiceOver. Physical listening, route changes and iOS parity remain unverified.

## Copy reference

The keys below come from Android 415. Substitute localized argument values using Swift equivalents. Preserve signed one-decimal dB, two-decimal Q, integer Hz and system Cancel. Basic preset names are unchanged. Keep the existing iOS-specific Basic caption.

### English

| Key | Exact copy |
|---|---|
| playback | Playback |
| equalizer | Equalizer |
| enable_eq | Enable equalizer |
| eq_basic | Basic |
| eq_advanced | Advanced |
| eq_pre | Preamp |
| eq_band | Band %1$d |
| eq_on | Enable band |
| eq_peak | Peak |
| eq_low | Low shelf |
| eq_high | High shelf |
| eq_hz | Frequency |
| eq_gain | Gain |
| eq_q | Q |
| eq_reset | Reset band |
| eq_hint | Higher Q narrows a peak or steepens a shelf. Cast uses its own EQ. |
| eq_risk | Possible clipping. Lower the preamp by about %1$.1f dB. |
| eq_curve | Response at 48 kHz · maximum %1$+.1f dB |
| eq_import | Import AutoEq |
| eq_replace | Replace the advanced bands and preamp with this profile (Filters: %1$d)? This applies to all playback devices. |
| eq_invalid | Cannot read this profile. Choose a supported AutoEq ParametricEQ.txt file with a preamp and up to 10 filters. |
| eq_apply | Replace |
| eq_more | Increase %1$s |
| eq_less | Decrease %1$s |

### Spanish

| Key | Exact copy |
|---|---|
| playback | Reproducción |
| equalizer | Ecualizador |
| enable_eq | Activar ecualizador |
| eq_basic | Básico |
| eq_advanced | Avanzado |
| eq_pre | Preamplificación |
| eq_band | Banda %1$d |
| eq_on | Activar banda |
| eq_peak | Pico |
| eq_low | Graves |
| eq_high | Agudos |
| eq_hz | Frecuencia |
| eq_gain | Ganancia |
| eq_q | Q |
| eq_reset | Restablecer banda |
| eq_hint | Una Q mayor estrecha el pico o acentúa la pendiente. Cast usa su propio ecualizador. |
| eq_risk | Posible distorsión. Reduce la preamplificación unos %1$.1f dB. |
| eq_curve | Respuesta a 48 kHz · máximo %1$+.1f dB |
| eq_import | Importar AutoEq |
| eq_replace | ¿Reemplazar las bandas avanzadas y la preamplificación con este perfil (Filtros: %1$d)? Se aplica a todos los dispositivos. |
| eq_invalid | No se puede leer el perfil. Elige un archivo AutoEq ParametricEQ.txt compatible con preamplificación y hasta 10 filtros. |
| eq_apply | Reemplazar |
| eq_more | Aumentar %1$s |
| eq_less | Disminuir %1$s |

### French

| Key | Exact copy |
|---|---|
| playback | Lecture |
| equalizer | Égaliseur |
| enable_eq | Activer l’égaliseur |
| eq_basic | Basique |
| eq_advanced | Avancé |
| eq_pre | Préampli |
| eq_band | Bande %1$d |
| eq_on | Activer la bande |
| eq_peak | Cloche |
| eq_low | Plateau bas |
| eq_high | Plateau haut |
| eq_hz | Fréquence |
| eq_gain | Gain |
| eq_q | Q |
| eq_reset | Réinitialiser la bande |
| eq_hint | Un Q élevé resserre la cloche ou accentue la pente du plateau. Cast utilise son propre égaliseur. |
| eq_risk | Risque de saturation. Baissez le préampli d’environ %1$.1f dB. |
| eq_curve | Réponse à 48 kHz · maximum %1$+.1f dB |
| eq_import | Importer AutoEq |
| eq_replace | Remplacer les bandes avancées et le préampli par ce profil (Filtres : %1$d) ? Il s’applique à tous les appareils. |
| eq_invalid | Profil illisible. Choisissez un fichier AutoEq ParametricEQ.txt compatible avec préampli et jusqu’à 10 filtres. |
| eq_apply | Remplacer |
| eq_more | Augmenter %1$s |
| eq_less | Diminuer %1$s |

### Japanese

| Key | Exact copy |
|---|---|
| playback | 再生 |
| equalizer | イコライザー |
| enable_eq | イコライザーを有効にする |
| eq_basic | 基本 |
| eq_advanced | 詳細 |
| eq_pre | プリアンプ |
| eq_band | バンド %1$d |
| eq_on | バンドを有効にする |
| eq_peak | ピーク |
| eq_low | ローシェルフ |
| eq_high | ハイシェルフ |
| eq_hz | 周波数 |
| eq_gain | ゲイン |
| eq_q | Q |
| eq_reset | バンドをリセット |
| eq_hint | Q を上げるとピーク幅が狭まり、シェルフの傾斜が急になります。Cast は独自の EQ を使用します。 |
| eq_risk | 音割れの可能性があります。プリアンプを約 %1$.1f dB 下げてください。 |
| eq_curve | 48 kHz での応答 · 最大 %1$+.1f dB |
| eq_import | AutoEq を取り込む |
| eq_replace | 詳細バンドとプリアンプをこのプロファイル（フィルター %1$d 個）で置き換えますか？すべての再生機器に適用されます。 |
| eq_invalid | 読み込めません。プリアンプと最大 10 個のフィルターを含む対応 AutoEq ParametricEQ.txt を選択してください。 |
| eq_apply | 置き換える |
| eq_more | %1$s を上げる |
| eq_less | %1$s を下げる |

### Simplified Chinese

| Key | Exact copy |
|---|---|
| playback | 播放 |
| equalizer | 均衡器 |
| enable_eq | 启用均衡器 |
| eq_basic | 基础 |
| eq_advanced | 高级 |
| eq_pre | 前级增益 |
| eq_band | 频段 %1$d |
| eq_on | 启用频段 |
| eq_peak | 峰值 |
| eq_low | 低架 |
| eq_high | 高架 |
| eq_hz | 频率 |
| eq_gain | 增益 |
| eq_q | Q |
| eq_reset | 重置频段 |
| eq_hint | Q 值越高，峰值越窄或搁架斜率越陡。Cast 使用自己的均衡器。 |
| eq_risk | 可能削波。请将前级增益降低约 %1$.1f dB。 |
| eq_curve | 48 kHz 频响 · 最大 %1$+.1f dB |
| eq_import | 导入 AutoEq |
| eq_replace | 将高级频段和前级增益替换为此配置（%1$d 个滤波器）？将应用于所有播放设备。 |
| eq_invalid | 无法读取。请选择包含前级增益且不超过 10 个滤波器的兼容 AutoEq ParametricEQ.txt 文件。 |
| eq_apply | 替换 |
| eq_more | 增大%1$s |
| eq_less | 减小%1$s |
