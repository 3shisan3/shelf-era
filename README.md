# 货架纪元（Shelf Era）

自动化仓储调度模拟：规划货架与拣货站，调度 AGV 机器人完成订单，扩建你的智能仓库。

> 项目 ID：`shelf-era` · C 轨大型长周期项目 · 技术栈：Godot 4.7.2 + GDScript（2D / gl_compatibility / Web nothreads 导出）

## 玩法

- **目标**：合理规划网格仓库布局，调度 AGV 机器人高效完成源源不断的出入库订单，赚取金币并扩建智能仓库。
- **核心循环**：在网格上摆放货架、拣货站、充电桩 → 购买 AGV 机器人 → 订单生成 → AGV 通过 A* 寻路从入库口/货架取货并送达出库口 → 结算金币继续扩张。
- **失败条件**：订单超时累计达到上限，或仓库资金链断裂（金币 < 0 且无力履约）即触发本局结束，可一键重开。
- **主要系统**：数据驱动网格地图、A* 网格寻路与调度、MultiMesh 批量实体渲染、订单队列与倒计时、基础经济与设备建造。

## 操作

| 输入 | 行为 |
|---|---|
| `W / A / S / D` 或方向键 | 平移仓库镜头 |
| 鼠标中键拖拽 | 拖拽平移镜头 |
| 鼠标滚轮 | 缩放镜头 |
| 鼠标左键 | 在网格放置当前选中的设施（货架 / 拣货站 / 充电桩） |
| 鼠标右键 | 拆除鼠标所在格的可拆除设施（返还部分金币） |
| 数字键 `1 / 2 / 3 / 4 / 5 / 6` | 货架 / 拣货站 / 充电桩 / 传送带 / 分拣口 / 检视模式 |
| `R` / `Q` / `E` | 旋转传送带、分拣口铺设方向 |
| `B` / `N` / `V` | 购买标准 AGV / 高速轻量 AGV / 重载托盘车 |
| `Z` / `X` / `C` | 购买高速穿梭车 / 协作拣货臂车 / 自动补货堆垛机 |
| `U` | 设备升级与仓储扩建面板 |
| `K` | 科技树研发面板（4 分支 12 项） |
| `J` | 成就与里程碑面板（19 项，达成弹窗 + 持久记录） |
| `P` | 选择游戏模式（标准经营 / 无尽模式 / 限时冲榜） |
| `T` | 运营统计与收支账本 |
| `H` | 通道热力视图 |
| `G` | 切换仓库地图 |
| `S` | 存档 / 读档面板（手动存档、读档、自动存档开关） |
| `Space` | 暂停 / 恢复模拟（带暂停遮罩） |
| `F` / `Tab` | 切换 `1x / 2x` 模拟倍速 |
| `O` | 折叠 / 展开右侧订单面板 |
| `M` | 静音 / 取消静音音效 |
| `R`（失败后）或点击按钮 | 重开本局 |

## 新手引导与提示

- 首次进入（且没有旧存档）自动开启 5 步交互引导：建货架 → 买机器人 → 关注订单 → 首单送达 → 查看统计；可随时跳过，暂停菜单可重看，完成/跳过状态持久化到 `user://tutorial.json`（Web 为 IndexedDB），旧存档不会重复弹出。
- 底部建筑按钮、6 种 AGV 购买按钮、升级/科技/统计等按钮均带悬停属性提示（名称、价格、速度/载重、作用）；检视模式悬停地块可查看建筑库存、码头进度、在途货物与机器人电量/任务。
- 点击右侧订单卡片可标记「★优先」，调度器会为该单增加 10 点优先级（同时只保留一张优先单）。

## 压测与平衡回归

- 压测场景：Web 构建打开 `?stress=1&stress_agvs=500&stress_cargo=1500`，生成 2000 个 AGV + 传送带在途货物实体；`?stress_offscreen=1` 用于隔离填充率测试。
- `tools/perf_check.py`：Playwright 采样 fps/P95/最低 fps/draw calls/JS heap；`--gpu` 启用硬件 WebGL2。
- `scripts/balance_regression.gd`：4 套自动运营策略各跑 600 模拟秒，输出早/中/后期出单与破产/超时检查。

## 数据驱动配置（`data/`）

- `data/config.json`：主入口与经济参数，指向各外部配置表
- `data/buildings.json`：建筑费用、容量与可通行性
- `data/agvs.json`：6 种 AGV 的价格、移速、载重、能耗、专精角色与上限
- `data/orders.json`：8 类订单（普通/加急/大宗/温控/尊享 VIP/夜间预约/退货入库/跨仓调拨）权重、时限、奖惩、图标与 SKU 列表
- `data/upgrades.json`：货架扩容 / 拣货提速 / AGV 提速 / 电池扩容的等级与成本曲线
- `data/events.json`：大促爆单潮 / 检修禁行 / 急单冲刺的周期、时长与结算奖励
- `data/tech.json`：4 大分支 12 项科技的研发成本、前置关系与即时增益
- `data/achievements.json`：5 类 19 项成就的名称、条件统计键、目标值与图标
- `data/difficulty.json`：营业日长度、递增曲线与 3 种游戏模式（标准/无尽/限时冲榜）参数
- `data/maps/*.json`：4 张仓库地图的尺寸、码头、初始设施、立柱障碍与扩建区布局

