# AutoEq profile library for iOS

This extends [Advanced EQ](ADVANCED-EQ.md) after Resonance dd1239d. It supersedes the single global profile and file replacement flow. Keep the existing DSP, Basic presets, EQ master, controls, limits, validation and graph. Android reference is MeiKyo Test 415. iOS implementation pending.

## Controls and flow

1. Settings → Playback → Equalizer → Advanced. Show **Current profile · Custom** above the response. After the editor and Q hint, place **Browse AutoEq profiles**, **Saved profiles**, **Save as**, **Import AutoEq**, **Automatically switch profiles** (off by default), assignment status and **Assign profile to %1$s** for an identifiable Bluetooth output, then help. Use themed settings controls and teal and white dialog content and buttons.
2. Browse by brand or model locally. Normalize case and punctuation. In an empty search put matching models first when the normalized device name is a prefix of at least four characters. Suggestions never select or link anything. Retain variants such as ANC on and passive. Include the MIT license and attribution.
3. Fetch only a selected result, with progress and cancellation. Reject malformed files, unsupported filters and out-of-range values without changing settings. Preview the combined curve, maximum, any clipping warning and preamp. **Save** stores under model name without changing audio. **Save and apply** also loads it into the editor. Confirm before overwriting a saved name. Never enable EQ automatically.
4. **Saved profiles** lists Custom first, then local names case-insensitively sorted. Preview before Apply. Delete asks for confirmation, removes every assignment for that profile and falls back to Custom or the previous manual settings if applicable. Custom cannot be deleted. No internet required.
5. **Save as** takes the current editor including disabled slots and preamp, trims the name, rejects blank and localized Custom, limits to 160 characters, confirms overwrite and activates the saved copy. **Import AutoEq** opens Files, validates, shows the same preview, then Save as with Imported profile prefilled. Cancellation does nothing. Manual adjustments to a named profile remain live until switched. Save as before leaving to keep them. Preserve the original manual Custom EQ separately.
6. Link only through explicit selection on the current output. Map a stable route identifier locally to a saved name, never use name alone. Allow No assignment. With switching enabled, retain the manual pre-switch snapshot, load linked A then linked B without losing that snapshot, and restore it on an unassigned route, disconnect or disabling automation. Do not interrupt manual edits on duplicate events. Keep master and mode unchanged. Support foreground and background playback and restart. No pairing, discovery, periodic scanning, server-side account or device identifier transmission.

## Catalog and tests

Use AutoEq commit 7ae0f56d53074872b028649617a22bbb4232feb7 from https://github.com/jaakkopasanen/AutoEq . Generate a bundled index from results/README.md recommended links with the leading ./ removed and path segments decoded once. Bundle LICENSE. There are 6033 model entries. Fetch from https://raw.githubusercontent.com/jaakkopasanen/AutoEq/ followed by that SHA, /results/, the relative directory and / followed by its final segment plus " ParametricEQ.txt". Percent-encode segments. Use HTTPS, 16 KiB profile cap and bounded timeouts. Keep only the index and license bundled. Avoid any request for search or saved profile playback.

Android emulator instrumentation parsed ten filters each for JBL Live 770NC (−3.5 dB preamp), ANC on (−3.9) and passive (−6.1). No exact JLab JBuds Lux ANC in this revision. Avoid guessing substitutions. Test offline saved use, cancellation, duplicate names, import, delete, custom recovery, controller recreation and two distinct linked outputs. Simulated identity changes passed on Android. In the optimized emulator build the JBL ANC profile was found through search, previewed and saved. Custom restored the original 58 Hz filter, then the saved profile applied with Wi-Fi and cellular disabled. Physical Bluetooth transitions still require listening on each platform.

## Exact additional strings

