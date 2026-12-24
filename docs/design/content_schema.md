# 内容包数据契约（Content Schema v2.1）

> **铁律**：先改契约，再改代码。所有内容加载器（`src/engine/content_loader.gd`）与校验脚本（`tests/validate_content.py`）严格按本规范校验，缺字段/缺文件/无效引用/越界值必须显式报错，禁止静默兜底。

---

## 1. `content/manifest.json`
```json
{
  "schema_version": "2.0",
  "match_rules": {
    "max_energy_points": 3,
    "starting_energy_points": 1,
    "carry_energy_across_rounds": true
  },
  "fighters": ["qingfeng_swordsman", "iron_striker"],
  "stages": ["rift_shrine"],
  "fx_profile": "res://data/fx_profiles/default_fx.json"
}
```
必填字段：`schema_version` (string), `fighters` (non-empty string[]), `stages` (non-empty string[]), `fx_profile` (string path)。

推荐字段：`match_rules` (object)：
- `max_energy_points` (int >= 3，默认 `3`；后续可扩充至 `4` 或 `5`)
- `starting_energy_points` (int，`0 <= value <= max_energy_points`，默认 `1`：开场即有博弈；也可设为 `0` 稳步起势)
- `carry_energy_across_rounds` (bool，默认 `true`：回合结束保留能量珠与内部充能条至下一回合)

---

## 2. `content/fighters/<id>/fighter.json`
必填字段：`id`, `name`, `worldview`, `worldview_label`, `color_primary`, `color_secondary`, `passive_name`, `passive_desc`, `stats`, `hurtbox`, `crouch_hurtbox`, `pushbox`, `assets`, `audio`, `moves`。可选：`hook`。

### 必含招式（12 个标准槽位）
| 分类 | 招式 ID | 对应输入（朝向标准化） | 能量消耗 (`energy_cost`) | 说明 |
| :--- | :--- | :--- | :--- | :--- |
| 基础轻击 | `light_1` | `L`（第 1 段） | `0` | 快速起手、试探、基础攒能 |
| 基础轻击 | `light_2` | `L -> L`（第 2 段） | `0` | 通过 `light_1.chain_next` 派生 |
| 派生轻击 | `light_forward` | `→ + L` | `0` | 小幅前移点戳 / 突刺 |
| 派生轻击 | `light_down` | `↓ + L` | `0` | 低位快扫破站防 |
| 基础重击 | `heavy_neutral` | `H` | `0` | 宽判定 / 高伤连段中枢 |
| 派生重击 | `heavy_forward` | `→ + H` | `0` | 突进强攻 / 破防 / 专属资源派生 |
| 派生重击 | `heavy_down` | `↓ + H` | `0` | 对空挥击 或 扫堂击倒 (`knockdown: true`) |
| 空中轻击 | `air_light` | `Jump + L` | `0` | 空中轻截击 |
| 空中重击 | `air_heavy` | `Jump + H` | `0` | 空中重砸 |
| 特殊技能 | `skill_1` | `S1` | `1` | 1 费技能 |
| 特殊技能 | `skill_2` | `S2` | `2` | 2 费技能 |
| 特殊技能 | `skill_3` | `S3` | `3` | 3 费终结技能 |

### 可选扩展招式（按角色决定是否启用；存在时同样执行严格校验）
- `light_3`（`energy_cost: 0`）：第 3 段轻击连段，通过 `light_2.chain_next` 派生。
- `light_back`（`energy_cost: 0`）：`← + L` 后撤步反击 / 角色特色轻击；未配置时回退 `light_1`。
- `heavy_back`（`energy_cost: 0`）：`← + H` 后撤步特色重击；未配置时回退 `heavy_neutral`。

