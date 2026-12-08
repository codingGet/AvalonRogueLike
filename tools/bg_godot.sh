#!/usr/bin/env bash
# 后台运行 Godot（测试 / 截图）：窗口不抢焦点、放在屏幕外，不打扰正在用电脑的人。
# 用法：tools/bg_godot.sh <godot 参数...>   （自动加 --audio-driver Dummy）
# 原理：运行期间临时写 override.cfg（Godot 启动时读取的设置覆盖文件），结束后删除。
cd "$(dirname "$0")/.."
G="${GODOT:-C:/Users/User/AppData/Local/Microsoft/WinGet/Packages/GodotEngine.GodotEngine_Microsoft.Winget.Source_8wekyb3d8bbwe/Godot_v4.7.2-stable_win64_console.exe}"
cat > override.cfg <<'CFG'
[display]

window/size/no_focus=true
window/size/initial_position_type=0
window/size/initial_position=Vector2i(-6000, -6000)
CFG
trap 'rm -f override.cfg' EXIT
"$G" --audio-driver Dummy --position -6000,-6000 "$@"
