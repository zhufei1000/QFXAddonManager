# QFXAddonManager 1.6.0

## English

- Added six native button animations: Golden Orbit for the reload button, Fire & Ice for the settings button, plus Prism, Settings, Amethyst and Tide presets. Each effect follows the control's shape (wide, compact, square, tall or circle), pauses while dragging or hidden, stays static when reduced motion is on, and is hidden in combat.
- Run `/qfxam fx` to preview every preset in all five shapes. The preview only lasts for the current session and never changes the default effects or clicks any button.
- When an unadapted addon has no saved settings command, the detail panel now shows a first-run hint and a gold pointer around the input. Click either one, type the addon's slash command, press Enter and use "Open Settings".
- The mode map reminder now waits for the loading screen to end, applies the mode and reloads from the accept button's own click event, and no longer prompts again inside the same instance after you postpone it.
- Hardened automatic tank misdirection secure target updates, restored dragging from the window body, and kept reload and settings buttons usable when the client's FlipBook support is missing or partial.
- Renamed the settings entries in Chinese to "推荐参数", "战斗数字", "延时容限" and "地图入口图标", and clarified the spell queue window labels so the saved value and the client value are no longer confused. English labels now read "Combat Numbers" and "Spell Queue Window".

## 简体中文

- 新增六款原生按钮动画：重载按钮的金焰环绕、打开设置按钮的冰火交锋，以及虹彩流光、冰蓝汇光、紫晶星芒、碧海潮生四款备用预设。光效按控件外形（长条、短矩形、方形、竖条、圆形）自动适配，拖动或隐藏时暂停，关闭动态效果时保留静态首帧，战斗中隐藏。
- 输入 `/qfxam fx` 可一次预览全部预设和五种外形。预览只在本次会话有效，不改变按钮默认效果，也不执行按钮动作。
- 未适配插件没有保存打开命令时，右栏显示“一键打开设置”引导和输入框四边的金色光点。点击引导或输入框即可输入插件自己的斜杠命令，按回车保存后点击“打开设置”。
- 副本地图提醒改为等待加载画面结束后再判断，确认切换时在按钮自身的点击事件里应用模式并同步重载；选择“暂时不切换”后，同一副本内换层和复活不再重复提醒。
- 加固自动误导的安全目标更新，恢复从窗口正文拖动，并在客户端缺少或只有部分 FlipBook 接口时保持重载与打开设置按钮可用。
- 中文设置项改用“推荐参数”“战斗数字”“延时容限”“地图入口图标”，并区分“当前专精数值”和“保存客户端当前值”，避免把延时容限误当成真实延迟。英文对应改为 “Combat Numbers” 和 “Spell Queue Window”。

## 繁體中文

- 新增六款原生按鈕動畫：重載按鈕的金焰環繞、開啟設定按鈕的冰火交鋒，以及虹彩流光、冰藍匯光、紫晶星芒、碧海潮生四款備用預設。光效依控件外形（長條、短矩形、方形、豎條、圓形）自動適配，拖動或隱藏時暫停，關閉動態效果時保留靜態首幀，戰鬥中隱藏。
- 輸入 `/qfxam fx` 可一次預覽全部預設與五種外形。預覽只在本次工作階段有效，不改變按鈕預設效果，也不執行按鈕動作。
- 未適配插件沒有儲存開啟指令時，右欄顯示「一鍵開啟設定」引導與輸入框四邊的金色光點。點擊引導或輸入框即可輸入插件自己的斜線指令，按 Enter 儲存後點擊「開啟設定」。
- 副本地圖提醒改為等待載入畫面結束後再判斷，確認切換時在按鈕自身的點擊事件裡套用模式並同步重載；選擇「暫時不切換」後，同一副本內換層與復活不再重複提醒。
- 加固自動誤導的安全目標更新，恢復從視窗正文拖動，並在用戶端缺少或只有部分 FlipBook 介面時保持重載與開啟設定按鈕可用。
- 中文設定項改用「推薦參數」「戰鬥數字」「延時容限」「地圖入口圖示」，並區分「目前專精數值」與「儲存用戶端目前值」，避免把延時容限誤當成真實延遲。英文對應改為 “Combat Numbers” 與 “Spell Queue Window”。