### Move 字段与校验约束
- 必填字段：`display_name`, `anim`, `startup`, `active`, `recovery`, `energy_cost`, `cancel_into`, `ai_tags`, `ai_range`, `blocks`。
- 可选字段：`energy_gain_whiff` (int >= 0), `chain_next` (string，非空时必须同时存在于 `moves` 与当前招式的 `cancel_into` 中；轻击连按在命中/被防后立即可派生，空挥时在有效判定帧结束后可派生), `air_only`, `ground_only`, `crouch_only`。
- 技能独立规则：`skill_1` / `skill_2` / `skill_3` 默认 `cancel_into: []`（技能之间独立释放，不互相取消）。
- 防御判定规则：独立 `BTN_BLOCK` 键为简化全防（可防高/中/低段，仅会被 `guard_break: true` 破防）；后拉 `←` 保留传统高低段区分（站立 `←` 防高/中、被低破；下蹲 `↓+←` 防低/中、被高破）。
- 能量消耗强校验：
  - `light_*` / `heavy_*` / `air_*` 必须为 `energy_cost: 0`
  - `skill_1` 必须为 `energy_cost: 1`
  - `skill_2` 必须为 `energy_cost: 2`
  - `skill_3` 必须为 `energy_cost: 3`
- `cancel_into` 中每一项必须存在于当前角色的 `moves` 字典中。
- `air_only` / `ground_only` / `crouch_only` 布尔值在引擎中严格生效。
- 空中攻击（`air_only: true`）落地自动取消回 `IDLE`。
- `blocks[]` 中每项必须包含有效 `type` 与非负整数 `frame`：
  - `impulse` | `invincible` | `super_freeze` | `hitbox` | `projectile` | `buff` | `vfx` | `sfx`
  - `hitbox` 充能与机制字段：`energy_gain` (int >= 0，命中给攻击方增加内部充能%), `block_energy_gain` (int >= 0，被防给攻击方增加内部充能%), 可选 `knockdown` (bool，击倒), 可选 `guard_break` (bool，破防), 可选 `guard_break_stun` (int，破防硬直帧)。
  - `projectile` 字段：`energy_gain` (int >= 0)，可选 `visual_style` (`"crescent" | "plasma" | "orb"`，控制飞行道具形态表现)。
  - `vfx.kind` 通用类型：`burst`, `dust`, `slash_arc`, `dash_trail`, `super_burst`, `guard_break_warn`（破防前摇警示）, `ground_wave`（低段扫堂震波）。
  - `sfx.key` 必须存在于角色 `audio` 字典或全局 `fx_profile.audio` 字典中。

### 参数化像素特效库策略（默认推荐）
- 技能与环境特效（斩击弧光、飞行道具拖尾、破防警示、地面震波、`hazard_fx` 垂直特效帧表）**默认采用代码生成的「参数化像素特效库」**：
  - **实时特效**：由 Godot `VfxManager` + Shader 按 JSON 中的 `visual_style`、`kind`、`color` 60Hz 动态绘制，与判定框、朝向和连段状态精准联动；
  - **离线帧表特效**：由 `scripts/art_pipeline/process_assets.py` 按 `stage.json` 配色程序化生成多帧像素图集（如 4 帧 `hazard_fx.png`），后续可扩展 `lightning` / `flame_pillar` / `laser` / `ice_spike` 等通用模板。
- AI 生图仅聚焦于**角色头像、地图大背景、干净的角色关键姿态主体**；若确有需要，外部 `raw_assets/` 黑底/透明底特效图仍保留为**可选覆盖入口**。

### 角色素材模板（自动识别，向后兼容）
- **v2.1 完整 4 表模式（推荐新角色 / 重绘）**：`raw_assets/fighters/<id>/sheet_a.png` + `sheet_b.png` + `sheet_c.png` + `sheet_d.png`（4 张 `4×2` 共 32 格，完整覆盖身法、全部基础派生与独立 `S1 / S2 / S3` 技能动画）。
- **兼容 3 表模式**：`sheet_a/b/c.png`（如当前青锋剑客）。
- **逐帧模式**：`raw_assets/fighters/<id>/frames/<anim>_<idx>.png`。
- 详尽逐格规格、Prompt 模板与「3 帧关键姿流畅化指南」见 `docs/guides/adding_new_fighter.md`。

---

## 3. `content/fighters/<id>/assets/meta.json`
```json
{
  "frame_size": [64, 64],
  "anchor": [32, 60],
  "columns": 8,
  "animations": {
    "idle": { "frames": [0, 1, 2, 3], "fps": 6, "loop": true }
  }
}
```
校验：`frame_size[0] > 0`, `frame_size[1] > 0`, `columns > 0`, 所有 `frames` 索引必须在精灵图有效网格范围内。

