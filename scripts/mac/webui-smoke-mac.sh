#!/bin/bash
# webui-smoke-mac.sh — P4-5 WebUIExamples 分层冒烟（mac arm64，2026-12-28）
#
# L0（默认）：启动 WebUIExamples.sp 启动菜单 → lsof 取 webui 内嵌 HTTP 端口
#   → curl 首页断言 9 个按钮 handler（run_minimal … run_editor）+ Exit All。
#   只验证“进程起来 + 窗口 HTML 被服务 + 9 示例入口齐全”，不自动点击 GUI。
# L1（WEBUI_FULL=1）：改跑 WebUITest.sp，轮询日志哨兵
#   `=== pass=26 fail=0 ===` 与 `RESULT: PASS`（完整 26 项 JS/桥用例）。
#
# 注意：
# - CWD 必须是 WebUIExamples 源码目录（www_serve/www_editor/www_react 为相对路径）。
# - GUI 事件循环在无交互时不会自行退出；断言完成后脚本主动 kill 进程。
# - 日志：/tmp/webui-smoke-mac.log（L0）或 /tmp/webuitest-mac.log（L1）。
#
# 用法:
#   bash SlangAllInOne/scripts/mac/webui-smoke-mac.sh
#   WEBUI_FULL=1 bash SlangAllInOne/scripts/mac/webui-smoke-mac.sh
set -u

# 非交互 Shell 的 PATH 可能缺 /usr/bin（curl/head），显式补齐
export PATH="/usr/bin:/bin:/usr/sbin:/sbin:${PATH:-}"

R="/Users/mobao/fkcode/sl-l/SlangAllInOne"
CLI="${SLANG_CLI:-$R/package/mac-release/slang.bin}"
EX_DIR="$R/SLangCore/test/Other/WebUIExamples"
TEST_DIR="$R/SLangCore/test/Other/WebUITest"

if [[ ! -x "$CLI" ]]; then echo "[FAIL] slang.bin 不存在: $CLI" >&2; exit 2; fi

cleanup() {
  if [[ -n "${APP_PID:-}" ]] && kill -0 "$APP_PID" 2>/dev/null; then
    kill -TERM "$APP_PID" 2>/dev/null || true
    sleep 1
    kill -KILL "$APP_PID" 2>/dev/null || true
  fi
}
trap cleanup EXIT

if [[ "${WEBUI_FULL:-0}" == "1" ]]; then
  LOG="/tmp/webuitest-mac.log"
  : > "$LOG"
  echo "== L1 WebUITest 26 项哨兵模式"
  cd "$TEST_DIR" || exit 2
  "$CLI" WebUITest.sp --no-banner >"$LOG" 2>&1 &
  APP_PID=$!
  echo "pid=$APP_PID log=$LOG"
  ok=0
  for _ in $(seq 1 120); do
    if grep -q "=== pass=26 fail=0 ===" "$LOG" && grep -q "RESULT: PASS" "$LOG"; then ok=1; break; fi
    if ! kill -0 "$APP_PID" 2>/dev/null; then echo "[FAIL] 进程提前退出 rc 见日志"; break; fi
    sleep 2
  done
  if [[ $ok -eq 1 ]]; then
    echo "[PASS] WebUITest: pass=26 fail=0 + RESULT: PASS"
    exit 0
  fi
  echo "[FAIL] 未取到 26/0 哨兵；日志尾部："
  tail -25 "$LOG"
  exit 1
fi

# ---------- L0：启动菜单 + 端口 + 9 按钮 ----------
LOG="/tmp/webui-smoke-mac.log"
: > "$LOG"
echo "== L0 WebUIExamples 启动菜单冒烟"
cd "$EX_DIR" || exit 2
"$CLI" WebUIExamples.sp --no-banner >"$LOG" 2>&1 &
APP_PID=$!
echo "pid=$APP_PID log=$LOG cwd=$EX_DIR"