## 目录结构

```text
shelf-era/
├─ project.godot            # Godot 项目配置（gl_compatibility / 输入映射 / 主场景）
├─ export_presets.cfg       # Web 与 Windows Desktop 导出预设
├─ scenes/main.tscn         # 唯一主场景（节点树 + 脚本挂载）
├─ scripts/                 # GDScript：main.gd 交互/HUD，simulation.gd 模拟内核，
│                           # warehouse_grid.gd 网格与 A*，warehouse_view.gd 渲染，
│                           # save_manager.gd 存档，tutorial_manager.gd 引导，
│                           # achievement_manager.gd 成就，config_loader.gd 配置加载，
│                           # headless_self_check.gd / balance_regression.gd 自检与回归
├─ data/                    # JSON 数据表：config/buildings/agvs/orders/upgrades/
│                           # events/tech/achievements/difficulty + maps/*.json（4 张地图）
├─ assets/                  # vendor 进仓库的第三方素材（Kenney CC0 + Noto Sans SC 子集 OFL）
│  ├─ sprites/  ui/  audio/  fonts/
├─ tools/                   # 本地验收脚本：smoke_interactive.py / tutorial_check.py /
│                           # perf_check.py / subset_font.py（不导出进游戏）
├─ docs/                    # Web 导出产物（GitHub Pages 源，提交仓库）
└─ artifacts/               # Windows 桌面导出产物（本地生成，不提交仓库）
```

## 构建与导出（Godot 4.7.2）

### 通用准备

```powershell
# 导入资产（首次或新增资源后）
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\shelf-era" --import
```

### Web 构建（线上产物）

```powershell
# 1. 本地 headless 启动自检（退出码 0、无脚本错误）
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\shelf-era" --quit-after 300

# 2. 仓库逻辑、6 机器人/8 订单/地图可达性/升级/事件/科技树/成就/难度模式 Headless 自检
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\shelf-era" --script res://scripts/headless_self_check.gd

# 3. Web 导出（nothreads / gl_compatibility，输出到 docs/）
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\shelf-era" --export-release "Web"
```

- 导出模板：`%APPDATA%\Godot\export_templates\4.7.2.stable\`（需 `web_nothreads_release.zip` 等 8 个 web 包）。
- `docs/` 需保留空文件 `.gdignore`，避免二次 `--import` 回扫导出产物。

### Windows 桌面构建（本地产物，不提交仓库）

```powershell
# 前置：导出模板目录需有 windows_release_x86_64.exe 与 windows_debug_x86_64.exe
#（从官方 Godot_v4.7.2-stable_export_templates.tpz 解包取得，version.txt 保持不动）

# 导出 64-bit release（嵌入 pck；输出到 artifacts/，已被 .gitignore 忽略）
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\shelf-era" --export-release "Windows Desktop" "E:\Dev\Games\shelf-era\artifacts\shelf-era.exe"

# 冒烟：启动后观察主菜单 ≤10 秒出现，短时运行不崩
& "E:\Dev\Games\shelf-era\artifacts\shelf-era.exe" --quit-after 300
```

### 本地验收脚本

```powershell
# 4. 新手引导 5 步 Playwright 走查（0 报错 + 完成状态）
python "E:\Dev\Games\shelf-era\tools\tutorial_check.py" --docs "E:\Dev\Games\shelf-era\docs" --screenshot "E:\Dev\Games\ops\evidence\shelf-era-guide.png"

# 5. 2000 实体压测（60 秒采样，硬件 WebGL2）
python "E:\Dev\Games\shelf-era\tools\perf_check.py" --docs "E:\Dev\Games\shelf-era\docs" --screenshot "E:\Dev\Games\ops\evidence\shelf-era-perf.png" --out "E:\Dev\Games\ops\evidence\shelf-era-perf.txt" --duration 60 --gpu

# 6. 数值平衡自动回归（4 策略 × 600 模拟秒）
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\shelf-era" --script res://scripts/balance_regression.gd -- "E:\Dev\Games\ops\evidence\shelf-era-balance.json"

# 7. 本地 HTTP + Playwright 交互冒烟与截图（建造/买车/升级/科技/成就/模式/事件 + 0 报错校验）
python "E:\Dev\Games\shelf-era\tools\smoke_interactive.py" --docs "E:\Dev\Games\shelf-era\docs" --screenshot "E:\Dev\Games\ops\evidence\shelf-era-20261208-1820.png" --ach-screenshot "E:\Dev\Games\ops\evidence\shelf-era-ach.png" --mode-screenshot "E:\Dev\Games\ops\evidence\shelf-era-mode.png"
```

- 引擎：Godot 4.7.2（工具链登记见 `E:\Dev\Games\ops\toolchain.json`）
- 线上：https://3shisan3.github.io/shelf-era/
- 健康检查：在 `E:\Dev\Games` 下运行 `python ops\check_health.py`

## 许可

代码采用 MIT 许可证（见 [LICENSE](LICENSE)），完整代码与素材许可清单见 [LICENSES.md](LICENSES.md)。
