#!/bin/sh
# stage0 回归：tests/cases/NAME.ael 编出来跑一遍，stdout 和 NAME.out 逐字节比
#
#   sh tests/run.sh          # 全部跑；缺 aelirc 会先 build
#   sh tests/run.sh -v       # 打印每个用例
# 单文件写盘上限 128MiB：防止自旋/失控输出把磁盘写爆（单位 512B 块）
ulimit -f 262144 2>/dev/null || true
set -u
cd "$(dirname "$0")/.."

VERBOSE=0
[ "${1:-}" = "-v" ] && VERBOSE=1

[ -x ./aelirc ] || sh build.sh || exit 1

TMP=/tmp/aelir_s0_tests
rm -rf "$TMP"; mkdir -p "$TMP"

pass=0; fail=0; bad_names=""
ok()  { pass=$((pass+1)); [ $VERBOSE -eq 1 ] && printf '  ✓ %s\n' "$1"; return 0; }
bad() { fail=$((fail+1)); bad_names="$bad_names $1"; printf '  ✗ %s\n' "$1"; return 0; }

for src in tests/cases/*.ael; do
    name=$(basename "$src" .ael)
    want="tests/cases/$name.out"
    [ -f "$want" ] || { bad "$name(缺 .out)"; continue; }

    if ! ./aelirc "$src" "$TMP/$name.s" >"$TMP/$name.log" 2>&1; then
        bad "$name(编译)"; sed -n '1,3p' "$TMP/$name.log"; continue
    fi

    if ! clang -o "$TMP/$name" "$TMP/$name.s" runtime.s 2>"$TMP/$name.clang"; then
        bad "$name(汇编/链接)"; sed -n '1,3p' "$TMP/$name.clang"; continue
    fi

    got=$("$TMP/$name" 2>&1)
    if [ "$got" = "$(cat "$want")" ]; then
        ok "$name"
    else
        bad "$name(输出)"
        printf '    期望 [%s]\n    实得 [%s]\n' "$(cat "$want")" "$got"
    fi
done

printf '\nstage0：%d 通过 / %d 失败\n' "$pass" "$fail"
[ $fail -eq 0 ] || { printf '失败用例：%s\n' "$bad_names"; exit 1; }
