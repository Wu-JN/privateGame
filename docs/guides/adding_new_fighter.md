# 新增角色标准接入指南 & 素材清单（Schema v2.1）

> **目标**：新增任意新角色时，**无需修改 `src/engine/`、`src/gameplay/` 或 `src/ai_bot/` 一行代码**。只需按本文准备信息与模板化素材，运行固定 4 条命令即可完成接入与验收。

---

## 一、快速 4 步接入流程

```powershell
# 1. 一键生成合法骨架 + 占位音效 + 占位图集（可选加 --register 自动注册进 manifest.json）
py scripts/scaffold_content.py fighter storm_mage --name "雷穹术士" --worldview arcane --worldview-label "星界法塔" --color "#66d9ff" --style energy --register

# 2. 按本文第 3 节清单，将美术原图放入 raw_assets/fighters/<char_id>/
#    （并按第 2 节调整 content/fighters/<char_id>/fighter.json 与可选 hook.gd）

# 3. 仅增量加工该角色图集与预览 GIF（不影响其他角色）
py scripts/art_pipeline/process_assets.py --fighter storm_mage

# 4. 校验内容包完整性 + 跑通无头回归测试
py tests/validate_content.py
& "D:\Antigrivaty\Godot_v4.8\Godot_v4.8-stable_win64_console.exe" --headless --path . --script res://tests/run_headless_tests.gd
```

---

## 二、策划填写清单（`content/fighters/<char_id>/fighter.json`）

### 2.1 基础信息与属性参考区间
| 字段 | 说明 | 敏捷型参考 | 均衡型参考 | 重装型参考 |
| :--- | :--- | :--- | :--- | :--- |
| `id` | 小写蛇形唯一 ID（须与目录名一致） | `qingfeng_swordsman` | `storm_mage` | `iron_striker` |
| `name` / `worldview_label` | 角色名 / 世界观中文标签 | — | — | — |
| `worldview` | 命中特效色偏键（对应 `default_fx.json` `worldview_tints`） | `xianxia` | `rift` | `cyber` |
| `color_primary` / `color_secondary` | 主色 / 辅色（Hex，用于 UI、残影、光环） | `#4ef2d2` | `#66d9ff` | `#ff8f32` |
| `stats.max_hp` | 血量 | `950–1020` | `1020–1060` | `1100–1200` |
| `stats.move_speed` / `dash_speed` | 移速 / 冲刺速度 | `150 / 290` | `138 / 270` | `124 / 255` |
| `stats.jump_velocity` / `gravity` | 跳跃初速度 / 重力 | `-340 / 980` | `-330 / 1000` | `-320 / 1030` |
| `stats.weight` | 体重（击退缩放分母） | `0.92–0.98` | `1.00` | `1.10–1.18` |
| `passive_name` / `passive_desc` | 被动名与简介（自动同步至选人页与出招表） | — | — | — |

### 2.2 招式槽位清单（12 必含 + 3 可选）
| 槽位 ID | 必填 | 组合输入 | `energy_cost` | 通用设计职能 |
| :--- | :--- | :--- | :--- | :--- |
| `light_1` | 是 | `L`（第 1 段） | `0` | 快速起手（`startup: 4–5`），配 `chain_next: "light_2"` |
| `light_2` | 是 | `L -> L` | `0` | 第 2 段轻击；若做 3 段角色配 `chain_next: "light_3"` |
| `light_3` | 否 | `L -> L -> L` | `0` | 可选第 3 段轻击收尾 |
| `light_forward` | 是 | `→ + L` | `0` | 前移点戳 / 突刺（建议带 `impulse`） |
| `light_down` | 是 | `↓ + L` | `0` | 低位快扫（`hit_level: "low"`，`crouch_only: true`） |
| `light_back` | 否 | `← + L` | `0` | 可选后撤反击；不配置时引擎自动回退 `light_1` |
| `heavy_neutral` | 是 | `H` | `0` | 宽判定连段中枢（建议可取消接 `S1/S2/S3`） |
| `heavy_forward` | 是 | `→ + H` | `0` | 突进强攻 / 功能派生（可配 `guard_break: true` 或叠专属资源） |
| `heavy_down` | 是 | `↓ + H` | `0` | 对空挥击（`launch: true` + `ai_tags: ["anti_air"]`）或低位扫堂（`hit_level: "low"` + `knockdown: true`） |
| `heavy_back` | 否 | `← + H` | `0` | 可选后撤特色重击；不配置时自动回退 `heavy_neutral` |
| `air_light` | 是 | `Jump + L` | `0` | 空中轻截击（`air_only: true`，`hit_level: "high"`） |
| `air_heavy` | 是 | `Jump + H` | `0` | 空中重砸（`air_only: true`，`hit_level: "high"`） |
| `skill_1` | 是 | `S1` | **`1`** | 1 费独立技能（如远程飞行道具 / 突进牵制，`cancel_into: []`） |
| `skill_2` | 是 | `S2` | **`2`** | 2 费独立技能（如高伤爆发 / 无敌对空 / 反弹墙连段，`cancel_into: []`） |
| `skill_3` | 是 | `S3` | **`3`** | 3 费独立终结技（建议含 `super_freeze` 特写定格 + 多段 + `wall_bounce: true`，`cancel_into: []`） |

