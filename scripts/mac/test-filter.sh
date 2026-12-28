#!/bin/bash
# test-filter.sh - macOS 版 `slang test --filter` 冒烟（对应 verify-test-harness.ps1）
#
# 验证 AllInOne 宿主测试链：tests/ 用例收集、独立子进程执行、退出码透传、
# 大小写不敏感子串过滤与“无匹配”语义。
#
# 用例（工程：SLangCore/test/Other/TestHarness）：
#   1) all（无 --filter）：Good PASS + Bad FAIL，汇总 2 total / 1 passed / 1 failed，rc=1
#   2) --filter Good     ：仅 Good，汇总 1/1/0，rc=0
#   3) --filter Bad      ：仅 Bad，汇总 1/0/1，rc=1
#   4) --filter NoSuchCase：none matched，rc=0
#
# 为避免在受 git 跟踪的 TestHarness/ 下生成 export/ 噪声，先把工程复制到临时目录。
#
# 用法: scripts/mac/test-filter.sh [slang可执行文件]
# 环境: SLANG_CLI 可覆盖默认 ../../package/mac-release/slang.bin
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
R="$(cd "$SCRIPT_DIR/../.." && pwd)"
CLI="${1:-${SLANG_CLI:-$R/package/mac-release/slang.bin}}"
SRC="$R/SLangCore/test/Other/TestHarness"

if [[ ! -x "$CLI" ]]; then
  echo "[FAIL] slang CLI 不存在或不可执行: $CLI" >&2
  exit 2
fi
if [[ ! -f "$SRC/TestHarness.jsonc" || ! -d "$SRC/tests" ]]; then
  echo "[FAIL] TestHarness 工程缺失: $SRC" >&2
  exit 2
fi

WORK="$(mktemp -d /tmp/slang-test-filter.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
cp "$SRC/TestHarness.jsonc" "$WORK/"
cp -R "$SRC/tests" "$WORK/tests"
PROJ="$WORK/TestHarness.jsonc"

LOG="/tmp/slang-test-filter-mac.log"
: > "$LOG"

failures=0

# run_case <名称> <期望rc> <期望汇总子串> <必须出现的标记> <不得出现的标记> -- [额外参数...]
run_case() {
  local name="$1" expect_rc="$2" expect_summary="$3" want="$4" forbid="$5"; shift 5
  # 剩余参数以 -- 分隔后原样透传
  local args=()
  if [[ "${1:-}" == "--" ]]; then shift; args=("$@"); fi

  local out rc
  # bash 3.2（macOS 自带）set -u 下空数组 "${args[@]}" 会报 unbound variable，
  # 用 ${args[@]+"${args[@]}"} 兼容空展开。
  out="$("$CLI" test "$PROJ" --no-banner ${args[@]+"${args[@]}"} 2>&1)"
  rc=$?
  {
    echo "===== CASE $name (rc=$rc, expect=$expect_rc, args: ${args[*]:-<all>}) ====="
    echo "$out"
  } >> "$LOG"

  local ok=1
  if [[ "$rc" != "$expect_rc" ]]; then
    echo "[FAIL] $name: rc=$rc (期望 $expect_rc)"; ok=0
  fi
  if [[ -n "$expect_summary" ]] && ! grep -Fq "$expect_summary" <<<"$out"; then
    echo "[FAIL] $name: 缺少汇总 '$expect_summary'"; ok=0
  fi
  if [[ -n "$want" ]] && ! grep -Fq "$want" <<<"$out"; then
    echo "[FAIL] $name: 缺少标记 '$want'"; ok=0
  fi
  if [[ -n "$forbid" ]] && grep -Fq "$forbid" <<<"$out"; then
    echo "[FAIL] $name: 出现不应泄漏的标记 '$forbid'"; ok=0
  fi
  if [[ $ok -eq 1 ]]; then
    echo "[OK]   $name (rc=$rc)"
  else
    failures=$((failures + 1))
  fi
}

run_case "all"  1 "tests: 2 total, 1 passed, 1 failed" "[PASS] Good" "[PASS] NoSuch"
run_case "Good" 0 "tests: 1 total, 1 passed, 0 failed" "[PASS] Good" "[FAIL] Bad" -- --filter Good
run_case "Bad"  1 "tests: 1 total, 0 passed, 1 failed" "[FAIL] Bad"  "[PASS] Good" -- --filter Bad
run_case "nomatch" 0 "none matched" "" "" -- --filter NoSuchCase

echo "完整日志: $LOG"
if [[ $failures -eq 0 ]]; then
  echo "verify-test-filter(mac): PASS"
  exit 0
fi
echo "verify-test-filter(mac): FAIL ($failures 个用例)"
exit 1
