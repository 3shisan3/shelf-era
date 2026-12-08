# 货架纪元

自动化仓储调度模拟：规划货架与拣货站，调度 AGV 机器人完成订单，扩建你的智能仓库

> 项目 ID：`shelf-era` · C 轨大型长周期项目 · 技术栈：Godot 4.7.2 + GDScript（2D / gl_compatibility / Web nothreads 导出）

## 玩法

- 目标：
- 核心循环：
- 失败/胜利条件：
- 主要系统：

## 操作

| 输入 | 行为 |
|---|---|
| 方向键 / WASD | |
| 鼠标 / 触摸 | |
| Esc | 暂停 |

## 构建与导出

```bash
# 本地 headless 自检
godot --headless --path . --quit

# Web 导出（产物提交到 docs/，Pages 源为 main + /docs）
godot --headless --export-release "Web" docs/index.html
```

- 引擎：Godot 4.7.2（工具链见 `E:\Dev\Games\ops\toolchain.json`）
- 线上：https://3shisan3.github.io/shelf-era/
- 健康检查：在 `E:\Dev\Games` 下运行 `python ops\check_health.py`

## 许可

代码与素材许可清单见 [LICENSES.md](LICENSES.md)。仅接受原创或 MIT / Apache-2.0 / CC0 / CC-BY / OFL 等可商用许可。