### 2.3 常用动作积木速查（`blocks[]`）
- `impulse`：`{ "type": "impulse", "frame": 6, "vx": 240.0, "vy": 0.0, "relative_facing": true }`
- `invincible`：`{ "type": "invincible", "frame": 0, "duration": 10 }`
- `super_freeze`：`{ "type": "super_freeze", "frame": 0, "duration": 36, "banner_text": "奥义名" }`
- `hitbox`：关键字段 `id`, `frame`, `duration`, `rect {x,y,w,h}`, `damage`, `chip_damage`, `hitstun`, `blockstun`, `hitstop`, `knockback_x`, `knockback_y`, `launch`, `wall_bounce`, `knockdown`(可选), `guard_break`(可选), `guard_break_stun`(可选), `hit_level` (`"mid"|"low"|"high"`), `strength` (`"light"|"heavy"|"special"|"super"`), `energy_gain`, `block_energy_gain`。
- `projectile`：关键字段 `id`, `frame`, `offset_x`, `offset_y`, `vx`, `vy`, `radius`, `lifetime`, `damage`, `chip_damage`, `strength`, `energy_gain`, `color`, **`visual_style`** (`"crescent" | "plasma" | "orb"`).
- `vfx`：`kind` 可选 `"burst" | "dust" | "slash_arc" | "dash_trail" | "super_burst" | "guard_break_warn" | "ground_wave"`。
- `sfx`：`key` 须存在于本角色 `audio` 或全局 `default_fx.json` `audio` 中。

---

## 三、模板化美术素材清单（`raw_assets/fighters/<char_id>/`）

> [!NOTE]
> **美术与代码分工（参数化像素特效库策略）**：AI 生图聚焦**角色头像**与**干净的角色关键姿态主体**；剑弧、飞行道具、拖尾、爆发光环、破防警示、地面震波等**技能特效默认交给代码「参数化像素特效库」**（Godot `VfxManager` 实时绘制 + Python 离线像素帧表），帧间更流畅、配色更统一，也不会和角色主体“焊死”导致动作僵硬。

### 3.1 必填素材
1. **角色头像**：`raw_assets/fighters/<char_id>/portrait.png`
   - `1:1` 方形（推荐 `512×512` 或 `1024×1024`），纯深色底、半身英雄角度（P1 面向右，管线自动生成 `96×96`）。
2. **动作原图（三选一，管线自动识别）**：
   - **模式 A（推荐 v2.1 完整 4 表模板）**：在 `raw_assets/fighters/<char_id>/` 放入 **`sheet_a.png`、`sheet_b.png`、`sheet_c.png`、`sheet_d.png`**，每张都是 **`4 列 × 2 行`（8 格）** 纯品红 `#FF00FF` 或纯绿幕 `#00FF00` 背景、全朝右、无地面阴影。共 **32 格**，**完全独立覆盖所有基础派生与 3 个特殊技能！**
   - **模式 B（兼容 3 表模式）**：仅提供 `sheet_a/b/c.png`（如当前青锋剑客）。
   - **模式 C（逐帧模式）**：放入 `raw_assets/fighters/<char_id>/frames/<anim>_<idx>.png`；也可在 4 表/3 表模式下单独放入某几帧进行局部覆盖（例如 `light_3_1.png`、`light_back_1.png`）。

### 3.2 推荐：v2.1 四张 `4×2` 动作表逐格对照表（32 格）

> **统一底色要求**：每张图严格使用平坦纯色背景 `#FF00FF`（品红，推荐）或 `#00FF00`（绿幕，避免角色含绿色/品红发光元素时冲突），**角色统一面向右侧**，每格之间留足空白，禁止跨格重叠与文字标签。

