#!/bin/bash
# 用法: run_job.sh "name|ref1,ref2"
line="$1"; name="${line%%|*}"; refs="${line#*|}"
cd /d/AvalonRogueLike
[ -f "art_src/raw/$name.png" ] && { echo "skip $name"; exit 0; }
args=()
IFS=',' read -ra R <<< "$refs"; for r in "${R[@]}"; do args+=(--ref "$r"); done
size=1024x1024
case "$name" in props|props2) size=1536x1024;; bg-menu) size=1536x864;; walk-*|atk-*|die-*|charge-*|ring-*|rage-*) size=1536x768;; esac
node "C:/Users/User/.claude/skills/gpt-image-2/scripts/codex.js" --promptfile "art_src/prompts/$name.md" "${args[@]}" --size $size --image "art_src/raw/$name.png" --model gpt-6.1-sol --timeout 900 > "art_src/raw/$name.log" 2>&1
[ -f "art_src/raw/$name.png" ] && echo "OK $name" || echo "FAIL $name"