PORT=""
AUTH_OK=0
for i in $(seq 1 60); do
  if ! kill -0 "$APP_PID" 2>/dev/null; then
    echo "[FAIL] 进程提前退出（${i}s），日志尾部："
    tail -40 "$LOG"
    exit 1
  fi
  # webui 内嵌服务监听 127.0.0.1 随机端口；-Fn 输出 n<addr>
  if [[ -z "$PORT" ]]; then
    LISTEN="$(lsof -nP -a -p "$APP_PID" -iTCP -sTCP:LISTEN -Fn 2>/dev/null | grep '^n' | head -1 | sed 's/^n//')"
    if [[ -n "$LISTEN" ]]; then PORT="${LISTEN##*:}"; fi
  fi
  # 真正的 WKWebView 窗口已带 token cookie 连上并通过 WS 鉴权
  if grep -q "Connection authentication OK" "$LOG" 2>/dev/null; then AUTH_OK=1; fi
  if [[ -n "$PORT" && "$AUTH_OK" -eq 1 ]]; then break; fi
  sleep 1
done

if [[ -z "$PORT" ]]; then
  echo "[FAIL] 60s 内未发现监听端口；日志尾部："
  tail -40 "$LOG"
  exit 1
fi
echo "[OK]   webui HTTP 监听: $LISTEN (port=$PORT)"
if [[ "$AUTH_OK" -ne 1 ]]; then
  echo "[FAIL] 60s 内未观察到 WKWebView WS 鉴权（Connection authentication OK）"
  tail -30 "$LOG"
  exit 1
fi
echo "[OK]   内嵌浏览器窗口已连接并通过 token 鉴权"

# webui 对无 cookie 的 curl 一律 403；从日志取窗口首次 GET / 时 Set-Cookie 的 webui_auth
AUTH="$(grep -o 'webui_auth=[A-Za-z0-9_]*' "$LOG" | tail -1 || true)"
if [[ -z "$AUTH" ]]; then
  echo "[FAIL] 日志中未找到 Set-Cookie webui_auth"
  tail -25 "$LOG"
  exit 1
fi
echo "[OK]   取得会话 cookie: ${AUTH%%=*}=${AUTH#*=}"

HTML_FILE="$(mktemp -t webui-index).html"
CODE="$(curl -sS --max-time 10 -H "Cookie: $AUTH" -o "$HTML_FILE" -w '%{http_code}' \
  "http://127.0.0.1:$PORT/" 2>/tmp/webui-curl.err || true)"
HTML="$(cat "$HTML_FILE" 2>/dev/null || true)"
rm -f "$HTML_FILE"
if [[ "$CODE" != "200" || -z "$HTML" ]]; then
  echo "[FAIL] 认证 curl 首页失败 http=${CODE} err=$(cat /tmp/webui-curl.err 2>/dev/null)"
  tail -25 "$LOG"
  exit 1
fi
echo "[OK]   带 cookie GET / → 200，HTML ${#HTML} 字节"

fail=0
# 9 个示例按钮的 webui.call handler 名（与 WebUIExamples.sl L220-229 一致）
for h in run_minimal run_hello run_calljs run_callpy run_raw run_public run_react run_serve run_editor; do
  if grep -q "$h" <<<"$HTML"; then
    echo "[OK]   首页按钮 handler: $h"
  else
    echo "[FAIL] 首页缺少按钮 handler: $h"; fail=1
  fi
  # 绑定期日志也应留有 [run_xxx]（多线程写可能插断整行，故用固定串独立断言）
  if grep -qF "[$h]" "$LOG"; then
    echo "[OK]   绑定日志 Element: [$h]"
  else
    echo "[FAIL] 绑定日志缺少 [$h]"; fail=1
  fi
done
for label in minimal hello_world call_js_from_python call_python_from_js send_raw_to_javascript public_ui react serve_folder text-editor; do
  if grep -q "$label" <<<"$HTML"; then
    echo "[OK]   按钮文案: $label"
  else
    echo "[FAIL] 首页缺少按钮文案: $label"; fail=1
  fi
done
grep -q "exit_all" <<<"$HTML" && echo "[OK]   Exit All 入口" || { echo "[FAIL] 缺 exit_all"; fail=1; }

# 原生库装载失败的典型噪声（若出现说明跑到了错误的 PE/旧库）
if grep -qiE "dlopen.*failed|incompatible architecture|Segmentation|SIGSEGV" "$LOG"; then
  echo "[FAIL] 日志出现原生库/崩溃噪声："
  grep -iE "dlopen.*failed|incompatible architecture|Segmentation|SIGSEGV" "$LOG" | head -5
  fail=1
fi

if [[ $fail -eq 0 ]]; then
  echo "webui-smoke-mac(L0): PASS (9 handlers + 9 labels + exit_all, port=$PORT)"
  exit 0
fi
echo "webui-smoke-mac(L0): FAIL"
exit 1
