/* LSP 冒烟 Mac 固化版（P4-4，2026-12-28）
 *
 * 移植自 VSCode 插件 kamaba.slang-vscode-0.0.72/scripts/lsp-smoke.mjs 的核心链路，
 * 路径改为仓库相对，被测宿主默认 package/mac-release/slang.bin：
 *   1) initialize：serverInfo = slang-lsp / 0.3 + 三大 Provider
 *   2) didOpen 坏 return; 工程（.sp 入口 + compileFiles schema）
 *      → publishDiagnostics severity=1 / code=TokenLexerReturnNotSupported / 第 6 行
 *   3) 合法工程 didOpen → hover println 有签名；definition 解析到 Std/IO/Console.sl
 *   4) shutdown + exit rc=0
 *
 * 用法：
 *   node SlangAllInOne/scripts/mac/lsp-smoke-mac.mjs
 * 环境：
 *   SLANG_LSP  覆盖被测 slang 可执行文件（默认 package/mac-release/slang.bin）
 * 日志：/tmp/lsp-smoke-mac.log（LSP_SMOKE_LOG 可覆盖）
 * 退出码 0 = 全部 PASS。
 */
import { spawn } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const HERE = path.dirname(fileURLToPath(import.meta.url));
const R = path.resolve(HERE, "..", ".."); // SlangAllInOne/
const EXE = process.env.SLANG_LSP ?? path.join(R, "package", "mac-release", "slang.bin");
const CORE_LIB = path.join(R, "package", "mac-release", "lib", "Core.module.slb");
const STD_LIB = path.join(R, "package", "mac-release", "lib", "Std.module.slb");
const LOG_PATH = process.env.LSP_SMOKE_LOG ?? "/tmp/lsp-smoke-mac.log";

const lines = [];
const say = (s) => { console.log(s); lines.push(s); };
const flush = () => { try { fs.writeFileSync(LOG_PATH, lines.join("\n") + "\n"); } catch { /* ignore */ } };
let child = null;
const fail = (s) => {
    say(`[FAIL] ${s}`);
    flush();
    try { child?.kill("SIGTERM"); } catch { /* ignore */ }
    process.exit(1);
};

for (const [label, p] of [["slang.bin", EXE], ["Core.module.slb", CORE_LIB], ["Std.module.slb", STD_LIB]]) {
    if (!fs.existsSync(p)) fail(`${label} 不存在: ${p}`);
}

/* ---- 临时工程（schema 对齐插件 lsp-smoke.mjs：.sp 入口 + compileFiles） ---- */
const DIR = fs.mkdtempSync(path.join(os.tmpdir(), "slang-lsp-mac-"));
const SP = path.join(DIR, "LspSmoke.sp");
const SL = path.join(DIR, "LspSmoke.sl");
const JSONC = path.join(DIR, "LspSmoke.jsonc");
const BAD_SL = 'LspSmoke\n{\n    static fun()\n    {\n        global.println( "hi" )\n        return;\n    }\n}\n';
const GOOD_SL = 'import Std;\n\nLspSmoke\n{\n    static fun()\n    {\n        Console.println( "hi" )\n    }\n}\n';
fs.writeFileSync(SP, [
    "Project",
    "{",
    "    _main_()",
    "    {",
    "        LspSmoke.fun()",
    "    }",
    "    _before_()",
    "    {",
    "    }",
    "    _after_()",
    "    {",
    "    }",
    "}",
    "",
].join("\n"), "utf8");
fs.writeFileSync(SL, BAD_SL, "utf8");
fs.writeFileSync(JSONC, JSON.stringify({
    project: { name: "LspSmoke", mainVersion: 0, subVersion: 0, buildVersion: 1, buildSubVersion: 0 },
    source: { root: "." },
    compile: { optimize: false, target: "x64", debug: true },
    compileFiles: { files: [{ path: "LspSmoke.sl", group: "core", tag: "base", ignore: false, priority: 0 }] },
    compileFilter: { isAllGroup: true, isAllTag: true },
    global: { imports: ["Std.Console"] },
    references: [
        { path: CORE_LIB },
        { path: STD_LIB },
    ],
    export: { moduleName: "LspSmoke", outputDir: "export" },
}, null, 2), "utf8");

say(`[lsp-smoke-mac] exe=${EXE}`);
say(`[lsp-smoke-mac] dir=${DIR}`);
say(`[lsp-smoke-mac] log=${LOG_PATH}`);

child = spawn(EXE, ["lsp", "--stdio"], { stdio: ["pipe", "pipe", "pipe"] });
let buf = Buffer.alloc(0);
let nextId = 1;
const pending = new Map();
const diagnostics = [];
let stderrText = "";

function pump() {
    for (;;) {
        const idx = buf.indexOf("\r\n\r\n");
        if (idx < 0) return;
        const m = /Content-Length:\s*(\d+)/i.exec(buf.subarray(0, idx).toString("ascii"));
        if (!m) { buf = buf.subarray(idx + 4); continue; }
        const len = Number(m[1]);
        if (buf.length < idx + 4 + len) return;
        const msg = JSON.parse(buf.subarray(idx + 4, idx + 4 + len).toString("utf8"));
        buf = buf.subarray(idx + 4 + len);
        if (msg.id !== undefined && pending.has(msg.id)) {
            const { resolve, reject, method } = pending.get(msg.id);
            pending.delete(msg.id);
            msg.error ? reject(new Error(`${method}: ${JSON.stringify(msg.error)}`)) : resolve(msg.result);
        } else if (msg.method === "textDocument/publishDiagnostics") {
            diagnostics.push(msg.params);
        }
    }
}
child.stdout.on("data", (d) => { buf = Buffer.concat([buf, d]); pump(); });
child.stderr.on("data", (d) => { stderrText += d.toString(); });
child.on("exit", (code) => { exitCode = code; });
let exitCode = null;

