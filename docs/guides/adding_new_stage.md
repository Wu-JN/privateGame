# 新增地图通用接入指南（Schema v2.1）

> **设计原则**：引擎不假设每张地图都拥有相同机制。新地图遵循 **「通用核心底座 + 可选内置积木 + 自定义 `hook.gd`」** 模式——既可以是纯粹无机关的传统格斗擂台，也可以自由组合反弹墙、预警区、拾取物，或通过 `hook.gd` 实现完全不同的独创玩法。

---

## 一、最小可行地图（零特殊机制即可直接跑通）

如果你只想新增一张**纯背景竞技场**（或全部机制都将通过 `hook.gd` 自定义实现），**只需 1 张 `16:9` 背景图 + 精简 `stage.json`**，无需 `hazard_fx.png`、`props.png`、危险区或拾取物音效：

```powershell
# 1. 一键生成纯核心最小地图骨架（无内置危险区/拾取物/反弹墙）
py scripts/scaffold_content.py stage sky_courtyard --name "云巅演武场" --worldview-label "仙境" --color "#7ce7ff" --minimal --register

# 2. 将 16:9 地图背景图放入 raw_assets/stages/sky_courtyard/bg.png

# 3. 增量处理背景层与缩略图
py scripts/art_pipeline/process_assets.py --stage sky_courtyard

# 4. 校验并运行无头回归测试
py tests/validate_content.py
& "D:\Antigrivaty\Godot_v4.8\Godot_v4.8-stable_win64_console.exe" --headless --path . --script res://tests/run_headless_tests.gd
```

### 核心必填字段（`content/stages/<stage_id>/stage.json`）
| 字段 | 说明 | 推荐基准 |
| :--- | :--- | :--- |
| `id` | 小写蛇形唯一 ID（须与目录名一致） | `sky_courtyard` |
| `name` / `worldview_label` / `description` | 选图界面展示信息 | — |
| `bounds` | `{ "left": 38.0, "right": 442.0, "floor_y": 236.0, "ceiling_y": 16.0 }` | **建议统一以保持公平场地宽度** |
| `rim_light` | 注入双方角色的统一边缘光：`color`, `strength (0.35~0.55)`, `dir_x`, `dir_y` | 顶光 `dir_x: 0, dir_y: -1` |
| `assets` | 仅需 4 项：`bg_far`, `bg_mid`, `floor`, `thumbnail`（均由管线自动生成） | — |
| `audio` | 可为空对象 `{}`，或仅放无缝循环环境音 `ambient_hum` | `1.5–4.0s` Mono WAV |

---

## 二、可选内置机制积木（按需启用，不用整段省略）

引擎已内置 3 个通用场地积木。**只有在启用对应积木时**，校验器才会要求对应的素材与音效：

| 积木字段 | 适用玩法举例 | 启用时才需补齐的字段 / 素材 / 音效 |
| :--- | :--- | :--- |
| **`bounce_walls`** | 版边反弹屏障、弹力结界、通电铁网 | `{ "enabled": true, "bounce_vx", "bounce_vy", "hitstun", "bonus_damage", "color" }` + `audio.wall_bounce`（可选 `assets.props` 格1节点图） |
| **`hazards[]`** | 落雷预警、熔岩喷发、轨道激光、落石 | 预警/伤害参数（`interval_frames`, `warning_frames`, `active_frames`, `width`, `damage`, `knockback_*`, `color`）+ `assets.hazard_fx`（`256×256` 四帧垂直特效表，**默认由管线参数化代码生成**）+ `audio.hazard_warn`、`audio.hazard_blast` |
| **`pickups[]`** | 能量球、灵丹、补给箱、攻击增益符 | 刷新/增益参数（`interval_frames`, `lifetime_frames`, `radius`, `height_offset`, `energy_charge_gain`, 可选 `energy_points_gain`/`heal`/`buff_*`, `color`）+ `audio.buff_pickup`（可选 `assets.props` 格0图标） |

