# Avalon · 霓虹地牢

在线试玩（电脑或手机浏览器）：https://codingget.github.io/AvalonRogueLike/

赛博亚瑟王题材的俯视角地牢肉鸽（Godot 4.7）。思路参考抖音视频「用 AI 做肉鸽地牢游戏，7 个开源 SKILL 怎么分工」，
用 `.claude/skills/` 里的 7 个 SKILL 分工实现。

## 运行

用 Godot 4.7 打开本目录（`project.godot`），或命令行：

```powershell
& "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe\Godot_v4.7.2-stable_win64.exe" --path D:\AvalonRogueLike
```

## 操作

| 按键 | 作用 |
|---|---|
| WASD | 移动 |
| 鼠标左键 / J | 主武器（挥砍可弹反敌方飞弹） |
| 鼠标右键 / K | 第二武器 / 技能 |
| 空格 / Shift | 冲刺（短暂无敌） |
| Q | 自动锁定最近的可见敌人 |
| F1 / F2 / F3 | 开关 A* 寻路 AI / 动作手感 / 冷月光影（实机对照） |
| F5 | 显示敌人 A* 路径和状态 |
| F6 | 静音 / 取消静音 |
| Esc | 暂停菜单（继续 / 设置 / 放弃本局，放弃需二次确认）；结算页返回选人 |

切到别的窗口或手机切后台时会自动暂停。

### 手机 / 平板触屏

手机和平板上默认使用触屏操作。电脑接触屏时，第一次触摸自动切换；按键盘或移动鼠标切回键鼠。

| 操作 | 作用 |
|---|---|
| 左半屏任意位置按下拖动 | 浮动摇杆移动（摇杆出现在手指落点，拖出范围底座会跟随） |
| 右下大键 | 主武器：按住连发；不拖动时自动瞄准最近的可见敌人，按住拖动时手动瞄准 |
| 技能键 | 第二武器 / 技能，同样支持拖动瞄准 |
| 冲刺 / 锁定 | 点按 |
| 左半屏双击（点一下再按住） | 朝刚才移动的方向冲刺，第二下直接接着当摇杆 |
| 按住攻击键滑到冲刺键 | 冲刺，手指不离开、攻击不中断 |
| 右上「自动」 | 自动攻击开关（存进设置）：最近的可见敌人进入主武器射程就自动出招，右手只管冲刺和技能 |
| 右上角 Ⅱ / 安卓返回键 | 暂停 |

移动、攻击、冲刺可以同时进行：三根手指各按各的也行，只用两只拇指时靠上面的双击冲刺 / 滑动冲刺 / 自动攻击。
冲刺请求保留 0.15 秒，冷却差一点结束时按下也不会丢。

按钮位置随屏幕比例变化（手机 19.5:9、平板 4:3 都在 `tests/touch_flow.gd` 里测过），判定范围比画出来的圆大 25%。
触屏模式下会临时取消鼠标左右键对攻击/技能的绑定，避免手指点到摇杆时同时触发攻击。
实现见 `scripts/touch_controls.gd`：它只是把手指状态翻译成已有的输入动作，所以角色代码不区分输入来源。

项目已设置横屏（`handheld/orientation`）、关闭返回键退出、移动端渲染器。导出 APK/iOS 需要在 Godot 编辑器里安装导出模板并配置 Android SDK / Xcode（本仓库只包含网页版导出预设）。

网页版（手机浏览器也能玩，自动进入触屏模式）：

```
godot --headless --path . --export-release "Web" build/web/index.html
python tools/web_postprocess.py build/web
```

后处理把 `index.wasm` 拆成两半、`index.pck` 转成 base64 文本（托管平台单文件 ≤32 MiB、不收 .pck），并在 `index.html` 注入加载时还原的代码。网页没有系统中文字体，所以内置了按游戏用字裁剪的 `assets/fonts/ui_cjk.otf`（Noto Sans SC 思源黑体，OFL）；新增中文文本后要重新裁剪字体，否则新字会显示成方块：

