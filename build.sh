#!/bin/sh
# 构建 stage0 编译器：compiler.s（x86-64 汇编）→ ./aelirc
# 只依赖系统 clang（它同时充当汇编器和链接器）
set -e
cd "$(dirname "$0")"

command -v clang >/dev/null 2>&1 || { echo "需要 clang：xcode-select --install" >&2; exit 1; }

clang -o aelirc compiler.s
echo "built: ./aelirc"
