# 许可清单（LICENSES）

本项目原创代码采用 **MIT** 许可证（见仓库根目录 `LICENSE`）；第三方视觉、音效与字体素材全部源自三轨共享素材库 `E:\Dev\Assets\`，均为白名单 **CC0 1.0** 或 **SIL OFL 1.1** 许可，已 vendor 复制（字体经字形子集化）至本项目 `assets/` 随仓库发布，无外部 CDN 或运行时外链。

## 代码与引擎

| 组件 | 来源 | 作者 | 许可证 | 可商用 | 备注 |
|---|---|---|---|---|---|
| 项目脚本、场景与配置（`scripts/`、`scenes/`、`data/`、`tools/`、`icon.svg`） | 原创 | shelf-era | MIT | 是 | 见仓库根目录 `LICENSE` |
| 游戏引擎运行时（Godot Engine 4.7.2） | https://godotengine.org/ | Godot Engine contributors | MIT | 是 | 官方预编译发布包与 Web nothreads 导出模板 |

## 第三方素材包汇总

| Pack ID | 名称 | 作者 | 来源 URL | 许可证 | 需署名 | 用途 |
|---|---|---|---|---|---|---|
| `kenney-sokoban` | Kenney Sokoban | Kenney | https://kenney.nl/assets/sokoban | CC0 | 否 | 仓库地面、墙体、货架底板、码头地垫、各色货物箱与金币图标 |
| `kenney-sci-fi-rts` | Kenney Sci-Fi RTS | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 | 否 | 入库/出库码头建筑、拣货站、充电桩与 AGV 搬运机器人 |
| `kenney-ui-pack` | Kenney UI Pack | Kenney | https://kenney.nl/assets/ui-pack | CC0 | 否 | HUD 面板、按钮、进度条与方向箭头 |
| `kenney-game-icons` | Kenney Game Icons | Kenney | https://kenney.nl/assets/game-icons | CC0 | 否 | HUD 状态栏、倍速/暂停/静音/折叠/重开图标 |
| `kenney-interface-sounds` | Kenney Interface Sounds | Kenney | https://kenney.nl/assets/interface-sounds | CC0 | 否 | 建造、拆除、买车、交单、超时、报错、点击与结束音效 |
| `noto-sans-sc-medium` | Noto Sans SC Medium | Google / Adobe (Noto CJK Project) | https://github.com/notofonts/noto-cjk/raw/main/Sans/SubsetOTF/SC/NotoSansSC-Medium.otf | OFL | 是 | 简体中文 UI 内嵌子集字体（保留 SIL OFL 1.1 许可声明 `assets/fonts/OFL.txt`） |

## 第三方文件逐项清单

### 精灵图（`assets/sprites/`）

| 文件 | 来源 Pack 与原始路径 | 作者 | 来源 URL | 许可证 |
|---|---|---|---|---|
| `assets/sprites/floor_tile.png` | `kenney-sokoban` / `PNG/Retina/Ground/ground_04.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/floor_aisle.png` | `kenney-sokoban` / `PNG/Retina/Ground/ground_01.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/wall_tile.png` | `kenney-sokoban` / `PNG/Retina/Blocks/block_07.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/shelf_base.png` | `kenney-sokoban` / `PNG/Retina/Crates/crate_11.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/shelf_brackets.png` | `kenney-sokoban` / `PNG/Retina/Environment/environment_06.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/pad_inbound.png` | `kenney-sokoban` / `PNG/Retina/Environment/environment_07.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/pad_outbound.png` | `kenney-sokoban` / `PNG/Retina/Environment/environment_01.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/pad_charger.png` | `kenney-sokoban` / `PNG/Retina/Environment/environment_09.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/pad_pick.png` | `kenney-sokoban` / `PNG/Retina/Environment/environment_13.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/crate_neutral.png` | `kenney-sokoban` / `PNG/Retina/Crates/crate_06.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/crate_elec.png` | `kenney-sokoban` / `PNG/Retina/Crates/crate_04.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/crate_pack.png` | `kenney-sokoban` / `PNG/Retina/Crates/crate_02.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/crate_part.png` | `kenney-sokoban` / `PNG/Retina/Crates/crate_05.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/crate_med.png` | `kenney-sokoban` / `PNG/Retina/Crates/crate_03.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/icon_coin.png` | `kenney-sokoban` / `PNG/Retina/Environment/environment_11.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/dock_inbound.png` | `kenney-sci-fi-rts` / `PNG/Retina/Structure/scifiStructure_05.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/dock_outbound.png` | `kenney-sci-fi-rts` / `PNG/Retina/Structure/scifiStructure_06.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/pick_station.png` | `kenney-sci-fi-rts` / `PNG/Retina/Structure/scifiStructure_11.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/charger_coil.png` | `kenney-sci-fi-rts` / `PNG/Retina/Structure/scifiStructure_16.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/agv_carrier.png` | `kenney-sci-fi-rts` / `PNG/Retina/Unit/scifiUnit_42.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/agv_icon.png` | `kenney-sci-fi-rts` / `PNG/Retina/Unit/scifiUnit_18.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/agv_standard.png` | `kenney-sci-fi-rts` / `PNG/Retina/Unit/scifiUnit_18.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/agv_fast.png` | `kenney-sci-fi-rts` / `PNG/Retina/Unit/scifiUnit_05.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/agv_heavy.png` | `kenney-sci-fi-rts` / `PNG/Retina/Unit/scifiUnit_33.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/agv_shuttle.png` | `kenney-sci-fi-rts` / `PNG/Retina/Unit/scifiUnit_42.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/agv_picker.png` | `kenney-sci-fi-rts` / `PNG/Retina/Unit/scifiUnit_20.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/agv_restocker.png` | `kenney-sci-fi-rts` / `PNG/Retina/Unit/scifiUnit_46.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/conveyor_track.png` | `kenney-sci-fi-rts` / `PNG/Retina/Structure/scifiStructure_07.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/sorter_hub.png` | `kenney-sci-fi-rts` / `PNG/Retina/Structure/scifiStructure_04.png` | Kenney | https://kenney.nl/assets/sci-fi-rts | CC0 |
| `assets/sprites/pad_conveyor.png` | `kenney-sokoban` / `PNG/Retina/Environment/environment_15.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/pad_sorter.png` | `kenney-sokoban` / `PNG/Retina/Environment/environment_04.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/floor_locked.png` | `kenney-sokoban` / `PNG/Retina/Ground/ground_05.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |
| `assets/sprites/hazard_block.png` | `kenney-sokoban` / `PNG/Retina/Blocks/block_08.png` | Kenney | https://kenney.nl/assets/sokoban | CC0 |

