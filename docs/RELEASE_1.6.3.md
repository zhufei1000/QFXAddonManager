# QFXAddonManager 1.6.3

## 简体中文

- 宏窗口扩展保留每行 10 个宏、可见 5 行和加大的正文编辑区。脱战时提前准备窗口，战斗中打开、滚动和切换标签时尽量保持十列。遇到受保护的按钮时，脱战后再调整布局。
- 改由暴雪管理宏按钮索引和保存，减少编辑后切换标签或关闭窗口时出现 `EditMacro()` 拦截的风险。清空图标搜索后恢复原生列表。
- 调整宏窗口初始化顺序，改善与 BlizzMove 战斗拖动的兼容性。更新后请在脱战时重载界面。如果已打开过宏窗口，切换扩展开关后也请重载。

## 繁體中文

- 巨集視窗擴展保留每列 10 個巨集、可見 5 列和加大的內文編輯區。脫離戰鬥時預先準備視窗，戰鬥中開啟、捲動和切換分頁時盡量維持每列 10 個巨集。遇到受保護的按鈕時，待脫離戰鬥後再調整版面。
- 改由暴雪管理巨集按鈕索引和儲存，降低編輯後切換分頁或關閉視窗時觸發 `EditMacro()` 限制的風險。清除圖示搜尋後會還原原生清單。
- 調整巨集視窗初始化順序，改善與 BlizzMove 戰鬥中拖曳視窗的相容性。更新後請在脫離戰鬥時重新載入介面。若已開啟過巨集視窗，切換擴展開關後也請重新載入。

## English

- The expanded Macros window keeps the larger editor and shows five rows of ten macros. It prepares the layout out of combat so you can open the window, scroll, and switch tabs in combat. If a button is protected, layout changes wait until combat ends.
- Blizzard now manages macro button indices and saving to reduce the risk of blocked `EditMacro()` calls when you switch tabs or close the window after editing. Clearing an icon search restores the original list.
- Adjusted initialization to improve compatibility with BlizzMove when dragging the window in combat. Reload the UI out of combat after updating, or after toggling the enhancement if you have already opened Macros.
