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
| 数字键 `1 / 2 / 3 / 4` | 切换选择模式 / 货架 / 拣货站 / 充电桩 |
| `B` 键或点击「购买 AGV」 | 在入库口附近部署一台新的 AGV 机器人 |
| `Space` | 暂停 / 恢复模拟 |
| `R`（失败后）或点击按钮 | 重开本局 |

## 构建与导出（Godot 4.7.2）

```powershell
# 1. 导入资产
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\shelf-era" --import

# 2. 本地 headless 自检（退出码 0、无脚本错误）
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\shelf-era" --quit-after 300

# 3. Web 导出（nothreads / gl_compatibility，输出到 docs/）
& "D:\Dev\Godot\godot.cmd" --headless --path "E:\Dev\Games\shelf-era" --export-release "Web"

# 4. 本地 HTTP + Playwright 无头 Chromium 冒烟与截图
python "E:\Dev\Games\ops\smoke\godot-hello\smoke_check.py" --docs "E:\Dev\Games\shelf-era\docs" --screenshot "E:\Dev\Games\ops\evidence\shelf-era-20261208.png"
```

- 引擎：Godot 4.7.2（工具链登记见 `E:\Dev\Games\ops\toolchain.json`）
- 线上：https://3shisan3.github.io/shelf-era/
- 健康检查：在 `E:\Dev\Games` 下运行 `python ops\check_health.py`

## 许可

代码采用 MIT 许可证（见 [LICENSE](LICENSE)），完整代码与素材许可清单见 [LICENSES.md](LICENSES.md)。