| Key | English | Español | Français | 日本語 | 简体中文 |
|---|---|---|---|---|---|
| browse | Browse AutoEq profiles | Explorar perfiles AutoEq | Parcourir les profils AutoEq | AutoEq プロファイルを探す | 浏览 AutoEq 配置 |
| saved | Saved profiles | Perfiles guardados | Profils enregistrés | 保存済みプロファイル | 已保存的配置 |
| saveas | Save as | Guardar como | Enregistrer sous | 名前を付けて保存 | 另存为 |
| switch | Automatically switch profiles | Cambiar perfiles automáticamente | Changer automatiquement de profil | プロファイルを自動切替 | 自动切换配置 |
| assign | Assign profile to %1$s | Asignar perfil a %1$s | Associer un profil à %1$s | %1$s に割り当てる | 为 %1$s 分配配置 |
| connect | Select a Bluetooth audio output to assign a profile. | Selecciona una salida Bluetooth para asignar un perfil. | Sélectionnez une sortie Bluetooth pour associer un profil. | 割り当てるには Bluetooth 出力を選択してください。 | 选择蓝牙音频输出以分配配置。 |
| none | No assignment | Sin asignar | Aucune association | 割り当てなし | 未分配 |
| name | Profile name | Nombre del perfil | Nom du profil | プロファイル名 | 配置名称 |
| custom | Custom | Personalizado | Personnalisé | カスタム | 自定义 |
| current | Current profile · %1$s | Perfil actual · %1$s | Profil actuel · %1$s | 現在のプロファイル · %1$s | 当前配置 · %1$s |
| search | Search by brand or model | Buscar marca o modelo | Rechercher une marque ou un modèle | ブランドまたはモデルを検索 | 搜索品牌或型号 |
| empty | No matching profiles | No hay perfiles coincidentes | Aucun profil correspondant | 該当するプロファイルなし | 无匹配的配置 |
| load | Loading… | Cargando… | Chargement… | 読み込み中… | 正在载入… |
| failed | Could not load the profile. Check your connection and try again. | No se pudo cargar el perfil. Comprueba tu conexión e inténtalo de nuevo. | Chargement impossible. Vérifiez la connexion et réessayez. | 接続を確認してもう一度お試しください。 | 无法加载配置。请检查网络后重试。 |
| use | Apply | Aplicar | Appliquer | 適用 | 应用 |
| save | Save | Guardar | Enregistrer | 保存 | 保存 |
| both | Save and apply | Guardar y aplicar | Enregistrer et appliquer | 保存して適用 | 保存并应用 |
| delete | Delete | Eliminar | Supprimer | 削除 | 删除 |
| remove | Delete %1$s and remove its device assignments? | ¿Eliminar %1$s y sus asignaciones? | Supprimer %1$s et ses associations ? | %1$s と割り当てを削除しますか？ | 删除 %1$s 及其设备关联？ |
| overwrite | Replace the saved profile %1$s? | ¿Reemplazar el perfil %1$s? | Remplacer le profil %1$s ? | 保存済みの %1$s を置き換えますか？ | 替换已保存的配置 %1$s？ |
| about | AutoEq · MIT license | AutoEq · Licencia MIT | AutoEq · Licence MIT | AutoEq · MIT ライセンス | AutoEq · MIT 许可 |
| help | Use Save as to keep edits before switching. Linked profiles load on Bluetooth output changes. Other outputs restore your previous settings. | Usa Guardar como antes de cambiar. Al cambiar la salida Bluetooth se carga el perfil asignado. Otras salidas restauran tus ajustes. | Enregistrez vos modifications avant de changer. Le profil associé suit la sortie Bluetooth. Les autres sorties restaurent vos réglages. | 切替前に編集内容を保存してください。Bluetooth 出力に応じて切り替え、他の出力では元の設定に戻ります。 | 切换前请另存修改。蓝牙输出改变时载入关联配置，其他输出恢复之前的设置。 |
| suggest | Suggested for %1$s | Sugerencias para %1$s | Suggestions pour %1$s | %1$s の候補 | 推荐给 %1$s |
| imported | Imported profile | Perfil importado | Profil importé | 読み込んだプロファイル | 导入的配置 |
