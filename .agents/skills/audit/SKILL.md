---
name: audit
description: Use when auditing the current PVZ2 repository: implementation, call chains, dependencies, Git status, docs/TECH_DEBT consistency and risks. Read-only; do not use for external research (use research) or implementation (use implement).
---

# Skill: 项目只读审计

目标：在不修改任何项目文件的前提下，建立可靠认知与改动基线。

## 步骤

1. **工作区现状**
   跑 `git status --short`、`git log --oneline -5`，**以实测为准，先记录再动手**。
   工作区是否有未提交改动是动态事实，见 `docs/PROJECT_STATE.md`，不要在 Skill 里写死。

2. **工程配置**
   读 `project.godot`（以当时内容为准）：4 个 autoload（`Services`、`GameData`、`GameProgress`、
   `AudioManager`）、主场景 `res://scenes/boot.tscn`（启动预热 → 主菜单）、渲染特性、2D 物理层设置。

3. **定位目标系统**
   从入口往下追，不要靠文件名猜：
   - 数据：`script/autoload/game_data.gd` → `script/data/packs.gd` 登记的各域 `*_all.gd` 数据包
     （关卡是 `data/levels/**/*.json`，路径在 `DataPacks.LEVEL_FILES`）；项目内没有 `.tres` 数据文件
   - 生成：`script/factory/entity_factory.gd`
   - 规则：`script/battle/battle_context.gd` → `battle_grid` / `board` / `damage_system`
   - 角色：`script/character/{plant,zombie}/*_base.gd`、`script/character/character_base.gd` → `script/components/*.gd`
   - 表现：`scenes/character/**/*.tscn` → `anim` 子树 + `AnimationPlayer`

4. **三处对照**
   同一个内容在 `assets/`（源）、`scenes/`（结构）、`script/`（逻辑）三处的对应关系；
   任何一处缺失都说明接了一半。

5. **找复用点**
   查 `GameData.has_*`、`script/components/`、`BattleContext` 方法，确认没有现成能力可复用，
   再考虑新增。

6. **基线测试**
   `.\tools\dev.ps1 validate`、`.\tools\dev.ps1 test`，记录 PASS/FAIL 与告警条数。

7. **高风险标记**
   把命中以下任一特征的文件标红：转换器产物、按名字查找的部件名、碰撞形状、
   Launcher/发射口、`visible` 写入点、`queue_free` 直接调用。

## 输出

- 已确认事实（带文件路径）
- 未确认假设（明确写"未验证"）
- 调用关系（文本图即可）
- 风险区域与原因
- 测试基线
- 建议的下一步（最多 3 条）

## 禁止

修改文件、自动格式化、自动导入或重建资源、安装依赖、
把"没检索到"说成"不存在"、把文档描述当成当前事实。
