# 插件配置入口与右栏职责

本文件记录 2026-11-06 起的入口规则：管理中心只做卡片、启停和原生设置启动器；只有 `QFXBeggar` 与 `QfxUI_Installer` 保留专属工厂页（独立窗口）。右侧扩展栏只承载内置工具。

## 规则

| 区域 | 职责 |
| --- | --- |
| 中间栏卡片 | 选择插件、显示图标/名称/职业标记、电源启停 |
| 右栏说明 | 插件说明、子插件卡片、自定义搜索、模式设置、“打开设置”按钮 |
| 右侧扩展栏 | 仅内置工具：16 张模块卡、参数设置、开关设置 |
| 插件配置 | 原生窗口；只有两个例外使用独立工厂窗口 |

- 选中插件不会把插件设置放进右栏。`UI.GetEmbeddedSettingsKey` 恒为 `nil`。
- 缩放下拉左侧的“自动打开设置”默认关闭，保存在 `QFXAddonManagerDB.ui.openOptionsOnCardClick`。它仅控制已适配插件和内置工具，关闭后从右栏打开设置。未适配卡片始终只选中并显示详情。
- “小地图按钮管理”从开关设置移到顶部“自动打开设置”右侧；缩放与语言下拉顺移，保留原间距及顶部对齐。开关继续使用 `ui.collectMinimapButtons`，默认关闭，沿用启用确认、收拢插件冲突检查及战斗限制。
- 卡片或右栏按钮打开暴雪设置面板时，主窗口自动收为折叠条。关闭暴雪设置后折叠条仍保留，展开时回到当前插件列表和选中项。原生独立窗口、专属页和内置工具沿用各自的打开方式。
- 未适配插件右栏可保存一条打开配置的斜杠命令，例如 `/myaddon config`。命令按真实主目录保存在 `QFXAddonManagerDB.addonOptionsCommands`，清空即删除。仅从右栏“打开设置”显式执行，沿用战斗、职业、按需载入和重入保护。仅调用已注册的插件命令，已适配项目优先使用原生入口。
- 没有原生设置入口且允许填写命令的未适配插件，在空输入框上方显示“一键打开设置”和保存方法。羽笔和文字直接显示在右栏底色上。金色光点沿输入框四边顺时针移动，每 2.8 秒一圈。只有上下两段拖尾淡出，光点经过左右两边和转角时持续可见。点击引导或输入框即可输入插件自己的斜杠命令，按回车保存后点击“打开设置”。框内示例只供参考，不写入存档或自动执行。清空并保存后引导恢复。六个原生动画组随引导复用，普通刷新不重播，滚出视口、拖动或隐藏时停止，战斗中隐藏，关闭动态效果时静态显示。
- 正式服和无限服的卡片、右栏“打开设置”按钮与公开 API 都通过 `OpenRegisteredOptions` 调用插件注册的 `openOptions`。两个例外在该回调中打开独立窗口 `QFXAddonManagerAddonSettingsFrame`。
- `AM.API.OpenAddonSettings(name, tabKey)` 可在管理中心主窗口打开前调用。入口先准备适配器，再解析启动器。战斗中拦截，按需载入沿用职业限制，载入失败时显示原因。可选 `tabKey` 会原样传给 `openOptions`，用于 QFXSystemBar 等插件的原生页定位。
- 重入保护覆盖按需载入和设置回调。旧版插件若回调管理中心，再入调用返回 `false`，成功或失败后清除保护标记。
- 普通设置启动不重新枚举插件。只有新的按需载入成功、缓存标脏或尚未建立扫描缓存时，才重建列表；已打开的管理中心在其他情况下只刷新右栏。
- 关闭主窗口会关闭独立设置窗口，并触发原 `OnSettingsHide` 预览清理。
- 独立窗口复用 `QFXManagerHost`，页面定义、滚动位置、两级标签和懒创建行为不变。

## 管理中心提示动画

`QFXAddonManager_Config/UI/Animations.lua` 随配置界面加载。按钮仍由工厂创建，点击和双击逻辑留在按钮上。业务刷新时用 `UI.Animations:SetButton(button, preset, enabled)` 传入当前状态。相同状态不重新播放，传入 `false` 后收回特效，切换卡片时可复用。

