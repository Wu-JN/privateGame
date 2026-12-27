# 裂隙格斗（Rift Clash）— 外部生图提示词清单

> **使用方法**：将下方任意图片用外部生图模型生成后，保存为对应的 `raw_assets/` 路径（覆盖或新增），然后运行：
> ```powershell
> py scripts/art_pipeline/process_assets.py
> ```
> 脚本会自动完成**抠图去底、去杂点、最近邻像素化、限色量化、脚底基准线对齐、拼图集、`meta.json` 更新**，并刷新 `preview/` 预览图。
> 若 `raw_assets/` 中尚无对应外部图片，脚本会使用内置高精度像素美术兜底生成，确保工程立即可玩。

---

## 1. 青锋剑客头像（`raw_assets/qingfeng_portrait.png`）

- **目标尺寸 / 比例**：`1:1`（推荐 512×512 或 1024×1024，管线自动处理为 `96×96`）
- **背景要求**：纯深靛蓝背景 `#12182b`，无文字、无边框、无水印
- **推荐提示词（English）**：
  ```text
  Crisp 2D retro pixel-art fighting game character bust portrait, square 1:1 composition. Young agile Xianxia sword cultivator wearing jade-teal and flowing white martial robes, tied black hair with floating cyan ribbon, sharp confident eyes, subtle glowing cyan spirit sword aura behind shoulder. Slight three-quarter heroic angle facing RIGHT in classic fighting game select-screen pose. Strong rim lighting, bold dark pixel outline, clean limited color palette, sharp pixel clusters, solid flat dark indigo background (#12182b). Zero text, zero UI frame, zero watermark.
  ```
- **负向提示词**：
  ```text
  blurry, anti-aliased, 3D render, realistic photo, text, logo, border, UI frame, watermark, cluttered background, gradients on background
  ```

---

## 2. 铁脉重拳头像（`raw_assets/iron_striker_portrait.png`）

- **目标尺寸 / 比例**：`1:1`（推荐 512×512 或 1024×1024，管线自动处理为 `96×96`）
- **背景要求**：纯深钢灰背景 `#161922`，无文字、无边框、无水印
- **推荐提示词（English）**：
  ```text
  Crisp 2D retro pixel-art fighting game character bust portrait, square 1:1 composition. Bulky heavy cybernetic wasteland brawler wearing gunmetal steel and safety-orange exo-suit armor, glowing amber visor across face, plasma steam vents on massive shoulders, heavy hydraulic gauntlet slightly raised. Slight three-quarter heroic angle facing LEFT in classic fighting game select-screen pose. Strong rim lighting, bold dark pixel outline, clean limited color palette, sharp pixel clusters, solid flat dark slate background (#161922). Zero text, zero UI frame, zero watermark.
  ```
- **负向提示词**：
  ```text
  blurry, anti-aliased, 3D render, realistic photo, text, logo, border, UI frame, watermark, cluttered background
  ```

---

## 3. 裂隙古坛背景图（`raw_assets/rift_shrine_bg.png`）

- **目标尺寸 / 比例**：`16:9`（推荐 1280×720 或 1920×1080，管线自动处理为 `480×270` 并输出 `160×90` 缩略图）
- **构图要求**：底部 22%~25% 保持平坦开阔地平线，用于叠放战斗地面与角色
- **推荐提示词（English）**：
  ```text
  Wide 16:9 2D retro pixel-art fighting game stage background. Dramatic twilight dimensional rift shrine arena blending ancient floating weathered stone torii gates and glowing stone lanterns with cybernetic neon cyan and magenta energy conduits. Cracked deep indigo-violet sky with a vertical luminous cyan-magenta rift tear near the center, distant floating monolith islands, soft atmospheric parallax depth, clean flat open horizon band along the bottom 25% where fighters will stand. Cohesive pixel-art clusters, rich limited palette. Zero characters, zero fighters, zero UI, zero text, zero watermarks.
  ```
- **负向提示词**：
  ```text
  characters, people, fighters, HUD, health bars, text, watermark, blurry, photographic, 3D render, busy foreground blocking bottom band
  ```

---

## 4. （可选）角色关键帧动作原图（`raw_assets/fighters/<char_id>/frames/<anim>_<idx>.png`）

> 如需用外部模型替换单帧角色精灵，请统一按以下模板生成纯绿幕侧视单帧原图，放入对应目录后重跑 `process_assets.py`：
> - **青锋剑客目录**：`raw_assets/fighters/qingfeng_swordsman/frames/`
> - **铁脉重拳目录**：`raw_assets/fighters/iron_striker/frames/`
> - **背景要求**：纯绿幕 `#00FF00`（无阴影地面、无渐变）
> - **朝向要求**：全部面向右侧（引擎左向会自动镜像翻转）
> - **动画键与帧数**：`idle`(4), `walk`(4), `jump`(2), `crouch`(2), `dash`(2), `guard`(2), `light`(3), `crouch_light`(2), `air_attack`(2), `heavy`(3), `special_ranged`(3), `special_dash`(3), `special_up`(3), `super`(4), `hitstun`(2), `knockdown`(2), `victory`(2)

### 角色帧提示词模板
```text
Side-view 2D pixel-art fighting game sprite of [CHARACTER_DESCRIPTION], facing RIGHT, full body completely inside frame with generous margin, pose: [ACTION_POSE], bold dark pixel outline, crisp retro pixel clusters, flat solid pure chroma-key green background (#00FF00), zero cast shadow on floor, zero text, zero UI.
```
- `[CHARACTER_DESCRIPTION]`（青锋剑客）：`young Xianxia sword cultivator in jade-teal and white martial robes, black ponytail ribbon, glowing cyan spirit sword`
- `[CHARACTER_DESCRIPTION]`（铁脉重拳）：`bulky cybernetic brawler in gunmetal and safety-orange exo-armor, glowing amber visor, massive hydraulic plasma gauntlets`

---

## 5. v2.1 标准模板与新增内容文档索引

> 新增角色或新地图请直接参考以下两份完整规范文档（含 **v2.1 四表 32 格完整技能覆盖模板**、**`hazard_fx.png` 4 帧垂直特效规范** 与 **一键脚手架命令**）：
> - [新增角色标准接入指南](file:///d:/Antigrivaty/Game/privateGame/docs/guides/adding_new_fighter.md)
> - [新增地图标准接入指南](file:///d:/Antigrivaty/Game/privateGame/docs/guides/adding_new_stage.md)

### （可选覆盖）裂隙古坛 4 帧落雷特效 Prompt（`raw_assets/stages/rift_shrine/hazard_fx.png`）
> **默认策略**：技能特效与地图 `hazard_fx.png` 已采用代码生成的「参数化像素特效库」（帧间更连贯、像素更锐利、支持按配置自动换色），**无需再用 AI 生成覆盖**；下方提示词仅作为未来有特殊定制需求时的可选覆盖备份。
```text
2D retro arcade pixel-art VFX sprite sheet, 4 evenly spaced vertical frames side-by-side in a single row (4 columns, 1 row).
Effect: dramatic vertical dimensional rift lightning pillar in glowing magenta (#ff55a3), electric cyan (#5be7ff), and white-hot core smashing straight down into a cracking shockwave ring at the bottom.
Frame 1: initial bolt strike. Frame 2: brightest peak plasma surge with jagged side forks. Frame 3: crackling secondary arcs and sparks. Frame 4: dissipating electric wisps.
Strict flat pure black background (#000000), crisp pixel clusters, zero characters, zero floor tiles, zero text, zero grid lines.
```
