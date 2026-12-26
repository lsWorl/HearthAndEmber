# 《炉火与余烬》开源美术素材致谢与协议清单（CREDITS）

本项目所有外部场景瓦片、道具与 UI 图标均严格选自 **CC0 1.0 Universal（Public Domain）** 协议的开源像素素材，支持个人与商业用途。所有 PNG 资源在 Godot 4.3+ 工程中均配置为 `Nearest` 纹理过滤。

| 素材包名称 | 本地入库路径 | 作者 / 发布者 | 来源 URL | 开源协议 | 用途说明 |
| --- | --- | --- | --- | --- | --- |
| **Kenney Tiny Dungeon** | `assets/tilesets/kenney_tiny_dungeon.png`、`assets/props/forge_anvil.png`、`assets/props/forge_hearth.png`、`assets/props/shop_door.png`、`assets/props/barton_npc.png`、`assets/props/martha_npc.png` | Kenney（Kenney.nl） | 官方主页：https://kenney.nl/assets/tiny-dungeon <br> 直链镜像：https://raw.githubusercontent.com/chaewonkong/tiny_dungeon/main/assets/kenney_tiny-dungeon/Tilemap/tilemap_packed.png | **CC0 1.0 Universal** (Public Domain) | 16×16 石砖墙、打铁熔炉、铁砧、木门、宝箱、长剑、木桶与 NPC 像素占位 |
| **Kenney Roguelike Indoors** | `assets/tilesets/kenney_roguelike_indoors.png`、`assets/props/shop_counter.png`、`assets/props/weapon_rack.png`、`assets/props/hearth_bench.png` | Kenney（Kenney.nl，OpenGameArt 镜像发布者：Riyan010699） | 官方主页：https://kenney.nl/assets/roguelike-indoors <br> OpenGameArt：https://opengameart.org/content/roguelike-indoor-pack | **CC0 1.0 Universal** (Public Domain) | 16×16 室内木地板、地毯、交易柜台、武器货架、书架、炉边长凳与室内装饰（已无损重排为 0px 间距 16×16 网格） |
| **Kenney Tiny Town** | `assets/tilesets/kenney_tiny_town.png` | Kenney（Kenney.nl，OpenGameArt 镜像发布者：food_please） | 官方主页：https://kenney.nl/assets/tiny-town <br> OpenGameArt：https://opengameart.org/content/tiny-town | **CC0 1.0 Universal** (Public Domain) | 16×16 小镇街道、石板路、草地、森林树木、房屋外墙与木栅栏（供 Milestone 2 过渡与 Milestone 3 街道/灰雾森林地图使用） |
| **496 Pixel Art Icons for Medieval/Fantasy RPG** | `assets/icons/hearth_sword.png`、`assets/icons/iron_ore.png`、`assets/icons/mist_herb.png`、`assets/icons/gold_coin.png`、`assets/icons/forge_hammer.png`、`assets/icons/hearth_fire.png`、`assets/icons/warm_bread.png` | Henrik（7Soul1） / OpenGameArt 发布者 MedicineStorm | https://opengameart.org/content/496-pixel-art-icons-for-medievalfantasy-rpg | **CC0 1.0 Universal** (Public Domain) | 32×32 中世纪奇幻 RPG 道具图标（无名铁剑、铁矿石、雾叶草、金币、锻造锤、炉火、烤面包） |
| **工程内程序化临时像素占位** | `assets/icons/tea_cup.png`、`assets/sprites/elina_placeholder_sheet.png` | 项目工程自动生成（Pillow） | 本仓库内部生成 | **CC0 1.0 Universal** (项目自有占位) | 16×16 热茶杯图标与 4×4 艾琳占位雪碧图（主角色雪碧图现已由 `raw_assets/` 清洗替换） |

## 开源背景音乐（BGM）与 16-bit 合成音效（SFX）

| 音频名称 | 本地入库路径 | 作者 / 发布者 | 来源 URL | 开源协议 | 用途说明 |
| --- | --- | --- | --- | --- | --- |
| **Town Theme RPG** | `assets/audio/bgm/bgm_shop.ogg` | Bonsaiheldin / cynicmusic（OpenGameArt） | https://opengameart.org/content/town-theme-rpg | **CC0 1.0 Universal** (Public Domain) | 暖炉武器铺（`WeaponShop`）日常经营循环 BGM |
| **Meadow Thoughts** | `assets/audio/bgm/bgm_town.ogg` | Écrivain / mishonis（OpenGameArt） | https://opengameart.org/content/meadow-thoughts | **CC0 1.0 Universal** (Public Domain) | 灰雾镇街道（`town_street`）黄昏/雨夜过渡循环 BGM |
| **Dark Forest Theme** | `assets/audio/bgm/bgm_forest.ogg` | cynicmusic / josepharaoh99（OpenGameArt） | https://opengameart.org/content/dark-forest-theme | **CC0 1.0 Universal** (Public Domain) | 灰雾森林（`MistyForest` / `graywood`）探索与战斗循环 BGM |
| **16-bit 复古基础音效包（8 枚 WAV）** | `assets/audio/sfx/{ui_click,typewriter_tick,forge_clang,forge_thud,sword_swing,hit_impact,footstep,time_rewind}.wav` | 本项目脚本 `tools/gen_retro_sfx.py` 合成 | 本仓库内部生成（NumPy 16-bit PCM WAV） | **CC0 1.0 Universal** (项目自有) | 按钮点击、打字机滴答、打铁清脆叮响/闷响、挥剑、受击、脚步与时间倒流低频音效 |

> 注：角色高清像素立绘（`assets/portraits/`）及后续剧情 CG（`assets/cg/`）由项目主创单独提供，不在上述第三方素材范围内。