| 入口 | 显示条件 | 效果 |
| --- | --- | --- |
| `reload` | 与重载气泡同步显示和隐藏，含单击提示、战斗拦截和重载中。应用模式时一并隐藏 | 两颗金星沿边框相对运行，每 0.96 秒交换位置，每圈 1.92 秒。缺少 FlipBook 时显示静态金色边框 |
| `eclipse` | “打开设置”按钮可见、有可用入口且不在战斗中，与点击卡片自动打开的开关无关 | 冰火交锋，橙蓝光沿上下沿错峰汇合，余光向外散开，每轮 1.92 秒 |
| `BindQuill` | 未适配插件的命令为空且允许输入 | 羽笔浮动，金色流星沿输入框四边移动 |
| `BindBubble` | 重载、模式或职业编辑气泡出现 | 由工厂在 0.22 秒内上浮 5 个界面单位并淡入 |
| `BindReloadCallout` | 重载气泡可见 | 双箭头每 7.68 秒转一圈，下沿指示星每 1.92 秒明暗变化一次 |

重载气泡通过工厂 `SpeechBubble` 的可选 `build` 回调设置深蓝金边底板、图标和两行文字。标题和操作说明由各语言词条用换行符分隔，按实际文字宽度扩展。战斗拦截或正在重载时只显示居中的单行状态。普通模式与职业提示保留默认外观。气泡不接收点击，重载仍由按钮双击事件同步执行。

输入 `/qfxam fx` 可以同时预览金焰环绕、冰火交锋和以下四款备用动画。选择长条、短矩形、方形、竖条或圆形即可比较同一组光效。再次输入命令或点击右上角的关闭按钮即可收起。预览选择只在本次会话中保留，不改变实际按钮的默认效果，也不执行按钮动作。

| 预设 | 效果 | 循环时间 |
| --- | --- | --- |
| `prism` 虹彩流光 | 五彩光带与星点沿四边流转 | 2.56 秒 |
| `settings` 冰蓝汇光 | 冰蓝光从两侧向中心汇合 | 2.56 秒 |
| `amethyst` 紫晶星芒 | 两对紫晶交替亮起，亮光掠过边缘 | 3.84 秒 |
| `tide` 碧海潮生 | 青碧波纹携带金色星点沿轮廓流动 | 2.56 秒 |

### 光效素材

参考正式服 EllesmereUI 的分层发光和缓动思路。QFX 自行计算轮廓、柔光、亮边与星芒，预先合成到同一张动画图集，运行时用 `ADD` 混合。两颗金星共用半圈 64 帧，气泡仍按完整一圈计时。长条素材按重载 90×24、冰火和冰蓝 110×20、其余 108×24 绘制。只调整贴图尺寸时须同步修改 `Animations.lua` 的 `Sheet` 基准。

增强版沿用原速度与轨迹。贴边亮线加强中间亮度，柔光重心向外偏移，接近白色的高光留给星芒。金焰增加细尾和侧边刻纹，冰火和冰蓝在汇聚时分出弧光，虹彩、紫晶和碧海分别用伴星、晶面与浪尖强化轮廓。这些细节都在生成时合成，不增加游戏内图层。

在工作区根目录运行 `python tools/prepare_manager_animations.py`（NumPy、Pillow 12）可重建 24 张 BLP2。生成器负责曲线、透明留白与 BC3 压缩，运行包只用成品。生成时回读压缩结果，检查透明度误差、边缘留白、文字中心区和循环接缝。回退至不同播放节拍或混合方式的旧版时须一起还原图集和播放参数。

### 按控件外形适配

普通按钮和图标沿用 `UI.Animations:SetButton(button, "prism", true)`。模块按实际长短边之比选取素材，比例小于 1.45 选方形，达到 1.45 选短矩形，达到 3 选长条。竖向矩形旋转同款素材 90°。光效随控件缩放，尺寸为零时暂停，恢复有效尺寸后继续显示。

圆形和正方形可能同宽同高。圆形控件由接入代码指定 `UI.Animations:SetButton(button, "prism", true, "circle")`，以较短边为直径居中绘制。省略第四个参数恢复自动矩形适配，第三个参数传 `false` 收回特效。模块不读取图标的透明轮廓。

