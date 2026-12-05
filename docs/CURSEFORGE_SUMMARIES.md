# CurseForge 插件摘要

管理中心右栏「说明」优先使用已核对项目的 CurseForge **Summary**，即项目名下的一段短文，不取 Description 正文，也不改搜索、插件设置入口、下载链接、安装提示或存档。配置包按需载入静态词条，游戏里不联网。

- 正式服和无限服各 1000 条榜单记录；按项目 ID 去重、排除标为支持组件的项目后，共 1,128 个项目。原有三语摘要覆盖其中 110 个，本次补齐剩余 1,018 个；不限定为本机已安装。专属适配保留原有摘要和设置入口。
- 用已知发布包的目录、既有项目来源或 TOC 项目 ID 核对项目。摘要文件保留项目 ID 和项目页 slug，多个目录可复用同一 ID。已发现目录重名的独立项目需要匹配本机 TOC 的 X-Curse-Project-ID；缺失或不同则保留原说明。
- 会话语言选择英文、简体或繁体；原摘要不是英文时，英文以原义译出。新译文统一按简繁魔兽术语校订，并对易误译条目逐条改写。没有明确项目（例如 ElvUI、LycheeGroup）或无法辨明归属的插件仍用现有适配说明、模块说明或 TOC 备注。
- 榜单静态数据在配置包内按项目 ID 去重。详情第一次查询榜单时才为当前客户端建立查找索引；不注册额外卡片，不在普通刷新时扫描插件。
- 更新词条时按已有 ID 查 [CurseForge Get Mod](https://docs.curseforge.com/rest-api/#get-mod)，只读 data.summary，或对照精确项目页的同一字段。先核对上游摘要变动，再分别更新简繁；不要以名称模糊匹配，不要同步全量正文。可参考 [Auctionator](https://www.curseforge.com/wow/addons/auctionator) 和 [Baganator](https://www.curseforge.com/wow/addons/baganator)。

榜单的已校订输入是 `data/cf_ranked_summaries.tsv`（项目 ID、slug、英文、简体、繁体）。编辑此文件后运行 `python tools/build_cf_ranked_summaries.py --write` 生成运行时 Lua；不要手改生成文件。先前 110 条榜单内的现有通用摘要仍由 `UI/CurseForgeSummaries.lua` 提供。生成器按项目身份核验，保留两端目录和同名分支防串规则；发布检查会离线比较生成结果，不要求 API 密钥或翻译缓存。TSV、生成器和测试夹具不随插件 ZIP 分发。

`lua tests/test_ranked_summaries.lua` 核对全量项目、三语数据与两端目录映射；`lua tools/validate_ui.lua enUS`（另运行 `zhCN`、`zhTW`）覆盖右栏实际渲染和回退。回退只需还原配置包 TOC、摘要文件和 DetailPanel 的说明选择，不涉及数据迁移。