| 图表文件 | 第 1 行（格 0 ~ 3） | 第 2 行（格 4 ~ 7） |
| :--- | :--- | :--- |
| **`sheet_a.png`**<br>身法与基础态 | `[0]` `idle_0` 待机呼气<br>`[1]` `idle_1` 待机吸气<br>`[2]` `walk_0` 行走跨步 A<br>`[3]` `walk_1` 行走跨步 B | `[4]` `jump` 空中腾跃<br>`[5]` `crouch` 下蹲蓄势<br>`[6]` `dash` 前冲俯身<br>`[7]` `guard` 架势防御 |
| **`sheet_b.png`**<br>基础派生 (L / H) | `[0]` `light_起` 轻击起手/收招<br>`[1]` `light_击` 轻击快速出招（带残影）<br>`[2]` `light_forward` 前移点戳/突刺<br>`[3]` `light_down` 低位蹲扫 | `[4]` `heavy_起` 重击大幅蓄力<br>`[5]` `heavy_击` 重击全力挥击（带拖影）<br>`[6]` `heavy_forward` 突进强攻/破防撞击<br>`[7]` `heavy_down` 对空挑击 **或** 低位扫堂腿 |
| **`sheet_c.png`**<br>空中 + S1 / S2 | `[0]` `air_light` 空中轻截击<br>`[1]` `air_heavy` 空中重砸<br>`[2]` `skill_1_0` 1费技能起手蓄势<br>`[3]` `skill_1_1` 1费技能释放瞬间 | `[4]` `skill_1_2` 1费技能收招<br>`[5]` `skill_2_0` 2费技能爆发前蓄力<br>`[6]` `skill_2_1` 2费技能核心打击/升空<br>`[7]` `skill_2_2` 2费技能收势 |
| **`sheet_d.png`**<br>S3 奥义 + 受击态 | `[0]` `skill_3_0` 3费奥义起手凝聚<br>`[1]` `skill_3_1` 3费奥义第一段爆发<br>`[2]` `skill_3_2` 3费奥义终结重击<br>`[3]` `skill_3_3` 3费奥义收招余波 | `[4]` `hitstun_0` 轻受击后仰<br>`[5]` `hitstun_1` 重受击/击飞失衡<br>`[6]` `knockdown` 倒地平躺<br>`[7]` `victory` 胜利定格姿态 |

### 3.3 直接可复制的 4 表生图 Prompt 模板
将 `[CHAR_DESC]` 替换为角色外观描述，将 `[BG_HEX]` 设为 `#FF00FF`（若角色本身带紫/品红光，改用 `#00FF00`）：

```text
2D retro arcade pixel-art fighting game sprite sheet, STRICT 4x2 grid layout (4 columns, 2 rows, 8 evenly spaced full-body poses), ZERO grid lines, ZERO text, ZERO labels, ZERO floor shadows.
Character: [CHAR_DESC].
All 8 poses strictly side-view facing RIGHT, consistent character proportions and outfit across every cell, bold dark pixel outline, crisp retro pixel clusters, generous padding inside every cell, completely flat solid [BG_HEX] background. Minimal baked-in glowing energy effects (large slash arcs and projectiles will be rendered dynamically by the game engine).

Row 1 (left to right):
1. [POSE_0]
2. [POSE_1]
3. [POSE_2]
4. [POSE_3]

Row 2 (left to right):
5. [POSE_4]
6. [POSE_5]
7. [POSE_6]
8. [POSE_7]
```

> **负向提示词**：`grid lines, borders, boxes, text, numbers, labels, ground shadow, gradient background, anti-aliased blur, 3D render, realistic photo, cropped weapon, inconsistent outfit, facing left`

---

## 四、让 2D 像素动作不僵硬的「3 帧关键姿 + 涂抹帧」秘诀

> [!TIP]
> **格斗游戏不需要动作捕捉或骨骼绑定！** 街霸 3 / 罪恶装备等顶级 2D 格斗游戏之所以极其流畅有力，核心是 **“夸张的关键姿对比 + 阶段帧同步 + 引擎程序化弹性”**。

1. **引擎已内置程序化弹性表现**（`FighterRenderer`，零逻辑副作用）：
   - 攻击动作按 `startup / active / recovery` **精确对齐关键帧**（不再按固定 FPS 糊播）；
   - 起跳拉长、落地挤压、冲刺前倾、受击后仰、顿帧抖动、突进残影、起身无敌闪烁。
2. **生图时遵循“干净主体 + 三姿态拉开剪影”原则**：
   - **少画焊死的大块发光特效**：角色原图尽量只保留武器本体与极少量核心微光，大弧度斩击光效、剑气、冲击波与粒子统一交给 `fighter.json` 的 `vfx` / `projectile` 参数化特效层在精确判定帧叠加，动作会更轻盈干脆；
   - **起手帧（Anticipation）**：身体明显后缩 / 蓄力 / 重心下沉；
   - **爆发帧（Impact / Smear）**：极度前伸 + 适度轮廓动势（motion silhouette / smear），让大脑自动脑补出高速过程；
   - **收招帧（Follow-through）**：武器挥过头顶或身体微前倾稳住，不要立刻切回待机站姿。

---

## 五、音效 5 件套规格（`content/fighters/<char_id>/audio/`）

| 文件名 | 触发时机 | 推荐时长 | 格式 |
| :--- | :--- | :--- | :--- |
| `swing.wav` | 普攻/派生挥动 | `0.14–0.22s` | 22050Hz/44100Hz 16-bit Mono WAV |
| `light_hit.wav` | 轻击命中 | `0.12–0.16s` | 同上 |
| `heavy_hit.wav` | 重击/破防命中 | `0.22–0.32s` | 同上 |
| `special.wav` | `S1` / `S2` 施放 | `0.28–0.38s` | 同上 |
| `super.wav` | `S3` 终结技施放 | `0.48–0.65s` | 同上 |

（未准备成品音效时，`scaffold_content.py --style blade|heavy|energy` 会自动生成可直接试玩的风格化占位 WAV。）