```
pyftsubset NotoSansSC-Regular.otf --text-file=chars.txt --output-file=assets/fonts/ui_cjk.otf --layout-features='*'
```

`chars.txt` 是 `scripts/*.gd` 和 `scenes/*.tscn` 里出现过的全部字符加 ASCII。

## 设置

选人界面右侧的「设置」按钮或暂停菜单 → 设置：总音量 / 音乐 / 音效、震屏强度（0 = 不震）、减少闪光
（受击闪白降为淡色调，照顾光敏玩家）。改动即时生效，关闭面板时保存到 `user://settings.cfg`。

## 一局的结构

3 层地牢，每层清空敌人后开启传送门 → 圆桌赐福三选一 → 下一层；第 3 层击败莫德雷德通关。
同一个种子生成同样的地图和刷怪（每层、每种用途独立子种子）。

## 局外成长

进度单独保存在 `user://progress.cfg`，记录圣杯碎片余额、已解锁角色、天赋等级、历史最佳层数和通关次数。
胜利或死亡时结算：每击杀一个普通敌人 +1、每抵达一层 +10（含第一层）、击败 Boss +50、通关额外 +30。
结算页显示本局收入与当前余额，同一局只结算一次。

亚瑟、梅林、莫德雷德、莫甘娜默认解锁。选人卡上显示其余角色的锁和价格（60～150 碎片），选择后可购买；
余额不足时显示差额，锁定角色不能进入地牢。命令行 `--char=角色编号` 可绕过锁定，方便调试。

选人界面的「天赋」提供四条永久成长，每条三级，升级费用依次为 40 / 80 / 120 碎片：

| 天赋 | 每级效果 |
|---|---|
| 圣杯之躯 | 最大生命 +8%（按角色基础生命计算，四舍五入） |
| 王者之刃 | 伤害 +6% |
| 湖中祝福 | 每层开始回复最大生命的 15%（四舍五入，不超过上限） |
| 疾风步 | 冲刺冷却 -8% |

同一天赋的等级效果相加，开局应用；局内赐福继续在此基础上生效。购买立即保存。
所有流程测试使用 `user://progress_test.cfg`，不读写玩家成长存档；成长测试还会备份并恢复原测试存档。

## SKILL 分工

| SKILL | 落在哪里 |
|---|---|
| roguelike | `game.gd` 楼层结构、安全出生、子种子、结算页显示种子 |
| procedural-gen | `dungeon_gen.gd` 房间 + 走廊 + 回路 + 石柱，生成后校验连通性 |
| create-game-assets | Codex 出图 → `tools/process_sprites.py` 抠绿幕、切图、对齐脚底 |
| game-ai | `enemy.gd` 感知 → 状态机 → AStarGrid2D 寻路 → 包抄转向 |
| camera-systems | `cam.gd` 指数平滑、死区、瞄准前瞻、地图边界 |
| game-feel | `fx.gd` 震屏、顿帧、闪白、粒子、伤害数字 |
| shader-programming | `shaders/` 冷月后处理、精灵霓虹描边、头像棋子 |

## 音效与音乐

全部由 `tools/gen_audio.py` 用 numpy/scipy 程序合成（振荡器 + 滤波噪声 + 包络 + 失真 + 混响），
没有使用任何外部素材。27 个音效在 `assets/audio/sfx/`，3 首无缝循环音乐（菜单 / 地牢 / Boss 战）在
`assets/audio/music/`。改音色就改脚本里对应的 `sfx_*` 函数后重新运行：

```powershell
python -I tools/gen_audio.py assets/audio
```

播放由 `scripts/sfx.gd` 管理：SFX / Music 两条总线、24 路播放池、同名音效 45ms 内只响一次、随机音高、
音乐交叉淡入淡出；莫德雷德第一次发现玩家时切换 Boss 战音乐。