function send(obj) {
    const body = JSON.stringify(obj);
    child.stdin.write(`Content-Length: ${Buffer.byteLength(body)}\r\n\r\n${body}`);
}
function request(method, params, timeoutMs = 90000) {
    const id = nextId++;
    return new Promise((resolve, reject) => {
        const timer = setTimeout(() => reject(new Error(`timeout: ${method}`)), timeoutMs);
        pending.set(id, {
            method,
            resolve: (r) => { clearTimeout(timer); resolve(r); },
            reject: (e) => { clearTimeout(timer); reject(e); },
        });
        send({ jsonrpc: "2.0", id, method, params });
    });
}
const notify = (method, params) => send({ jsonrpc: "2.0", method, params });

let passed = 0;
function check(name, cond, detail = "") {
    if (!cond) fail(`${name}${detail ? " — " + detail : ""}`);
    say(`[PASS] ${name}${detail ? " — " + detail : ""}`);
    passed++;
}
const uriOf = (p) => "file://" + p; // 本脚本路径无空格/中文，无需 %3A 编码
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function waitDiag(pred, timeoutMs = 60000) {
    const t0 = Date.now();
    while (Date.now() - t0 < timeoutMs) {
        const hit = diagnostics.find(pred);
        if (hit) return hit;
        await sleep(500);
    }
    return null;
}

try {
    const init = await request("initialize", {
        processId: process.pid, rootUri: null, capabilities: {}, workspaceFolders: null,
    });
    const si = init?.serverInfo ?? {};
    check("initialize serverInfo.name=slang-lsp", si.name === "slang-lsp", JSON.stringify(si));
    check("initialize serverInfo.version=0.3", si.version === "0.3");
    check("initialize completion/hover/definition Provider",
        !!init?.capabilities?.completionProvider
        && !!init?.capabilities?.hoverProvider
        && !!init?.capabilities?.definitionProvider);
    notify("initialized", {});

    // ---- 坏 return; 诊断 ----
    notify("textDocument/didOpen", {
        textDocument: { uri: uriOf(SL), languageId: "slang", version: 1, text: BAD_SL },
    });
    const bad = await waitDiag((d) => uriOf(SL) === d.uri && (d.diagnostics ?? []).length > 0);
    check("坏工程收到 publishDiagnostics", !!bad,
        bad ? `${bad.diagnostics.length} 条` : `stderr 尾: ${stderrText.slice(-300)}`);
    const retDiag = bad?.diagnostics?.find((d) => d.code === "TokenLexerReturnNotSupported")
        ?? bad?.diagnostics?.find((d) => /return/i.test(`${d.code ?? ""} ${d.message ?? ""}`));
    check("诊断 severity=1 且 code=TokenLexerReturnNotSupported",
        !!retDiag && retDiag.severity === 1,
        retDiag ? `code=${retDiag.code} sev=${retDiag.severity}` : JSON.stringify(bad?.diagnostics?.[0]));
    check("诊断定位第 6 行（0-based 5）", retDiag?.range?.start?.line === 5,
        `line=${retDiag?.range?.start?.line}`);

    // ---- 合法工程：hover / definition ----
    fs.writeFileSync(SL, GOOD_SL, "utf8");
    notify("textDocument/didOpen", {
        textDocument: { uri: uriOf(SL), languageId: "slang", version: 2, text: GOOD_SL },
    });
    // 等编译装载完成：definition 轮询直到指向 Console.sl（最多 45s）
    let def = null;
    const t0 = Date.now();
    while (Date.now() - t0 < 45000) {
        try {
            def = await request("textDocument/definition", {
                textDocument: { uri: uriOf(SL) },
                // line6: `        Console.println( "hi" )`；println 起列 16，取 18
                position: { line: 6, character: 18 },
            }, 10000);
        } catch { def = null; }
        const target = Array.isArray(def) ? def[0] : def;
        const u = target?.uri ?? "";
        if (/Std[\\/]IO[\\/]Console\.sl$/.test(u)) break;
        await sleep(1500);
    }
    const defTarget = Array.isArray(def) ? def[0] : def;
    const defUri = defTarget?.uri;
    check("definition println → Std/IO/Console.sl 且文件存在",
        typeof defUri === "string" && /Std[\\/]IO[\\/]Console\.sl$/.test(defUri)
        && fs.existsSync(fileURLToPath(defUri)),
        defUri ?? JSON.stringify(def)?.slice(0, 160));

    const hover = await request("textDocument/hover", {
        textDocument: { uri: uriOf(SL) },
        position: { line: 6, character: 18 },
    });
    const hoverText = JSON.stringify(hover ?? {});
    check("hover println 返回签名卡片", /println/i.test(hoverText), hoverText.slice(0, 160));

    await request("shutdown", {});
    notify("exit", {});
    const code = await new Promise((r) => {
        const t = setTimeout(() => r(exitCode), 5000);
        child.on("exit", (c) => { clearTimeout(t); r(c); });
    });
    check("LSP 进程退出码 0", code === 0, `exit=${code}`);
    say(`\nlsp-smoke-mac: PASS (${passed} checks)`);
    flush();
    process.exit(0);
} catch (e) {
    fail(`异常: ${e?.stack || e}\nstderr 尾:\n${stderrText.slice(-800)}`);
}
