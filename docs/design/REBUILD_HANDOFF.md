# 裂隙格斗 · 两人两图重构续接记录

历史进度存档编号 20261227-235807。工作区 `D:/Antigrivaty/Game/privateGame`，分支 main，重构前基线 `bb6c27e3a166e1ee230143c7bc50d4381834c8a95cacf74223572326394426e9`。用户已批准正式实施，本工作区按用户要求以当前内容作为新的 Git 根提交。继续时先读本文件、[协作规范](../../AGENTS.md)、[内容契约](content_schema.md) 和 [原始重构计划](../../../material/PLAN.md)。

**目前可在 Godot 中打开 [WideArena.tscn](../../scenes/WideArena.tscn) 按 F6 体验两张新地图，用的是原有角色。** F5 仍走 v2.1 正式注册表。燕翎和铆七的战斗逻辑已可跑无画面模拟，完整双人美术与实机演出尚未交付。保留当前入口及回归测试所依赖的旧包，待两人两图验收后再切换。

## 已确定的方向

- Godot 4.8，GDScript，先做 Windows 单机，兼顾移动端。60 Hz 固定逻辑、可恢复状态、带种子随机源、虚拟输入。引擎和玩法层不按角色或地图 ID 分支。改字段先改契约。
- 首发燕翎、铆七，地图 sky_rail、ember_docks。沿用用户认可的两张底图，强化动态。保留本地双人、训练与三档 Bot。
- 重点是两端能同时入镜。当前战斗平面 600 × 270，实际墙 x=48 和 552，地面 y=236。镜头 16∶9，逻辑视野从 480 × 270 扩展到 600 × 337.5，输出 640 × 360。间距 340 到 504 时逐渐缩至 0.8 倍。常规站高目标燕翎 84 px、铆七 88 px，约占屏高 23.3% 和 24.4%。铆七仍需全身图实测。
- [Flow F1](../../raw_assets/Flow_F1.md) 统一 16∶9 横图。M01 单人为 256×144 虚拟画布，动作表为 512×288、四列两行，每格 128×144。两人常态站高 84/88 美术像素，支撑脚底位于格高 83.3%，大部分轮廓宽 1 美术像素。生成单格与最终贴图格尺寸分开处理。
- 燕翎常态持刀，特殊技能拔刀。华丽动漫格斗风格，终结技首击命中再进完整演出，格挡或打空只收招。
- **不要自主生成美术。** 用户用 Google Flow 出图。只处理提供的原图，保留原件。不能用复制姿势、空资源或替代角色填充正式包。

## 已落地及检查入口

| 部分 | 现状与文件 |
| --- | --- |
| 地图和镜头 | `src/render/arena_camera.gd`、`battle_view.gd`、`stage_layers.gd`、`stage_renderer.gd`，共用世界变换与 F1 调试框。两张图均有动态分层与场地交互。[轨道预览](../../preview/sky_rail_preview.gif) · [码头预览](../../preview/ember_docks_preview.gif) · [两端同框](../../preview/sky_rail_camera_1.png) |
| 角色加工 | `scripts/art_pipeline/prepare_fighters.py` 已从四张燕翎原图分离 64 个独立姿势，14 组含下蹲，存于 `content/fighters/yanling/assets/study/`。sources.json 可追溯原图和锚点。[审阅动图](../../preview/yanling_source_review.gif) 仅作审阅。两人头像与特写已从提供的半身图裁出。 |
| 播放及校验 | `src/render/pose_track.gd`、`fighter_renderer.gd`、`src/engine/content_v3.gd`、`content_loader.gd` 已接入逐帧时长、脚点、挂点及 v3 配置检查。完整图集和 meta 尚缺。 |
| 玩法 | 两份 fighter.json 各 14 招。BattleState、BattleController、CombatResolver、FighterSim 已接入命中锁定、追击、恢复快照与延后 KO。燕翎锁定 150 帧，第 52、128 帧追击，铆七 144 帧，第 120 帧追击。最后改动将特写改为首击确认才发 cinematic_start，接入 HUD、压暗和镜头推近。 |
| 音效及表现 | `scripts/art_pipeline/build_combat_audio.py` 已处理 21 个音效。两人的专属技能特效仍待实现。尚未完成实际新角色的镜头、声音、帧同步和性能验收。 |

## 下次从这里继续

1. 先看 `../material/F1/`。存档时为空。[首批 Flow 提示词](../../raw_assets/Flow_F1.md) 可直接交给用户。先以 [铆七半身图](../../raw_assets/fighters/maoqi/portrait.png) 制作 M01 `maoqi_base.png`，定型后再做 M02 `maoqi_idle.png`、M03 `maoqi_guard_hit.png`。Y01 `yanling_draw.png` 可独立制作。首批不足以覆盖全部动作。后续按缺帧清单继续写完整提示词。
2. 没有新素材时可直接推进。先在 `src/render/vfx_manager.gd` 接入 wind_cut、wind_rise、wind_final、piston、uppercut、core_final 六种战斗反馈，读取既有 vfx 事件的坐标、朝向、颜色和倍率。再做独立燕翎动作审阅场景，使用真实 study 图集，切换两图、逐帧、检查脚底和刀尖。**这两项尚未实现。**
3. 素材到齐后逐招校正接触帧、脚点、武器和拳套挂点，补齐两套正式图集、镜像对战配色及 meta。验证特写仅首击触发、演出结束回到正常镜头、贴墙不出界、KO 后状态恢复。补齐缺失项再切换 `content/manifest.json`，保留 `tests/legacy_manifest.json` 回归。
4. 完整跑 v3 正式注册表、三档 Bot、本地、训练、再战，两图所有组合、F1、1080p 性能和 Windows 导出。当前模拟测试不能替代这一步。

## 存档时复测

在工程根目录用 PowerShell 运行。日志随存档保存在 `../checkpoint-20261227-235807/`。

```powershell
$godot = 'D:\Antigrivaty\Godot_v4.8\Godot_v4.8-stable_win64_console.exe'
py -B tests/validate_content.py
& $godot --headless --path . --script res://tests/run_headless_tests.gd
& $godot --headless --path . --script res://tests/v3_combat.gd -- --fixtures
& $godot --headless --path . --script res://tests/arena_camera.gd
& $godot --headless --path . --script res://tests/cinematic.gd
& $godot --headless --path . --quit-after 3000 res://src/ui/qa_flow.tscn -- --wide
```

v2.1 内容校验通过，旧版 89 项、v3 独立用例 47 项、新对局逻辑 200 项、宽图 UI 30 项均通过，镜头与姿势测试 0 失败。旧版日志中两条 non_existent 报错为故意缺文件用例。v3 去掉 `--fixtures` 会检查正式注册表，上次完整运行在 `v3 live manifest available` 失败，正式切换前仍有这一缺口。

## 恢复与参考

从当前工作区或远端 main 继续。`../privateGame-checkpoint-20261227-235807.zip` 是上次暂停时的进度存档，包含旧版提示词、当时的 Git 历史、material 与测试日志，仅供追溯。重构前的独立备份已删除。不要把历史补丁叠加到当前分支。外部 `material/` 目录独立于 Git，原始 Flow 文件和重构计划保存在本机。

[已确认总方案](https://chatgpt.com/space/page_4e364f2ed97c81918c59e7ce018045a6) · [实施计划](https://chatgpt.com/space/page_7a14a11670ac81918e6bda844aa5ecac) · [素材计划](https://chatgpt.com/space/page_b2ebff7bbee08191ad3f0929729b33dc)