敌人、飞弹、Boss、传送门的声音用 `Sfx.play_at(名字, 世界坐标)` 播放（24 路 `AudioStreamPlayer2D`）：
按离镜头中心的距离衰减（1100 像素外听不到），并按左右声像定位，背后偷袭能听出方向。玩家自己的动作和 UI 音仍是无方位的 `Sfx.play`。

## 测试

```powershell
# 地牢生成：500 个种子 × 2 层，校验连通 + 同种子可复现
& "<Godot_console.exe>" --headless --path . --script res://tests/test_dungeon.gd
# 整局流程自动跑通（清怪→传送门→升级→Boss→通关）
& "<Godot_console.exe>" --headless --path . res://scenes/game.tscn -- --char=arthur --seed=42 --autotest
# 局外成长：结算、解锁与天赋扣费/持久化、开局属性、换层回血、两种分辨率的按钮边界与存档隔离
& "<Godot_console.exe>" --headless --path . res://scenes/main_menu.tscn -- --char=arthur --seed=42 --metatest
# 暂停菜单 / 设置存读盘 / 震屏与闪光开关 / 方位音效 / 放弃本局（22 项）
& "<Godot_console.exe>" --headless --path . res://scenes/game.tscn -- --char=arthur --seed=42 --uitest
# 触屏：注入真实触摸事件测摇杆、多指、手动/自动瞄准、按钮、暂停、结算（可加 --resolution 2340x1080 / 2048x1536）
& "<Godot_console.exe>" --path . res://scenes/game.tscn -- --char=arthur --seed=42 --touchtest
# 敌人攻击动作：6 种敌人蓄力时停在举武器的帧、前摇结束挥出、结束回站立图（加 --atkshot=目录 截图）
& "<Godot_console.exe>" --headless --path . res://scenes/game.tscn -- --char=arthur --seed=42 --enemyatktest
# 近战攻击动作：挥砍时切到攻击帧、左右翻转、结束回到站立帧（每个角色跑一次；加 --atkshot=xx.png 在挥出那帧截图）
& "<Godot_console.exe>" --headless --path . res://scenes/game.tscn -- --char=arthur --seed=42 --atktest
```

调试参数还有 `--touch`（直接进入触屏模式）和 `--open=pause|settings`（配合 `--shot` 截菜单图）。

## 素材来源

- `imgAsset/*.webp`：项目原有角色头像。
- `assets/`：由本机 Codex CLI 的图像生成（gpt-image-2，经 `gpt-image-2` SKILL 的 Mode D，模型参数 `gpt-6.1-sol`）
  按 `imgAsset` 头像风格生成，再用 `tools/process_sprites.py` 处理。原图和提示词在 `art_src/`。
  9 个近战角色（亚瑟、高文、兰斯洛特、帕西瓦尔、莫德雷德、堕落兰斯洛特、忠臣、爪牙、刺客）另有 Codex 画的
  4 帧攻击动作（蓄力→挥出→送出→收招，`assets/sprites/chars/*_atk_0..3.png`），挥砍/突刺时武器跟着动；
  由 `python tools/process_sprites.py attack art_src/raw/atk-<id>.png assets/sprites/chars/<id>.png assets/sprites/chars/<id> 4`
  按站立图的像素比例切出，脚的位置和地面线与站立图对齐。
  敌人同样有攻击动作：叛军机兵（举棍→横扫→砸地→收招）、浮游无人机（聚能→蓄满→发射→展开）、
  莫甘娜的幻影（聚气→举手→推掌放咒→收手）是 Codex 新画的（`art_src/prompts/atk-grunt|drone|morgana.md`）；
  暗影刺客、黑骑士、Boss 莫德雷德复用角色的攻击帧。敌人前摇期间停在蓄力帧，玩家能看清什么时候该闪。
  **属于 AI 生成内容**，上架 Steam 等平台时需要在 AI 内容披露中注明。