---

## 4. `content/stages/<id>/stage.json`
地图采用 **「通用核心底座 + 可选机制积木 + 自定义 `hook.gd`」** 结构，不同地图无需包含相同机制：

- **核心必填字段（所有地图通用）**：`id`, `name`, `worldview_label`, `description`, `bounds`, `rim_light`, `assets`, `audio`。
  - `assets` 核心必填 4 项：`bg_far`, `bg_mid`, `floor`, `thumbnail`。
  - `audio` 为对象（推荐包含循环环境音 `ambient_hum`，无特殊机制时可不配其他音效）。
- **可选机制积木（按需启用，不使用可直接省略或留空）**：
  - `bounce_walls`（反弹墙）：`{ "enabled": true/false, ... }`；
  - `hazards`（定时预警危险区数组）：`[]` 或省略；
  - `pickups`（增益拾取物数组）：`[]` 或省略；
  - `hook`（可选自定义机制脚本，如阵风、低重力、冰面滑行、动态光影等）。
- **条件严格校验（防静默兜底）**：
  - 所有显式声明的非空 `assets.*` / `audio.*` 文件路径必须存在；
  - 当 `hazards` 非空时：强校验 `assets.hazard_fx`（`256×256` 四帧垂直特效图，默认由管线参数化代码生成，支持外部图可选覆盖）及 `audio.hazard_warn` / `audio.hazard_blast`；
  - 当 `pickups` 非空时：强校验每项 `energy_charge_gain >= 0`（可选 `energy_points_gain >= 0`）及 `audio.buff_pickup`；
  - 当 `bounce_walls.enabled == true` 时：强校验 `audio.wall_bounce`；
  - 若显式声明了 `assets.hazard_fx`，无论 `hazards` 是否为空均校验其存在性与四帧尺寸。
- 推荐 `bg_far` / `bg_mid` 宽度略大于 `480px`（如 `512×270`）以提供无黑边视差滚动余量。
- 详尽地图通用接入指南与可选积木说明见 `docs/guides/adding_new_stage.md`。

---

## 5. 生命周期 Hook 接口 (`hook.gd`)
内容包 `hook.gd` 继承 `RefCounted`，可选实现以下方法：

| 方法签名 | 触发时机 | `ctx` 字典键 |
| :--- | :--- | :--- |
| `on_round_start(ctx)` | 每回合初始化 | `battle_state`, `self_fighter` 或 `stage_data`, `opponent`(角色), `events` |
| `on_tick(ctx)` | 战斗中每逻辑帧 | `battle_state`, `self_fighter` 或 `stage_data`, `opponent`(角色), `events` |
| `on_move_start(ctx)` | 角色起手招式 | `battle_state`, `self_fighter`, `opponent`, `move_id`, `move`, `events` |
| `on_hit(ctx)` | 攻击命中（未防御） | `battle_state`, `self_fighter`, `opponent`, `strength`, `damage`, `move_id`, `events` |
| `on_block(ctx)` | 攻击被防御或破防 | `battle_state`, `self_fighter`, `opponent`, `is_defender`, `strength`, `move_id`, `events` |
| `on_wall_bounce(ctx)` | 角色触发反弹墙 | `battle_state`, `self_fighter`, `opponent`, `events` |
| `on_pickup(ctx)` | 拾取场地增益 | `battle_state`, `collector`, `pickup_id`, `events` |
| `on_hazard_hit(ctx)` | 场地预警区命中 | `battle_state`, `victim`, `hazard_id`, `events` |
| `modify_outgoing_damage(ctx) -> float` | 计算伤害倍率（含近战与飞行道具生成时快照） | `battle_state`, `self_fighter`, `opponent`, `move_id`, `move` |

> **序列化约定**：所有写入 `fighter.hook_data` 的值必须为可序列化基础类型（`int`, `float`, `bool`, `String`, `Array`, `Dictionary`），以便 `BattleState.to_dict()` / `from_dict()` 与确定性哈希正常工作。