> **若地图完全不用某项积木**（例如没有危险区）：直接省略 `hazards` 或设为 `[]`，也不要在 `assets` 中声明 `hazard_fx`；`process_assets.py` 和校验器都不会强求生成或校验它。  
> 如需快速体验含完整三积木的模板，运行 `scaffold_content.py stage <id>` 时去掉 `--minimal` 即可。

---

## 三、完全自定义机制（`hook.gd` 扩展）

若新地图的玩法与现有积木完全不同（例如：**周期阵风推力、低重力浮空、冰面低摩擦滑行、场景氛围随血量变化、特殊交互机关**），只需在 `stage.json` 填入 `"hook": "res://content/stages/<stage_id>/hook.gd"`，并在脚本里实现所需生命周期回调：

```gdscript
extends RefCounted

func on_round_start(ctx: Dictionary) -> void:
	# ctx: battle_state, stage_data, events
	pass

func on_tick(ctx: Dictionary) -> void:
	# 每 60Hz 逻辑帧执行一次；例如对双方施加持续环境风力或调整边缘光
	# var state = ctx.get("battle_state")
	pass

func on_hazard_hit(_ctx: Dictionary) -> void:
	pass

func on_pickup(_ctx: Dictionary) -> void:
	pass
```

> **确定性约束**：若自定义机制需要随机数，统一使用确定性状态或控制器随机源，不要使用系统时间或无种子 `randf()`；引擎核心代码（`src/engine/`、`src/gameplay/`）中禁止为新地图写 `if stage_id == ...` 分支。

---

## 四、通用美术与特效规范

### 4.1 背景素材（两种模式自动识别）
- **模式 A（推荐 · 单张整图）**：`raw_assets/stages/<stage_id>/bg.png`（`16:9`，推荐 `1280×720` 或 `1920×1080`）
  - **构图红线**：底部 `22%~25%`（对应游戏内 `y >= 218`）保持**平坦开阔的站立地面**，不要放置遮挡角色的前景物体。管线会自动等比缩放至 `512×270` 并拆分出静止地面层 `floor.png`（防止视差导致人物滑步）。
- **模式 B（进阶 · 分层视差）**：放入 `raw_assets/stages/<stage_id>/bg_far.png`（`512×270`），以及可选的透明底 `bg_mid.png`、`floor.png`（地面表面对齐 `y = 236`）。

#### 通用背景生图 Prompt 模板
```text
Wide 16:9 2D retro pixel-art fighting game stage background. [STAGE_THEME_DESCRIPTION].
Dramatic atmospheric depth with strong central focal landmark, clean flat open combat terrace running along the entire bottom 25% of the frame where fighters stand. Bold cohesive pixel-art clusters, rich limited color palette. Zero characters, zero fighters, zero UI, zero health bars, zero text, zero watermarks.
```

### 4.2 （可选）道具图集与参数化像素特效库
- **`assets.props`（可选，`96×32` 透明底 3 格 `32×32` 横排）**：格0 拾取物图标 / 格1 反弹节点 / 格2 预警印记。仅在 `stage.json` 声明了 `assets.props` 或放入了 `raw_assets/stages/<stage_id>/props.png` 时才构建。
- **`assets.hazard_fx`（可选，仅在启用 `hazards` 时必填，`256×256` = 4 帧 `64×256`）**：默认由管线「参数化像素特效库」按 `hazards[0].color` + `rim_light.color` 代码生成（锐利连贯，无需 AI 生图）；也可通过 `raw_assets/stages/<stage_id>/hazard_fx.png`（纯黑底 `#000000` 或透明底）可选覆盖。

### 4.3 通用音效规格（`content/stages/<stage_id>/audio/`，16-bit Mono WAV）
- `ambient_hum.wav`（推荐）：无缝循环环境底噪（`1.5–4.0s`）。
- 以下仅在启用对应内置积木时需要：`wall_bounce.wav`（启用反弹墙）、`hazard_warn.wav` / `hazard_blast.wav`（启用 `hazards`）、`buff_pickup.wav`（启用 `pickups`）。
