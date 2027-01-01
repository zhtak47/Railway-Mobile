# 《铁道战争》v1.0 资产署名与许可清单

本工程所有外部素材均严格筛选自 **CC0 1.0**、**CC BY 3.0** 与 **CC BY 4.0** 许可源，不包含任何 GPL / CC BY-SA 传染性资产或原版商业游戏拆包文件。

## 1. 3D 模型与地表贴图

| 资产 | 用途 | 许可 | 署名与来源 | 改动说明 |
| :--- | :--- | :--- | :--- | :--- |
| `mission_oil_tank` | 压力油罐车母模 | CC BY 4.0 | Pressure Tank Car by vinish.dev (https://vinish.dev/free-3d-models/freight-wagons) | 使用 Blender Cycles 工业做旧材质重着色并预渲染为 64 向 2D 图集与独立阴影层 |
| `gravel_stones` / `rusty_metal_02` | 道砟、荒地与弹坑地表基底 | CC0 1.0 | Poly Haven (https://polyhaven.com/license) | 降饱和压暗并与程序化噪声混合裁切为无缝平铺贴图 |
| 其余 11 件第一关单位图集（`assets/sprites/`） | 机车、战斗平车、客车、炮塔、敌军与暗堡 | 自研原创 | 本项目 `tools/blender_factorio_baker/procedural_models.py` 程序化构建并由 Blender 4.2 Cycles 烘焙 | — |
| 5 件静态地图地标（`assets/props/`） | 补给仓库、立式油罐群、东北要塞拱门、野战机库、暗色林带簇 | 自研原创 | 本项目 `tools/blender_factorio_baker/bake_world_props.py` 程序化构建并由 Blender 4.2 Cycles 烘焙 | — |
| 9 枚军工标记与准星图标（`assets/ui/`） | D/P/B 铆钉铭牌、黄铜道岔箭头、屏边预警箭头、火炮准星 | 自研原创 | 程序化超采样绘制 | — |

### 机车扩编

新增 12 款机车。车库侧绘来自本项目用 ImageGen 生成的三张原画，分别为 `ui/depot_steam.png`、`ui/depot_diesel.png` 和 `ui/depot_electric.png`。车库沿用现有炮塔图层，按车身分别定位。局内车体由 `tools/blender_factorio_baker/fleet_models.py` 造型，使用 Blender 烘焙 64 向车身及独立阴影。

原型选择和性能对比参考本机《狂热运输3》的商店图标与车辆数据。工程没有收录该游戏的模型、图标或贴图。参考包、原始数值和本项目定价见《机车扩编记录》（原工程开发资料，未随手机版收录）。

### 车厢扩编

新增 45 款车厢。局内 64 向车身、独立阴影和车库侧视图来自同一套原创程序化模型。建模入口为 `tools/blender_factorio_baker/wagon_models.py`，车库侧视图由 `tools/bake_wagon_elevations.py` 在 Blender 中加入车架、铭牌与侧面细节后独立渲染。车身、阴影及挂点在 `assets/sprites/`，侧视图在 `assets/ui/wagons/`。

车体类别、轮廓及容量对比参考本机《狂热运输3》的车厢数据与图标。原游戏素材未写入工程。车型和参考包见《编组与交付指南》（原工程开发资料，未随手机版收录）。

## 主菜单与整备库主题曲

《出库前》为本项目制作的原创配乐，使用生成式音乐素材、自编器乐声部和 [VSCO 2 Community Edition](https://github.com/sgossner/VSCO-2-CE/tree/52ceb8232052f43e60090dbdccc6eff7d0252ac2) 的 CC0 1.0 乐器采样。游戏使用 `assets/audio/before_departure.ogg`，48 kHz 立体声，整曲循环 3 分 40 秒。

## 2. 第一关音效包（`assets/audio/`）

| 本地文件 | 用途 | 许可 | 原作与署名 | 授权来源 |
| :--- | :--- | :--- | :--- | :--- |
| `train_steam_startup.mp3` | 蒸汽机车起步排气 | CC0 1.0 | relwin — Freesound - d_s478_startupchuff478.wav by relwin | https://freesound.org/people/relwin/sounds/686060/ |
| `train_diesel_loop.mp3` | 机车发动机持续怠速循环 | CC BY 4.0 | WeenyBeany — Freesound - Diesel Locomotive V16 GE Engine Idling (Loop) by WeenyBeany | https://freesound.org/people/WeenyBeany/sounds/773336/ |
| `train_carriage_loop.mp3` | 车厢随车运行轮轨循环 | CC0 1.0 | relwin — Freesound - d_s478_carriagenoise.wav by relwin | https://freesound.org/people/relwin/sounds/686056/ |
| `train_curve_squeal.mp3` | 弯道轮缘摩擦循环 | CC0 1.0 | JotrainG — Freesound - Train Wheels Ringing Around Bend.wav by JotrainG | https://freesound.org/people/JotrainG/sounds/700035/ |
| `train_whistle.wav` | 发车/靠站汽笛 | CC BY 3.0 | "Steam train station departure". Original "steam train horn 01.wav" by "eliasheuninck". Edited by "Wuzzy". License: Creative Commons Attribution 3.0 Unported. | https://raw.githubusercontent.com/OpenTTD/OpenSFX/5ad556bc777dc482b5998368a8e52fbe0f2d5837/src/opensfx.psfo |
| `train_steam_puff.wav` | 蒸汽排气/刹车放气 | CC BY 3.0 | "Steam (of steam engine)". By Janis Lukss. License: Creative Commons Attribution 3.0 Unported. | https://raw.githubusercontent.com/OpenTTD/OpenSFX/5ad556bc777dc482b5998368a8e52fbe0f2d5837/src/opensfx.psfo |
| `switch_throw.ogg` | 道岔钢轨拨动 | CC0 1.0 | Kenney — Impact Sounds / Audio/impactMetal_medium_001.ogg | https://kenney.nl/assets/impact-sounds |
| `couple_clank.ogg` | 车钩重金属接挂 | CC0 1.0 | Kenney — Impact Sounds / Audio/impactMetal_heavy_002.ogg | https://kenney.nl/assets/impact-sounds |
| `armor_hit.ogg` | 车厢装甲受击 | CC0 1.0 | Kenney — Impact Sounds / Audio/impactPlate_heavy_001.ogg | https://kenney.nl/assets/impact-sounds |
| `crossing_bell.wav` | 到站/靠挡限速提示铃 | CC0 1.0 | "Level crossing". Original "RRCrossing.wav" by "Mark_Ian". Edited by "Wuzzy". License: Creative Commons Zero 1.0. | https://raw.githubusercontent.com/OpenTTD/OpenSFX/5ad556bc777dc482b5998368a8e52fbe0f2d5837/src/opensfx.psfo |
| `explosion_heavy.wav` | 目标击毁爆炸 | CC BY 3.0 | "Explosion". By Janis Lukss. License: Creative Commons Attribution 3.0 Unported. | https://raw.githubusercontent.com/OpenTTD/OpenSFX/5ad556bc777dc482b5998368a8e52fbe0f2d5837/src/opensfx.psfo |
| `cannon_fire.wav` | 主炮开火/重击 | CC BY 3.0 | "Big crash". Original "crash.wav" by "sagetyrtle". Edited by Janis Lukss. License: Creative Commons Attribution 3.0 Unported. | https://raw.githubusercontent.com/OpenTTD/OpenSFX/5ad556bc777dc482b5998368a8e52fbe0f2d5837/src/opensfx.psfo |
| `enemy_plane_pass.wav` | 掠袭螺旋桨战机引擎 | CC BY 3.0 | "Propeller plane start". Original "Plane Cessna start stop.wav" by "Cheeseheadburger". Edited by "Wuzzy". License: Creative Commons Attribution 3.0 Unported. | https://raw.githubusercontent.com/OpenTTD/OpenSFX/5ad556bc777dc482b5998368a8e52fbe0f2d5837/src/opensfx.psfo |
| `enemy_engine_loop.wav` | 敌方重型地面车辆循环 | CC BY 3.0 | Engine-loop heavy vehicle/tank — Nayckron with qubodup | https://opengameart.org/content/engine-loop-heavy-vehicletank |

## 阶段 C 敌军图集与战场特效

`assets/sprites/enemy_c01` 至 `enemy_c64` 的本体、投影和 `assets/ui/phase_c_enemies.png` 均来自本工程 Blender 几何模型和材质。建模、方向帧烘焙、整备库高清图及识别海报的生成入口为 `tools/blender_factorio_baker/enemy_models.py`、`bake_enemy_sheets.py`、`enemy_roster.gd`。本机《绝命时刻·终末战争》0.98 贴图仅用于观察色彩、磨损和轮廓处理，未把该模组的贴图、网格、音频或程序写入本项目。

`view/battle/battle_fx.gd` 与 `battle_fog.gdshader` 在运行时绘制战场效果。音效继续使用上表已署名的音轨，本次调整游戏混音。


## 2026-12-12　第一关界面与场景重绘

`assets/field/` 的十张位图为本工程使用内置 imagegen 生成的素材。参考作品仅用于视觉比对。旧版外部贴图的授权记录继续保留。详见《生成描述与素材清单》（原工程开发资料，未随手机版收录）。