### UI 贴图与图标（`assets/ui/`）

| 文件 | 来源 Pack 与原始路径 | 作者 | 来源 URL | 许可证 |
|---|---|---|---|---|
| `assets/ui/panel_flat.png` | `kenney-ui-pack` / `PNG/Grey/Double/button_rectangle_flat.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/panel_border.png` | `kenney-ui-pack` / `PNG/Extra/Double/input_outline_rectangle.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/btn_grey.png` | `kenney-ui-pack` / `PNG/Grey/Double/button_rectangle_depth_flat.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/btn_blue.png` | `kenney-ui-pack` / `PNG/Blue/Double/button_rectangle_depth_flat.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/btn_green.png` | `kenney-ui-pack` / `PNG/Green/Double/button_rectangle_depth_flat.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/btn_yellow.png` | `kenney-ui-pack` / `PNG/Yellow/Double/button_rectangle_depth_flat.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/btn_red.png` | `kenney-ui-pack` / `PNG/Red/Double/button_rectangle_depth_flat.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/bar_bg.png` | `kenney-ui-pack` / `PNG/Grey/Double/slide_horizontal_grey.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/bar_green.png` | `kenney-ui-pack` / `PNG/Green/Double/slide_horizontal_color.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/bar_red.png` | `kenney-ui-pack` / `PNG/Red/Double/slide_horizontal_color.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/bar_yellow.png` | `kenney-ui-pack` / `PNG/Yellow/Double/slide_horizontal_color.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/arrow_blue_e.png` | `kenney-ui-pack` / `PNG/Blue/Default/arrow_basic_e_small.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/arrow_green_e.png` | `kenney-ui-pack` / `PNG/Green/Default/arrow_basic_e_small.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/arrow_yellow_e.png` | `kenney-ui-pack` / `PNG/Yellow/Default/arrow_basic_e_small.png` | Kenney | https://kenney.nl/assets/ui-pack | CC0 |
| `assets/ui/ico_pause.png` | `kenney-game-icons` / `PNG/White/1x/pause.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_play.png` | `kenney-game-icons` / `PNG/White/1x/forward.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_fast.png` | `kenney-game-icons` / `PNG/White/1x/fastForward.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_restart.png` | `kenney-game-icons` / `PNG/White/1x/return.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_audio_on.png` | `kenney-game-icons` / `PNG/White/1x/audioOn.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_audio_off.png` | `kenney-game-icons` / `PNG/White/1x/audioOff.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_check.png` | `kenney-game-icons` / `PNG/White/1x/checkmark.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_warning.png` | `kenney-game-icons` / `PNG/White/1x/warning.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_list.png` | `kenney-game-icons` / `PNG/White/1x/menuList.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_down.png` | `kenney-game-icons` / `PNG/White/1x/down.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_up.png` | `kenney-game-icons` / `PNG/White/1x/up.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_wrench.png` | `kenney-game-icons` / `PNG/White/1x/wrench.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_info.png` | `kenney-game-icons` / `PNG/White/1x/information.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_power.png` | `kenney-game-icons` / `PNG/White/1x/power.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_stats.png` | `kenney-game-icons` / `PNG/White/1x/barsVertical.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_sorter.png` | `kenney-game-icons` / `PNG/White/1x/share2.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_upgrade.png` | `kenney-game-icons` / `PNG/White/1x/gear.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_locked.png` | `kenney-game-icons` / `PNG/White/1x/locked.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_unlocked.png` | `kenney-game-icons` / `PNG/White/1x/unlocked.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_expand.png` | `kenney-game-icons` / `PNG/White/1x/larger.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_star.png` | `kenney-game-icons` / `PNG/White/1x/star.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_rush.png` | `kenney-game-icons` / `PNG/White/1x/exclamation.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_bulk.png` | `kenney-game-icons` / `PNG/White/1x/basket.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_event_win.png` | `kenney-game-icons` / `PNG/White/1x/trophy.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_vip.png` | `kenney-game-icons` / `PNG/White/1x/medal1.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_night.png` | `kenney-game-icons` / `PNG/White/1x/target.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_return.png` | `kenney-game-icons` / `PNG/White/1x/return.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |
| `assets/ui/ico_transfer.png` | `kenney-game-icons` / `PNG/White/1x/share1.png` | Kenney | https://kenney.nl/assets/game-icons | CC0 |

### 音效（`assets/audio/`）

| 文件 | 来源 Pack 与原始路径 | 作者 | 来源 URL | 许可证 |
|---|---|---|---|---|
| `assets/audio/sfx_build.ogg` | `kenney-interface-sounds` / `Audio/confirmation_001.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_demolish.ogg` | `kenney-interface-sounds` / `Audio/drop_002.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_buy_agv.ogg` | `kenney-interface-sounds` / `Audio/maximize_004.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_deliver.ogg` | `kenney-interface-sounds` / `Audio/confirmation_003.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_timeout.ogg` | `kenney-interface-sounds` / `Audio/error_004.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_error.ogg` | `kenney-interface-sounds` / `Audio/error_001.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_click.ogg` | `kenney-interface-sounds` / `Audio/click_002.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_toggle.ogg` | `kenney-interface-sounds` / `Audio/switch_002.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_gameover.ogg` | `kenney-interface-sounds` / `Audio/minimize_006.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_charge.ogg` | `kenney-interface-sounds` / `Audio/maximize_006.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_low_battery.ogg` | `kenney-interface-sounds` / `Audio/error_006.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_upgrade.ogg` | `kenney-interface-sounds` / `Audio/confirmation_002.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_event_warn.ogg` | `kenney-interface-sounds` / `Audio/bong_001.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_event_reward.ogg` | `kenney-interface-sounds` / `Audio/maximize_008.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |
| `assets/audio/sfx_order.ogg` | `kenney-interface-sounds` / `Audio/confirmation_004.ogg` | Kenney | https://kenney.nl/assets/interface-sounds | CC0 |

### 字体（`assets/fonts/`）

| 文件 | 来源 Pack 与说明 | 作者 | 来源 URL | 许可证 |
|---|---|---|---|---|
| `assets/fonts/NotoSansSC-Subset.otf` | `noto-sans-sc-medium` / `NotoSansSC-Medium.otf`（经 `tools/subset_font.py` 子集化保留 662 个项目字形） | Google / Adobe (Noto CJK Project) | https://github.com/notofonts/noto-cjk/raw/main/Sans/SubsetOTF/SC/NotoSansSC-Medium.otf | OFL |
| `assets/fonts/OFL.txt` | SIL Open Font License 1.1 全文声明 | SIL International / Google Fonts | https://github.com/google/fonts/raw/main/ofl/notosanssc/OFL.txt | OFL |

## 发布前检查

- [x] 每项代码与 72 个第三方素材/字体文件均可追溯作者、来源 URL 与许可证
- [x] 全部第三方素材均为白名单 CC0 1.0 / SIL OFL 1.1 许可，无 GPL / CC-BY-SA / NC / ND / 来源不明资源
- [x] `LICENSE`（MIT）与 `assets/fonts/OFL.txt`（SIL OFL 1.1）随仓库提交
- [x] 无外部 CDN 与运行时外链
