#!/bin/sh
# 编译并运行一个 .ael 程序（stage0 链：aelirc → .s → clang + runtime.s → 可执行）
#
#   ./run.sh examples/arith.ael
#   ./run.sh examples/arith.ael 3 4      # 后面是程序的 argv，会原样传进去
set -e
# 单文件写盘上限 128MiB：防止自旋/失控输出把磁盘写爆（单位 512B 块）
ulimit -f 262144 2>/dev/null || true
cd "$(dirname "$0")"

[ -f "$1" ] || { echo "用法：./run.sh file.ael [args…]" >&2; exit 2; }
[ -x ./aelirc ] || sh build.sh

src=$1; shift
name=$(basename "$src" .ael)
out=/tmp/aelir_s0_$name
mkdir -p /tmp

./aelirc "$src" "$out.s"
clang -o "$out" "$out.s" runtime.s
exec "$out" "$@"
