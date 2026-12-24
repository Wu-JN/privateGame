# 裂隙格斗（Rift Clash）

基于 **Godot 4.8-stable（GDScript，Compatibility 渲染器）** 的跨世界观 2D 像素格斗游戏单机垂直切片。

## 核心架构
- **60Hz 确定性固定帧模拟**：逻辑层（`src/gameplay/`）与表现层（`src/render/`、`src/ui/`）彻底解耦，使用带种子 `DeterministicRng`（XorShift32）与完整状态哈希/序列化（`to_dict` / `from_dict`）。
- **零硬编码内容包模式**：唯一注册表 [content/manifest.json](content/manifest.json)，`src/engine/`、`src/gameplay/`、`src/ai_bot/` 中不包含任何角色或地图 ID 分支。
- **统一输入抽象**：键鼠/手柄、Android 多点触控（`TouchControls`）与三档 Bot AI 共用 `VirtualInputFrame`。
- **内容扩展与严格校验**：缺字段/缺资源/越界帧会直接报错（禁止静默兜底）。

## 环境与启动
- **Godot 版本**：Godot 4.8-stable（本机路径：`D:\Antigrivaty\Godot_v4.8\Godot_v4.8-stable_win64.exe`）
- **Python 版本**：Python 3.14（`py` 启动器，依赖 `Pillow`）
- **运行游戏**：
  ```powershell
  & "D:\Antigrivaty\Godot_v4.8\Godot_v4.8-stable_win64.exe" --path .
  ```

## 默认操作
- **P1**：`A/D/S` 移动与下蹲（1P 单机模式兼支持方向键 `←/→/↓`），`W`/`Space` 独立跳跃（1P 兼支持 `↑`），`J` 轻击（L）、`K` 重击（H）、`L` 独立防御（全防高/中/低，仅被破防技击破；后拉 `←` 保持传统高低段防御），`U` 1 费技能（S1）、`I` 2 费技能（S2）、`O` 3 费技能（S3），`Shift` 冲刺（或双击前/后）。
- **基础派生与能量**：`L` 连按 2~3 段、`→+L`、`↓+L`（低位）、可选 `←+L`；`H`、`→+H`（破防/突进）、`↓+H`（对空/击倒）、可选 `←+H`；`Jump+L/H`。默认开局 `1` 点能量（上限 `3` 点，回合间保留，选人界面可切换 `0/1` 点），技能间独立释放。
- **P2 本地双人**：`←/→/↓` 移动、`↑` 跳跃、小键盘 `1` 轻、`2` 重、`3`/`;` 防御、`4` S1、`5` S2、`6` S3、`0`/`'` 冲刺。
- **快捷键**：`F1` 判定框调试视图、`F2` 触控虚拟按键层预览、`Esc` 暂停 / 返回 / 关闭弹窗。

## 管线与自动化校验
```powershell
# 1. 运行美术加工管线（自动识别 raw_assets/ 外部高清/Google Flow 原图）
py scripts/art_pipeline/process_assets.py

# 2. 生成全套 WAV 音效
py scripts/art_pipeline/generate_sfx.py

# 3. 静态内容包校验与零硬编码审计
py tests/validate_content.py

# 4. Godot 资源导入
& "D:\Antigrivaty\Godot_v4.8\Godot_v4.8-stable_win64_console.exe" --headless --path . --import

# 5. 无头自动化回归测试
& "D:\Antigrivaty\Godot_v4.8\Godot_v4.8-stable_win64_console.exe" --headless --path . --script res://tests/run_headless_tests.gd
```

## 导出 Windows `.exe`
1. 在 Godot 4.8 编辑器 `编辑器 -> 管理导出模板` 安装 4.8 模板；
2. 使用仓库根目录 [export_presets.cfg](export_presets.cfg) 的 `Windows Desktop` 预设导出至 `build/RiftClash.exe`。

## 文档索引
- 架构协作规范：[AGENTS.md](AGENTS.md)
- 总体规划框架：[PLAN.md](PLAN.md)
- 垂直切片设计：[docs/design/vertical_slice_design.md](docs/design/vertical_slice_design.md)
- 内容包契约：[docs/design/content_schema.md](docs/design/content_schema.md)
- 外部生图提示词：[raw_assets/prompts.md](raw_assets/prompts.md)