每款光效有四张透明 BLP，各含 8 行 8 列共 64 帧。每个可见控件只绑定当前需要的一张贴图，用一个原生 FlipBook 播放。尺寸变化由光效层的 `OnSizeChanged` 处理，不增加逐帧 Lua 回调或计时器。首次打开预览时创建样例，后续复用。拖动或隐藏窗口时停止，关闭动态效果时保留静态首帧。共享 QFXGlow 仍可独立使用。没有新增存档字段。

### 拖动与无限服兼容

主窗和正文共用拖动处理函数，直接通知动画模块暂停和恢复。正文不再通过 `GetScript` 转发事件。拖动期间刷新按钮仍保留静态首帧，隐藏或折叠窗口时清除拖动状态。关闭动态效果时，松开鼠标不会重新播放。

对比了无限服 [1.60.1.71139](https://github.com/Gethe/wow-ui-source/blob/d9c22e32cb240afb82bb2ecefbb78ef935333f59/Interface/AddOns/Blizzard_APIDocumentationGenerated/SimpleAnimFlipBookAPIDocumentation.lua)、[1.60.1.71427](https://github.com/Gethe/wow-ui-source/blob/28a0b3411eda620d36866662e04400b8d27cdd2f/Interface/AddOns/Blizzard_APIDocumentationGenerated/SimpleAnimFlipBookAPIDocumentation.lua) 和正式服 12.1.7.71263 的生成文档。按钮播放所用的 13 个方法定义一致，包括动画组创建、循环与播放控制、顺序、时长、帧行列数、总帧数和帧宽高。[无限服动作条模板](https://github.com/Gethe/wow-ui-source/blob/28a0b3411eda620d36866662e04400b8d27cdd2f/Interface/AddOns/Blizzard_ActionBar/Shared/ActionButtonComponentTemplate.xml#L81) 也使用帧宽高为零的 FlipBook。文档核对不能替代客户端实测。

首次需要按钮光效时，模块保护动画组、FlipBook 的创建及全部初始化调用。遇到缺失接口或初始化异常，本次会话跳过按钮光效，保留按钮点击、重载气泡等独立逻辑。刷新不反复创建失败的动画层，重载界面后重新检测。

本地用 `lua tools/validate_ui.lua zhCN` 验证。客户端复核时，让重载和打开设置同时亮起，从窗口正文空白处拖动，观察金焰环绕、冰火交锋是否暂停并在松手后恢复。再试拖动中关闭和重开窗口，检查光效能否恢复。使用 `/qfxam fx` 对照六种预设。

## 普通适配（原生入口）

普通插件不再各自维护 Lua 适配脚本。分类、父子包、技术包、可选卡片及必要的原生设置入口由通用目录维护：`Integration/Catalog/Common.lua`、`Retail.lua` 和 `Forever.lua`。这三份文件只声明数据，由 `Integration/Catalog.lua` 与榜单共用的注册入口处理。优先用已验证的原生入口，未知插件仍使用榜单的暴雪分类匹配。命令、方法和配置分类只在用户点击后解析；无独立设置界面的插件不会新增窗口。

按名称打开暴雪设置的显式配方和榜单共用分类索引：仅从顶级插件分类解析唯一的匹配项，忽略同名系统分类和子分类；出现多个同名顶级插件分类时不猜测。已登记的原生函数、命令或分类 ID 入口不受此规则影响。

语音预设数据、导入与原生设置入口保留在 QFXSkillAlerts 的适配器中；它自己的配置包继续负责渲染。普通条目不注册 `embeddedSettings`，原有初始化、存档和三语 CurseForge 摘要不变。

| 插件 | 原生入口 |
| --- | --- |
| Baganator | `/baganator` |
| Syndicator | `/syndicator` |
| BlizzMove | AceConfig 对话框 |
| BugSack | 原生数据条按钮的右键设置页，旧版回退 `/bugsack` |
| BtWQuests | 原选项菜单 |
| CityGuide | `/cityguide settings` |
| FriendGroups | 原全局设置按钮 |
| SavedInstances | AceConfig 对话框 |
| HandyNotes | AceConfig 对话框 |
| AbilityTimeline | AceConfig 对话框 |
| DiGuaTimelineAudioHelper | `/digua` |
| GroupFinder | `GroupFinder.MainFrame:OpenSettingsTab()` |
| Myslot | `/myslot` |
| WaypointUI | `WaypointUIAPI.OpenSettingsUI()` / `/waypoint` |
| WorldQuestTab | 原世界任务页设置按钮 |
| LycheeGroup | `addon:Open("settings")` |
| Lueur | `/lueur` |
| QFXSystemBar | `QFXSystemBarAPI.OpenNativeOptions()`（不再回退专属页） |
| QFXSkillAlerts | `QFXSkillAlertsNS.UI.MainFrame:Open()`（独立配置包自行渲染） |
| QFXUnitframes | `QFXUnitframesManagerAPI.OpenNativeConfig()` |
| QFXfocus | `QFXfocusAPI.OpenNativeConfig()` |
| MythicRankHUD（正式服） | `QFXMythicRankHUDManagerAPI.OpenNativeSettings()`，入口缺失时调用 `/myrank`。五个地区的 `QFXMythicRankData_*` 只作为技术数据包合并。 |
| PetStatusAlert | `PetStatusAlert.OpenOptionsFrame()` |
| QFXTip | `QFXTipAPI.OpenOptions()` |
| QFXMinimapTools | `QFXMinimapTools_ToggleOptions()` |
| InspectForEllesmereUI | `InspectForEllesmereUIManagerAPI.OpenNativeSettings()` |

## 保留专属页的两个例外

以下插件继续注册 `embeddedSettings`，由独立窗口呈现；它们的原生窗口仍可单独打开。

| 插件 | 专属页 | 原生入口 |
| --- | --- | --- |
| QFXBeggar | 自动规则 + 密语模板 | 冒险指南内的规则/密语窗口 |
| QfxUI_Installer | 逐条导入状态总览 | 安装器自己的面板 |

## 已取消适配

以下插件按用户确认属无效插件，适配器文件已删除，因此不注册卡片、不参与分类和未适配统计：

`QFXFlightCenterMinimap`、`QFXMythicCeremony`、`QFXSelfMarker`、`QFXWhisper`、`ProfileManager-qfx`

内置工具中的同名功能模块（如战斗包的自标记、聊天条的密语记录）不受影响，继续由内置工具管理。

## 已删除的影子设置层

- `Integration/Adapters/NativeSettings.lua`：第三方影子页面模型，已删除。
- AceConfig 只保留通用原生对话框启动器，不在管理中心镜像设置树。
- 原第三方目录的条目已合并为通用数据，保留运行时已安装条目的兼容视图。
- 第三方与自有适配器的 `legacySettings` 页面构建代码已删除。

## 验证

- `lua tests/test_native_catalog.lua`：目录无逐插件回调，检查原生命令、API、Ace 和原有模块关系。
- `lua tests/test_cf_forever_adapters.lua`：验证双端隔离、无限服原生入口和专属例外。
- 本地开发工作区可运行 `lua tools/validate_addon_options_entry.lua enUS`（及 zhCN/zhTW），验证独立窗口、原生入口、战斗拦截和关闭联动。
- `lua tools/validate_qfxui_installer_settings.lua enUS`：QfxUI_Installer 专属页保留，普通插件无专属页。
- `lua tools/validate_external_settings.lua enUS`：PetStatusAlert/QFXTip/QFXSystemBar 原生入口。
- `lua tools/validate_lycheegroup.lua enUS`：LycheeGroup 原生设置入口。
- `lua tools/validate_qfxfocus_manager.lua enUS`：QFXfocus 原生入口、公开 API、战斗拦截。
- `lua tools/validate_minimap_components.lua enUS`：QFXMinimapTools 原生入口，无专属页。
- `lua tools/validate_adapter_loading.lua enUS`：正式服与无限服共用适配 TOC，各自只保留两个专属页；检查原生入口与缺失插件。
- `lua tools/validate_ui.lua enUS`：右栏布局、内置工具与工厂回归。
