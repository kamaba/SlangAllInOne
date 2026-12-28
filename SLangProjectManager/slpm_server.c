/* ============================================================
 * slpm_server.c — SLang 工程管理 · 本地命令服务（C99 + Win32）
 *
 * 应用入口：双击 slpm-server.exe 启动监听（控制台窗口即运行日志）。
 * H5 页面（工程管理.html）向 http://127.0.0.1:7788 发送命令，
 * 服务执行 slang/spm 命令并回传执行结果 JSON（stdout/stderr/exitCode）。
 *
 * 端点（与 PowerShell 版桥接 cli-bridge.ps1 协议完全一致，另加异步三端点）：
 *   GET  /health  {"ok":true,"bridge":"slang-pm-c99","slangPath":..,"spmPath":..}
 *   POST /run     {"argv":["slang","compile","X"],"cwd":"..","timeoutSec":30}
 *                 → 同步缓冲执行：{"ok":true,"runId":"c99","exitCode":0,
 *                    "timedOut":false,"durationMs":512,"stdout":"..","stderr":".."}
 *   POST /start   {"argv":["slang","run","X","--debug-server=9900"],"cwd":".."}
 *                 → 异步启动，立即返回 {"ok":true,"pid":1234}
 *   POST /poll    {"pid":1234} → {"ok":true,"running":true|false,"exitCode":null|N,
 *                    "stdout":"累积输出","stderr":".."}（可重复调用）
 *   POST /kill    {"pid":1234} → Job 整树终止 {"ok":true}
 *   POST /detect  {"roots":["..工程根.."]} → {"ok":true,"found":..,"candidates":[..]}
 *   POST /config  {"slangPath":".."}      → 校准会话，返回 slang/spm 路径
 *   POST /copy    {"src":"..","dest":".."} → 复制产物（自动建父目录）
 *   POST /exists  {"path":".."}           → {"ok":true,"exists":true|false}
 *
 * 安全边界：仅监听 127.0.0.1 回环；/run 仅接受 argv[0] ∈ {slang, spm}。
 * 编译（VS 命令行）：
 *   cl /nologo /utf-8 /O2 /W4 /D_CRT_SECURE_NO_WARNINGS slpm_server.c ^
 *      /Fe:slpm-server.exe /link ws2_32.lib
 * ============================================================ */
#define WIN32_LEAN_AND_MEAN
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stddef.h>
#include <stdarg.h>
#include <sys/stat.h>

#define SERVER_PORT_DEFAULT 7788
#define STDOUT_CAP (1024u * 1024u)          /* 单次执行输出截断上限 1MB */
#define HTTP_BODY_CAP (4u * 1024u * 1024u)  /* 请求体上限 4MB */
#define TIMEOUT_DEFAULT_MS 90000L
#define TIMEOUT_MAX_MS 600000L

/* ==================== 动态字节缓冲（二进制安全） ==================== */

typedef struct { char* p; size_t len, cap; } SBuf;

static void sb_init(SBuf* b) { b->p = NULL; b->len = 0; b->cap = 0; }

static void sb_reserve(SBuf* b, size_t need) {
    if (b->len + need + 1 <= b->cap) return;
    size_t nc = b->cap ? b->cap : 256;
    while (nc < b->len + need + 1) nc *= 2;
    b->p = (char*)realloc(b->p, nc);
    b->cap = nc;
}

static void sb_append(SBuf* b, const char* s, size_t n) {
    if (!n) return;
    sb_reserve(b, n);
    memcpy(b->p + b->len, s, n);
    b->len += n;
    b->p[b->len] = '\0';
}

static void sb_puts(SBuf* b, const char* s) { sb_append(b, s, strlen(s)); }

static void sb_putc(SBuf* b, char c) { sb_append(b, &c, 1); }

static void sb_free(SBuf* b) { free(b->p); b->p = NULL; b->len = b->cap = 0; }

/* ==================== 动态宽字符缓冲 ==================== */

typedef struct { wchar_t* p; size_t len, cap; } WBuf;

static void wb_init(WBuf* b) { b->p = NULL; b->len = 0; b->cap = 0; }

static void wb_reserve(WBuf* b, size_t need) {
    if (b->len + need + 1 <= b->cap) return;
    size_t nc = b->cap ? b->cap : 256;
    while (nc < b->len + need + 1) nc *= 2;
    b->p = (wchar_t*)realloc(b->p, nc * sizeof(wchar_t));
    b->cap = nc;
}

static void wb_putw(WBuf* b, const wchar_t* s) {
    size_t n = wcslen(s);
    wb_reserve(b, n);
    memcpy(b->p + b->len, s, n * sizeof(wchar_t));
    b->len += n;
    b->p[b->len] = L'\0';
}

static void wb_putc(WBuf* b, wchar_t c) {
    wb_reserve(b, 1);
    b->p[b->len++] = c;
    b->p[b->len] = L'\0';
}

static void wb_free(WBuf* b) { free(b->p); b->p = NULL; b->len = b->cap = 0; }

/* ==================== 编码转换 ==================== */

static wchar_t* utf8_to_wide(const char* s) {
    if (!s) return NULL;
    int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
    if (n <= 0) return _wcsdup(L"");
    wchar_t* w = (wchar_t*)malloc((size_t)n * sizeof(wchar_t));
    MultiByteToWideChar(CP_UTF8, 0, s, -1, w, n);
    return w;
}

static char* wide_to_utf8(const wchar_t* s) {
    if (!s) return NULL;
    int n = WideCharToMultiByte(CP_UTF8, 0, s, -1, NULL, 0, NULL, NULL);
    if (n <= 0) return _strdup("");
    char* c = (char*)malloc((size_t)n);
    WideCharToMultiByte(CP_UTF8, 0, s, -1, c, n, NULL, NULL);
    return c;
}

static int path_exists_w(const wchar_t* p) {
    DWORD a = GetFileAttributesW(p);
    return a != INVALID_FILE_ATTRIBUTES;
}

static int dir_exists_w(const wchar_t* p) {
    DWORD a = GetFileAttributesW(p);
    return a != INVALID_FILE_ATTRIBUTES && (a & FILE_ATTRIBUTE_DIRECTORY);
}

/* 取路径父目录（返回 malloc 宽串，无父返回 NULL） */
static wchar_t* path_parent_w(const wchar_t* p) {
    const wchar_t* last = NULL;
    for (const wchar_t* q = p; *q; q++) {
        if (*q == L'\\' || *q == L'/') last = q;
    }
    if (!last || last == p) return NULL;
    size_t n = (size_t)(last - p);
    wchar_t* r = (wchar_t*)malloc((n + 1) * sizeof(wchar_t));
    memcpy(r, p, n * sizeof(wchar_t));
    r[n] = L'\0';
    return r;
}

static wchar_t* path_normalize_w(const wchar_t* p) {
    wchar_t* out = (wchar_t*)malloc(32768 * sizeof(wchar_t));
    if (!GetFullPathNameW(p, 32768, out, NULL)) { free(out); return _wcsdup(p); }
    return out;
}

/* ==================== 日志（控制台 + 服务模式文件日志） ==================== */

static int g_service = 0;   /* 1 = Windows 服务模式 */
static FILE* g_log = NULL;  /* 服务模式写 slpm-server.log（UTF-8） */

static void elog(const char* fmt, ...) {
    char buf[2048];
    va_list ap;
    va_start(ap, fmt);
    _vsnprintf(buf, sizeof(buf) - 1, fmt, ap);
    va_end(ap);
    buf[sizeof(buf) - 1] = '\0';
    if (!g_service) {
        printf("%s\n", buf);
        fflush(stdout);
    }
    if (g_log) {
        SYSTEMTIME st;
        GetLocalTime(&st);
        fprintf(g_log, "[%04u-%02u-%02u %02u:%02u:%02u] %s\r\n",
                st.wYear, st.wMonth, st.wDay, st.wHour, st.wMinute, st.wSecond, buf);
        fflush(g_log);
    }
}

static void log_line(const char* tag, const char* msg) {
    elog("[%s] %s", tag, msg ? msg : "");
}

/* ==================== 最小 JSON 解析器 ====================
 * 支持 object/array/string(\u 转义)/number/true/false/null。
 * 字符串保存为 UTF-8。仅用于本服务自家协议，足够健壮即可。
 * ============================================================ */

enum { JV_NULL = 0, JV_BOOL = 1, JV_NUM = 2, JV_STR = 3, JV_ARR = 4, JV_OBJ = 5 };

typedef struct JV JV;
struct JV {
    int type;
    double num;
    int b;
    char* s;          /* JV_STR：UTF-8 */
    JV** items;       /* JV_ARR / JV_OBJ 值 */
    char** keys;      /* JV_OBJ 键 */
    size_t n;
};

typedef struct { const char* p; size_t i, len; int err; } JP;

static JV* jv_new(int t) {
    JV* v = (JV*)calloc(1, sizeof(JV));
    v->type = t;
    return v;
}

static void jv_free(JV* v) {
    if (!v) return;
    if (v->s) free(v->s);
    for (size_t k = 0; k < v->n; k++) {
        if (v->items) jv_free(v->items[k]);
        if (v->keys) free(v->keys[k]);
    }
    free(v->items);
    free(v->keys);
    free(v);
}

static void jp_ws(JP* j) {
    while (j->i < j->len) {
        char c = j->p[j->i];
        if (c == ' ' || c == '\t' || c == '\r' || c == '\n') j->i++;
        else break;
    }
}

static void utf8_put_cp(SBuf* b, unsigned cp) {
    char t[4];
    if (cp < 0x80) { sb_putc(b, (char)cp); }
    else if (cp < 0x800) {
        t[0] = (char)(0xC0 | (cp >> 6)); t[1] = (char)(0x80 | (cp & 0x3F));
        sb_append(b, t, 2);
    } else if (cp < 0x10000) {
        t[0] = (char)(0xE0 | (cp >> 12)); t[1] = (char)(0x80 | ((cp >> 6) & 0x3F));
        t[2] = (char)(0x80 | (cp & 0x3F));
        sb_append(b, t, 3);
    } else {
        t[0] = (char)(0xF0 | (cp >> 18)); t[1] = (char)(0x80 | ((cp >> 12) & 0x3F));
        t[2] = (char)(0x80 | ((cp >> 6) & 0x3F)); t[3] = (char)(0x80 | (cp & 0x3F));
        sb_append(b, t, 4);
    }
}

static unsigned jp_hex4(JP* j) {
    unsigned v = 0;
    for (int k = 0; k < 4 && j->i < j->len; k++) {
        char c = j->p[j->i++];
        v <<= 4;
        if (c >= '0' && c <= '9') v |= (unsigned)(c - '0');
        else if (c >= 'a' && c <= 'f') v |= (unsigned)(c - 'a' + 10);
        else if (c >= 'A' && c <= 'F') v |= (unsigned)(c - 'A' + 10);
        else { j->err = 1; }
    }
    return v;
}

static char* jp_string(JP* j) {
    if (j->i >= j->len || j->p[j->i] != '"') { j->err = 1; return NULL; }
    j->i++;
    SBuf b;
    sb_init(&b);
    while (j->i < j->len) {
        char c = j->p[j->i++];
        if (c == '"') {
            if (!b.p) return _strdup("");
            return b.p;
        }
        if (c != '\\') { sb_putc(&b, c); continue; }
        if (j->i >= j->len) break;
        char e = j->p[j->i++];
        switch (e) {
            case '"':  sb_putc(&b, '"');  break;
            case '\\': sb_putc(&b, '\\'); break;
            case '/':  sb_putc(&b, '/');  break;
            case 'b':  sb_putc(&b, '\b'); break;
            case 'f':  sb_putc(&b, '\f'); break;
            case 'n':  sb_putc(&b, '\n'); break;
            case 'r':  sb_putc(&b, '\r'); break;
            case 't':  sb_putc(&b, '\t'); break;
            case 'u': {
                unsigned cp = jp_hex4(j);
                /* 代理对：高代理后跟 \uDC00-\uDFFF 则合并 */
                if (cp >= 0xD800 && cp <= 0xDBFF && j->i + 1 < j->len &&
                    j->p[j->i] == '\\' && j->p[j->i + 1] == 'u') {
                    size_t save = j->i;
                    j->i += 2;
                    unsigned lo = jp_hex4(j);
                    if (lo >= 0xDC00 && lo <= 0xDFFF)
                        cp = 0x10000 + ((cp - 0xD800) << 10) + (lo - 0xDC00);
                    else j->i = save;
                }
                utf8_put_cp(&b, cp);
                break;
            }
            default: j->err = 1; free(b.p); return NULL;
        }
    }
    j->err = 1;
    free(b.p);
    return NULL;
}

static JV* jp_value(JP* j);

static JV* jp_object(JP* j) {
    JV* o = jv_new(JV_OBJ);
    j->i++; /* '{' */
    jp_ws(j);
    if (j->i < j->len && j->p[j->i] == '}') { j->i++; return o; }
    for (;;) {
        jp_ws(j);
        char* k = jp_string(j);
        if (j->err) { jv_free(o); return NULL; }
        jp_ws(j);
        if (j->i >= j->len || j->p[j->i] != ':') { j->err = 1; free(k); jv_free(o); return NULL; }
        j->i++;
        JV* v = jp_value(j);
        if (j->err || !v) { j->err = 1; free(k); jv_free(v); jv_free(o); return NULL; }
        o->keys = (char**)realloc(o->keys, (o->n + 1) * sizeof(char*));
        o->items = (JV**)realloc(o->items, (o->n + 1) * sizeof(JV*));
        o->keys[o->n] = k;
        o->items[o->n] = v;
        o->n++;
        jp_ws(j);
        if (j->i < j->len && j->p[j->i] == ',') { j->i++; continue; }
        if (j->i < j->len && j->p[j->i] == '}') { j->i++; return o; }
        j->err = 1; jv_free(o); return NULL;
    }
}

static JV* jp_array(JP* j) {
    JV* a = jv_new(JV_ARR);
    j->i++; /* '[' */
    jp_ws(j);
    if (j->i < j->len && j->p[j->i] == ']') { j->i++; return a; }
    for (;;) {
        JV* v = jp_value(j);
        if (j->err || !v) { j->err = 1; jv_free(v); jv_free(a); return NULL; }
        a->items = (JV**)realloc(a->items, (a->n + 1) * sizeof(JV*));
        a->items[a->n++] = v;
        jp_ws(j);
        if (j->i < j->len && j->p[j->i] == ',') { j->i++; continue; }
        if (j->i < j->len && j->p[j->i] == ']') { j->i++; return a; }
        j->err = 1; jv_free(a); return NULL;
    }
}

static JV* jp_value(JP* j) {
    jp_ws(j);
    if (j->i >= j->len) { j->err = 1; return NULL; }
    char c = j->p[j->i];
    if (c == '{') return jp_object(j);
    if (c == '[') return jp_array(j);
    if (c == '"') {
        char* s = jp_string(j);
        if (j->err) { free(s); return NULL; }
        JV* v = jv_new(JV_STR);
        v->s = s;
        return v;
    }
    if (c == 't' && j->i + 3 < j->len && strncmp(j->p + j->i, "true", 4) == 0) {
        j->i += 4;
        JV* v = jv_new(JV_BOOL);
        v->b = 1;
        return v;
    }
    if (c == 'f' && j->i + 4 < j->len && strncmp(j->p + j->i, "false", 5) == 0) {
        j->i += 5;
        return jv_new(JV_BOOL);
    }
    if (c == 'n' && j->i + 3 < j->len && strncmp(j->p + j->i, "null", 4) == 0) {
        j->i += 4;
        return jv_new(JV_NULL);
    }
    if (c == '-' || (c >= '0' && c <= '9')) {
        char* end = NULL;
        double d = strtod(j->p + j->i, &end);
        if (end == j->p + j->i) { j->err = 1; return NULL; }
        j->i = (size_t)(end - j->p);
        JV* v = jv_new(JV_NUM);
        v->num = d;
        return v;
    }
    j->err = 1;
    return NULL;
}

static JV* jv_parse(const char* body, size_t len) {
    JP j;
    j.p = body;
    j.i = 0;
    j.len = len;
    j.err = 0;
    JV* v = jp_value(&j);
    if (j.err) { jv_free(v); return NULL; }
    return v;
}

static JV* jv_obj_get(JV* o, const char* key) {
    if (!o || o->type != JV_OBJ) return NULL;
    for (size_t k = 0; k < o->n; k++) {
        if (strcmp(o->keys[k], key) == 0) return o->items[k];
    }
    return NULL;
}

static long jv_int(JV* v, long def) {
    if (!v || v->type != JV_NUM) return def;
    return (long)v->num;
}

/* ==================== JSON 输出（UTF-8，控制字符转义） ==================== */

static void sb_json_str(SBuf* b, const char* utf8) {
    sb_putc(b, '"');
    for (const unsigned char* p = (const unsigned char*)(utf8 ? utf8 : ""); *p; p++) {
        unsigned char c = *p;
        switch (c) {
            case '"':  sb_puts(b, "\\\""); break;
            case '\\': sb_puts(b, "\\\\"); break;
            case '\n': sb_puts(b, "\\n");  break;
            case '\r': sb_puts(b, "\\r");  break;
            case '\t': sb_puts(b, "\\t");  break;
            case '\b': sb_puts(b, "\\b");  break;
            case '\f': sb_puts(b, "\\f");  break;
            default:
                if (c < 0x20) {
                    char t[8];
                    sprintf(t, "\\u%04x", (unsigned)c);
                    sb_puts(b, t);
                } else {
                    sb_putc(b, (char)c);
                }
        }
    }
    sb_putc(b, '"');
}

static void sb_json_wstr(SBuf* b, const wchar_t* w) {
    char* u = wide_to_utf8(w);
    sb_json_str(b, u);
    free(u);
}

/* ==================== 全局配置（slang/spm 路径会话） ==================== */

static wchar_t* g_slang = NULL;
static wchar_t* g_spm = NULL;
static wchar_t* g_base = NULL; /* exe 所在目录 */

static void set_slang_path_w(wchar_t* slang_w) {
    free(g_slang);
    g_slang = _wcsdup(slang_w);
    wchar_t* dir = path_parent_w(slang_w);
    free(g_spm);
    g_spm = NULL;
    if (dir) {
        size_t need = wcslen(dir) + 16;
        wchar_t* cand = (wchar_t*)malloc(need * sizeof(wchar_t));
        _snwprintf(cand, need, L"%s\\spm.exe", dir);
        if (path_exists_w(cand)) g_spm = cand;
        else free(cand);
        free(dir);
    }
}

static void detect_slang_defaults(void) {
    wchar_t* dirs[8];
    size_t nd = 0;
    /* 相对 exe 的开发目录：<base>\..\..\out\cli-release */
    {
        size_t need = wcslen(g_base) + 64;
        wchar_t* raw = (wchar_t*)malloc(need * sizeof(wchar_t));
        _snwprintf(raw, need, L"%s\\..\\..\\out\\cli-release", g_base);
        dirs[nd++] = path_normalize_w(raw);
        free(raw);
    }
    dirs[nd++] = _wcsdup(L"D:\\project\\lang\\SlangAllInOne\\out\\cli-release");
    dirs[nd++] = _wcsdup(L"D:\\project\\test\\slang");
    for (size_t k = 0; k < nd; k++) {
        size_t need = wcslen(dirs[k]) + 16;
        wchar_t* cand = (wchar_t*)malloc(need * sizeof(wchar_t));
        _snwprintf(cand, need, L"%s\\slang.exe", dirs[k]);
        if (path_exists_w(cand)) {
            set_slang_path_w(cand);
            free(cand);
            break;
        }
        free(cand);
    }
    for (size_t k = 0; k < nd; k++) free(dirs[k]);
}

/* ==================== 命令执行（Job 对象整树超时击杀） ==================== */

static void resp_err(SBuf* out, const char* msg); /* 前置声明（异步端点在本段使用） */

static volatile long g_spawn_seq = 0;

/* 生成 %TEMP% 下的临时输出文件路径 */
static void make_tmp_log_path(wchar_t* buf, size_t cap, const char* tag) {
    wchar_t tmpdir[520];
    DWORD n = GetTempPathW(510, tmpdir);
    if (n == 0 || n >= 510) wcscpy(tmpdir, L".");
    _snwprintf(buf, cap, L"%sslpm_%hs_%lu_%ld.log", tmpdir, tag,
               (unsigned long)GetCurrentProcessId(),
               (long)InterlockedIncrement(&g_spawn_seq));
    buf[cap - 1] = L'\0';
}

/* 从临时输出文件追加读取增量（*offset 记已读位置），子进程写文件期间可安全共享读 */
static void append_file_delta(SBuf* dst, const wchar_t* path, long long* offset) {
    HANDLE h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                           NULL, OPEN_EXISTING, 0, NULL);
    if (h == INVALID_HANDLE_VALUE) return;
    LARGE_INTEGER sz, mv;
    if (GetFileSizeEx(h, &sz)) {
        long long avail = sz.QuadPart - *offset;
        if (avail > 0) {
            mv.QuadPart = *offset;
            if (SetFilePointerEx(h, mv, NULL, FILE_BEGIN)) {
                char tmp[8192];
                DWORD n = 0;
                long long total = 0;
                while (total < avail && ReadFile(h, tmp, sizeof(tmp), &n, NULL) && n > 0) {
                    sb_append(dst, tmp, (size_t)n);
                    total += (long long)n;
                }
                *offset += total;
            }
        }
    }
    CloseHandle(h);
}

static char* read_file_full(const wchar_t* path) {
    SBuf b;
    sb_init(&b);
    long long off = 0;
    append_file_delta(&b, path, &off);
    if (b.len > STDOUT_CAP) {
        SBuf t;
        sb_init(&t);
        sb_append(&t, b.p, STDOUT_CAP);
        sb_puts(&t, "\n…[输出超限截断]");
        sb_free(&b);
        b = t;
    }
    return b.p ? b.p : _strdup("");
}

/* Windows 命令行引号包裹（含反斜杠/引号转义规则） */
static void wb_quoted_arg(WBuf* w, const wchar_t* s) {
    size_t bs = 0;
    wb_putc(w, L'"');
    for (const wchar_t* p = s; *p; p++) {
        if (*p == L'\\') {
            bs++;
            wb_putc(w, L'\\');
        } else {
            if (*p == L'"') {
                for (size_t k = 0; k < bs; k++) wb_putc(w, L'\\');
                wb_putc(w, L'\\'); /* 转义引号 */
                wb_putc(w, L'"');
            } else {
                wb_putc(w, *p);
            }
            bs = 0;
        }
    }
    for (size_t k = 0; k < bs; k++) wb_putc(w, L'\\');
    wb_putc(w, L'"');
}

/* 启动进程（不等待）：stdout/stderr 重定向到临时文件。
   实测 slang 的 Front 日志与 VM println 只写控制台，不写继承的匿名管道；
   文件重定向（等价 cmd 的 `> file`）两条通道都有输出。 */
static int spawn_common(const wchar_t* exe, wchar_t** args, size_t nargs, const wchar_t* cwd,
                        wchar_t* out_path, size_t out_cap, wchar_t* err_path, size_t err_cap,
                        HANDLE* outProc, HANDLE* outJob,
                        DWORD* outPid, char* errbuf, size_t errcap) {
    *outProc = *outJob = NULL;
    *outPid = 0;
    errbuf[0] = '\0';

    /* 组命令行 */
    WBuf cl;
    wb_init(&cl);
    wb_quoted_arg(&cl, exe);
    for (size_t k = 0; k < nargs; k++) {
        wb_putc(&cl, L' ');
        wb_quoted_arg(&cl, args[k]);
    }

    SECURITY_ATTRIBUTES sa;
    memset(&sa, 0, sizeof(sa));
    sa.nLength = sizeof(sa);
    sa.bInheritHandle = TRUE;

    make_tmp_log_path(out_path, out_cap, "out");
    make_tmp_log_path(err_path, err_cap, "err");
    HANDLE of = CreateFileW(out_path, GENERIC_WRITE, FILE_SHARE_READ, &sa,
                            CREATE_ALWAYS, 0, NULL);
    HANDLE ef = CreateFileW(err_path, GENERIC_WRITE, FILE_SHARE_READ, &sa,
                            CREATE_ALWAYS, 0, NULL);
    if (of == INVALID_HANDLE_VALUE || ef == INVALID_HANDLE_VALUE) {
        _snprintf(errbuf, errcap, "CreateFile(临时输出文件) 失败 (GetLastError=%lu)", GetLastError());
        errbuf[errcap - 1] = '\0';
        if (of != INVALID_HANDLE_VALUE) CloseHandle(of);
        if (ef != INVALID_HANDLE_VALUE) CloseHandle(ef);
        wb_free(&cl);
        return 0;
    }

    HANDLE nul = CreateFileW(L"NUL", GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                             &sa, OPEN_EXISTING, 0, NULL);

    STARTUPINFOW si;
    PROCESS_INFORMATION pi;
    memset(&si, 0, sizeof(si));
    memset(&pi, 0, sizeof(pi));
    si.cb = sizeof(si);
    si.dwFlags = STARTF_USESTDHANDLES;
    si.hStdInput = nul;
    si.hStdOutput = of;
    si.hStdError = ef;

    /* Job 对象：超时/终止时整树击杀 + 句柄关闭兜底 */
    HANDLE job = CreateJobObjectW(NULL, NULL);
    if (job) {
        JOBOBJECT_EXTENDED_LIMIT_INFORMATION ji;
        memset(&ji, 0, sizeof(ji));
        ji.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
        SetInformationJobObject(job, JobObjectExtendedLimitInformation, &ji, sizeof(ji));
    }

    BOOL ok = CreateProcessW(NULL, cl.p, NULL, NULL, TRUE,
                             CREATE_NO_WINDOW, NULL, cwd, &si, &pi);
    CloseHandle(of);
    CloseHandle(ef);
    if (nul != INVALID_HANDLE_VALUE) CloseHandle(nul);
    if (!ok) {
        _snprintf(errbuf, errcap, "CreateProcess 失败 (GetLastError=%lu)", GetLastError());
        errbuf[errcap - 1] = '\0';
        DeleteFileW(out_path);
        DeleteFileW(err_path);
        if (job) CloseHandle(job);
        wb_free(&cl);
        return 0;
    }
    if (job) AssignProcessToJobObject(job, pi.hProcess);

    *outPid = pi.dwProcessId;
    *outProc = pi.hProcess;
    *outJob = job;
    CloseHandle(pi.hThread);
    wb_free(&cl);
    return 1;
}

/* 同步执行：等待退出并回收（/run 缓冲式用） */
static int run_command_w(const wchar_t* exe, wchar_t** args, size_t nargs,
                         const wchar_t* cwd, long timeout_ms,
                         long long* exit_code, int* timed_out,
                         char** out_stdout, char** out_stderr, long long* dur_ms) {
    wchar_t op[MAX_PATH + 64], ep[MAX_PATH + 64];
    HANDLE hP = NULL, hJ = NULL;
    DWORD pid = 0;
    char errb[256];
    LARGE_INTEGER t0, t1q;
    QueryPerformanceCounter(&t0);

    if (!spawn_common(exe, args, nargs, cwd, op, MAX_PATH + 64, ep, MAX_PATH + 64,
                      &hP, &hJ, &pid, errb, sizeof(errb))) {
        *exit_code = -1;
        *timed_out = 0;
        *dur_ms = 0;
        *out_stdout = _strdup("");
        *out_stderr = _strdup(errb);
        return 0;
    }

    DWORD w = WaitForSingleObject(hP, (DWORD)timeout_ms);
    if (w == WAIT_TIMEOUT) {
        *timed_out = 1;
        if (hJ) TerminateJobObject(hJ, (UINT)-1);
        WaitForSingleObject(hP, 5000);
    } else {
        *timed_out = 0;
    }

    QueryPerformanceCounter(&t1q);
    {
        LARGE_INTEGER f;
        QueryPerformanceFrequency(&f);
        *dur_ms = (long long)((t1q.QuadPart - t0.QuadPart) * 1000 / f.QuadPart);
    }

    DWORD code = (DWORD)-1;
    GetExitCodeProcess(hP, &code);
    *exit_code = (long long)(signed long)code; /* 0x80000000 系按有符号处理 */

    CloseHandle(hP);
    if (hJ) CloseHandle(hJ); /* KILL_ON_JOB_CLOSE 兜底 */

    *out_stdout = read_file_full(op);
    *out_stderr = read_file_full(ep);
    DeleteFileW(op);
    DeleteFileW(ep);
    return 1;
}

/* ==================== 异步进程表（/start /poll /kill） ==================== */

typedef struct {
    int used, done;
    DWORD pid;
    HANDLE hProcess, hJob;
    wchar_t out_path[MAX_PATH + 64];
    wchar_t err_path[MAX_PATH + 64];
    long long out_off, err_off; /* 已读偏移，poll 增量回传 */
    long long exit_code;
    long long start_ms;
} AProc;

#define APROC_MAX 8
static AProc g_procs[APROC_MAX];

static AProc* aproc_find(DWORD pid) {
    for (int k = 0; k < APROC_MAX; k++) {
        if (g_procs[k].used && g_procs[k].pid == pid) return &g_procs[k];
    }
    return NULL;
}

static void aproc_release(AProc* a) {
    if (a->hProcess) { CloseHandle(a->hProcess); a->hProcess = NULL; }
    if (a->hJob) { CloseHandle(a->hJob); a->hJob = NULL; }
    if (a->out_path[0]) DeleteFileW(a->out_path);
    if (a->err_path[0]) DeleteFileW(a->err_path);
    memset(a, 0, sizeof(AProc));
}

static void aproc_check_done(AProc* a) {
    if (a->done) return;
    if (WaitForSingleObject(a->hProcess, 0) == WAIT_OBJECT_0) {
        DWORD code = (DWORD)-1;
        GetExitCodeProcess(a->hProcess, &code);
        a->exit_code = (long long)(signed long)code;
        if (a->hProcess) { CloseHandle(a->hProcess); a->hProcess = NULL; }
        a->done = 1;
        elog("[async] pid %lu 结束，exit %lld", (unsigned long)a->pid, a->exit_code);
    }
}

/* 从响应缓冲里带 1MB 截断地追加输出（不破坏存储区，供重复 poll） */
static void sb_json_out_clamped(SBuf* out, SBuf* b) {
    if (b->len <= STDOUT_CAP) {
        sb_json_str(out, b->p ? b->p : "");
    } else {
        SBuf t;
        sb_init(&t);
        sb_append(&t, b->p, STDOUT_CAP);
        sb_puts(&t, "\n…[输出超限截断]");
        sb_json_str(out, t.p);
        sb_free(&t);
    }
}

static void h_start(JV* body, SBuf* out) {
    JV* av = jv_obj_get(body, "argv");
    if (!av || av->type != JV_ARR || av->n < 1) { resp_err(out, "缺少 argv"); return; }
    JV* a0 = av->items[0];
    if (!a0 || a0->type != JV_STR || (strcmp(a0->s, "slang") != 0 && strcmp(a0->s, "spm") != 0)) {
        resp_err(out, "argv[0] 必须是 slang 或 spm");
        return;
    }
    const wchar_t* exe = NULL;
    if (strcmp(a0->s, "spm") == 0 && g_spm) exe = g_spm;
    else exe = g_slang;
    if (!exe) { resp_err(out, "未找到 slang.exe（请先在页面点 🔎 检查 CLI）"); return; }

    /* 找槽位：优先空闲，否则回收最早结束的 */
    AProc* slot = NULL;
    for (int k = 0; k < APROC_MAX; k++) {
        if (!g_procs[k].used) { slot = &g_procs[k]; break; }
    }
    if (!slot) {
        for (int k = 0; k < APROC_MAX; k++) {
            if (g_procs[k].done && (!slot || g_procs[k].start_ms < slot->start_ms)) slot = &g_procs[k];
        }
        if (slot) aproc_release(slot);
    }
    if (!slot) { resp_err(out, "异步进程已达上限（8），请先在页面 ⏹ 终止"); return; }

    size_t nargs = av->n - 1;
    wchar_t** args = (wchar_t**)calloc(nargs ? nargs : 1, sizeof(wchar_t*));
    for (size_t k = 0; k < nargs; k++) {
        JV* it = av->items[k + 1];
        args[k] = (it && it->type == JV_STR) ? utf8_to_wide(it->s) : _wcsdup(L"");
    }
    wchar_t* cwd = NULL;
    {
        JV* c = jv_obj_get(body, "cwd");
        const char* cs = (c && c->type == JV_STR) ? c->s : "";
        char msg[700];
        if (!cs[0] || !(cwd = utf8_to_wide(cs)) || !dir_exists_w(cwd)) {
            if (!cs[0]) _snprintf(msg, sizeof(msg), "缺少 cwd（CLI 工作目录）");
            else _snprintf(msg, sizeof(msg), "cwd 不存在或不是目录：%s", cs);
            msg[sizeof(msg) - 1] = '\0';
            free(cwd);
            for (size_t k = 0; k < nargs; k++) free(args[k]);
            free(args);
            resp_err(out, msg);
            return;
        }
    }

    char errb[256];
    HANDLE hP = NULL, hJ = NULL;
    DWORD pid = 0;
    LARGE_INTEGER q;
    QueryPerformanceCounter(&q);
    if (!spawn_common(exe, args, nargs, cwd,
                      slot->out_path, MAX_PATH + 64, slot->err_path, MAX_PATH + 64,
                      &hP, &hJ, &pid, errb, sizeof(errb))) {
        slot->out_path[0] = L'\0';
        slot->err_path[0] = L'\0';
        resp_err(out, errb);
    } else {
        slot->used = 1;
        slot->done = 0;
        slot->pid = pid;
        slot->hProcess = hP;
        slot->hJob = hJ;
        slot->out_off = 0;
        slot->err_off = 0;
        slot->exit_code = -1;
        slot->start_ms = q.QuadPart;
        /* 日志 */
        {
            char* a0u = wide_to_utf8(exe);
            char argline[512];
            size_t off = 0;
            argline[0] = '\0';
            for (size_t k = 0; k < nargs; k++) {
                char* u = wide_to_utf8(args[k]);
                int w2 = _snprintf(argline + off, sizeof(argline) - off - 1, " %s", u ? u : "?");
                if (w2 > 0) off += (size_t)w2;
                free(u);
                if (off >= sizeof(argline) - 2) break;
            }
            argline[sizeof(argline) - 1] = '\0';
            elog("[start] pid %lu: %s%s [异步]", (unsigned long)pid, a0u ? a0u : "?", argline);
            free(a0u);
        }
        {
            char num[32];
            sprintf(num, "%lu", (unsigned long)pid);
            sb_puts(out, "{\"ok\":true,\"pid\":");
            sb_puts(out, num);
            sb_putc(out, '}');
        }
    }
    for (size_t k = 0; k < nargs; k++) free(args[k]);
    free(args);
    free(cwd);
}

static void h_poll(JV* body, SBuf* out) {
    long pid = jv_int(jv_obj_get(body, "pid"), 0);
    AProc* a = pid > 0 ? aproc_find((DWORD)pid) : NULL;
    if (!a) { resp_err(out, "进程不存在或已被回收"); return; }
    aproc_check_done(a);
    sb_puts(out, "{\"ok\":true,\"running\":");
    sb_puts(out, a->done ? "false" : "true");
    sb_puts(out, ",\"exitCode\":");
    if (a->done) {
        char num[32];
        sprintf(num, "%lld", a->exit_code);
        sb_puts(out, num);
    } else {
        sb_puts(out, "null");
    }
    /* 增量读取临时输出文件后带 1MB 截断返回 */
    SBuf so, se;
    sb_init(&so);
    sb_init(&se);
    append_file_delta(&so, a->out_path, &a->out_off);
    append_file_delta(&se, a->err_path, &a->err_off);
    sb_puts(out, ",\"stdout\":");
    sb_json_out_clamped(out, &so);
    sb_puts(out, ",\"stderr\":");
    sb_json_out_clamped(out, &se);
    sb_free(&so);
    sb_free(&se);
    sb_putc(out, '}');
}

static void h_kill(JV* body, SBuf* out) {
    long pid = jv_int(jv_obj_get(body, "pid"), 0);
    AProc* a = pid > 0 ? aproc_find((DWORD)pid) : NULL;
    if (!a) { resp_err(out, "进程不存在或已被回收"); return; }
    if (a->done) {
        sb_puts(out, "{\"ok\":true,\"already\":true}");
        return;
    }
    if (a->hJob) TerminateJobObject(a->hJob, (UINT)-1);
    elog("[kill] pid %lu 已发送整树终止", (unsigned long)a->pid);
    sb_puts(out, "{\"ok\":true}");
}

/* ==================== 目录列表工具（detect 用） ==================== */

typedef struct { wchar_t** v; size_t n, cap; } WV;

static void wv_push_unique(WV* w, const wchar_t* s) {
    for (size_t k = 0; k < w->n; k++) {
        if (_wcsicmp(w->v[k], s) == 0) return;
    }
    if (w->n == w->cap) {
        w->cap = w->cap ? w->cap * 2 : 16;
        w->v = (wchar_t**)realloc(w->v, w->cap * sizeof(wchar_t*));
    }
    w->v[w->n++] = _wcsdup(s);
}

static void wv_free(WV* w) {
    for (size_t k = 0; k < w->n; k++) free(w->v[k]);
    free(w->v);
    w->v = NULL;
    w->n = w->cap = 0;
}

static void wv_push_roots_and_ancestors(WV* w, const wchar_t* root) {
    wchar_t* full = path_normalize_w(root);
    wv_push_unique(w, full);
    wchar_t* p1 = path_parent_w(full);
    if (p1) {
        wv_push_unique(w, p1);
        wchar_t* p2 = path_parent_w(p1);
        if (p2) wv_push_unique(w, p2);
        free(p2);
        free(p1);
    }
    free(full);
}

/* ==================== 各端点处理 ==================== */

static void resp_err(SBuf* out, const char* msg) {
    sb_puts(out, "{\"ok\":false,\"error\":");
    sb_json_str(out, msg);
    sb_putc(out, '}');
}

static void h_health(SBuf* out) {
    sb_puts(out, "{\"ok\":true,\"bridge\":\"slang-pm-c99\",\"slangPath\":");
    if (g_slang) sb_json_wstr(out, g_slang); else sb_puts(out, "null");
    sb_puts(out, ",\"spmPath\":");
    if (g_spm) sb_json_wstr(out, g_spm); else sb_puts(out, "null");
    sb_putc(out, '}');
}

static void h_run(JV* body, SBuf* out) {
    JV* av = jv_obj_get(body, "argv");
    if (!av || av->type != JV_ARR || av->n < 1) { resp_err(out, "缺少 argv"); return; }
    JV* a0 = av->items[0];
    if (!a0 || a0->type != JV_STR || (strcmp(a0->s, "slang") != 0 && strcmp(a0->s, "spm") != 0)) {
        resp_err(out, "argv[0] 必须是 slang 或 spm");
        return;
    }
    const wchar_t* exe = NULL;
    if (strcmp(a0->s, "spm") == 0 && g_spm) exe = g_spm;
    else exe = g_slang;
    if (!exe) { resp_err(out, "未找到 slang.exe（请先在页面点 🔎 检查 CLI）"); return; }

    /* 参数转宽 */
    size_t nargs = av->n - 1;
    wchar_t** args = (wchar_t**)calloc(nargs ? nargs : 1, sizeof(wchar_t*));
    for (size_t k = 0; k < nargs; k++) {
        JV* it = av->items[k + 1];
        args[k] = (it && it->type == JV_STR) ? utf8_to_wide(it->s) : _wcsdup(L"");
    }

    /* cwd：必须显式给出且真实存在——绝不静默回落到服务自身目录
       （否则会以服务目录为基准拼出误导性的 "project anchor not found"） */
    wchar_t* cwd = NULL;
    {
        JV* c = jv_obj_get(body, "cwd");
        const char* cs = (c && c->type == JV_STR) ? c->s : "";
        char msg[700];
        if (!cs[0]) {
            for (size_t k = 0; k < nargs; k++) free(args[k]);
            free(args);
            resp_err(out, "缺少 cwd（CLI 工作目录）");
            return;
        }
        cwd = utf8_to_wide(cs);
        if (!dir_exists_w(cwd)) {
            _snprintf(msg, sizeof(msg), "cwd 不存在或不是目录：%s", cs);
            msg[sizeof(msg) - 1] = '\0';
            free(cwd);
            for (size_t k = 0; k < nargs; k++) free(args[k]);
            free(args);
            resp_err(out, msg);
            return;
        }
    }

    long timeout_ms = jv_int(jv_obj_get(body, "timeoutSec"), 90) * 1000L;
    if (timeout_ms <= 0 || timeout_ms > TIMEOUT_MAX_MS) timeout_ms = TIMEOUT_DEFAULT_MS;

    /* 执行日志（控制台直出 / 服务写文件） */
    {
        char* a0u = wide_to_utf8(exe);
        char argline[1024];
        size_t off = 0;
        argline[0] = '\0';
        for (size_t k = 0; k < nargs; k++) {
            char* u = wide_to_utf8(args[k]);
            int w = _snprintf(argline + off, sizeof(argline) - off - 1, " %s", u ? u : "?");
            if (w > 0) off += (size_t)w;
            free(u);
            if (off >= sizeof(argline) - 2) break;
        }
        argline[sizeof(argline) - 1] = '\0';
        elog("[run] %s%s", a0u ? a0u : "?", argline);
        free(a0u);
    }

    long long exit_code = -1, dur_ms = 0;
    int timed_out = 0;
    char* so = NULL, *se = NULL;
    int ok = run_command_w(exe, args, nargs, cwd, timeout_ms,
                           &exit_code, &timed_out, &so, &se, &dur_ms);

    elog("[run] -> exit %lld, %lldms%s", exit_code, dur_ms, timed_out ? " (超时击杀)" : "");

    sb_puts(out, ok ? "{\"ok\":true,\"runId\":\"c99\",\"exitCode\":"
                    : "{\"ok\":false,\"error\":\"执行失败\",\"exitCode\":");
    {
        char num[32];
        sprintf(num, "%lld", exit_code);
        sb_puts(out, num);
    }
    sb_puts(out, timed_out ? ",\"timedOut\":true" : ",\"timedOut\":false");
    sb_puts(out, ",\"durationMs\":");
    {
        char num[32];
        sprintf(num, "%lld", dur_ms);
        sb_puts(out, num);
    }
    sb_puts(out, ",\"stdout\":");
    sb_json_str(out, so ? so : "");
    sb_puts(out, ",\"stderr\":");
    sb_json_str(out, se ? se : "");
    sb_putc(out, '}');

    for (size_t k = 0; k < nargs; k++) free(args[k]);
    free(args);
    free(cwd);
    free(so);
    free(se);
}

static void h_detect(JV* body, SBuf* out) {
    WV dirs;
    memset(&dirs, 0, sizeof(dirs));
    JV* roots = jv_obj_get(body, "roots");
    if (roots && roots->type == JV_ARR) {
        for (size_t k = 0; k < roots->n; k++) {
            JV* r = roots->items[k];
            if (r && r->type == JV_STR && r->s[0]) {
                wchar_t* w = utf8_to_wide(r->s);
                wv_push_roots_and_ancestors(&dirs, w);
                free(w);
            }
        }
    }
    /* 默认探测目录 */
    {
        size_t need = wcslen(g_base) + 64;
        wchar_t* raw = (wchar_t*)malloc(need * sizeof(wchar_t));
        _snwprintf(raw, need, L"%s\\..\\..\\out\\cli-release", g_base);
        wchar_t* norm = path_normalize_w(raw);
        wv_push_unique(&dirs, norm);
        free(norm);
        free(raw);
    }
    wv_push_unique(&dirs, L"D:\\project\\lang\\SlangAllInOne\\out\\cli-release");
    wv_push_unique(&dirs, L"D:\\project\\test\\slang");

    sb_puts(out, "{\"ok\":true,\"found\":");
    const wchar_t* found = NULL;
    SBuf cands;
    sb_init(&cands);
    for (size_t k = 0; k < dirs.n; k++) {
        size_t need = wcslen(dirs.v[k]) + 16;
        wchar_t* cand = (wchar_t*)malloc(need * sizeof(wchar_t));
        _snwprintf(cand, need, L"%s\\slang.exe", dirs.v[k]);
        int ex = path_exists_w(cand);
        if (k) sb_putc(&cands, ',');
        sb_puts(&cands, "{\"path\":");
        sb_json_wstr(&cands, cand);
        sb_puts(&cands, ",\"exists\":");
        sb_puts(&cands, ex ? "true" : "false");
        sb_putc(&cands, '}');
        if (ex && !found) found = cand;
        else free(cand);
    }
    if (found) sb_json_wstr(out, found); else sb_puts(out, "null");
    sb_puts(out, ",\"candidates\":[");
    if (cands.len) sb_append(out, cands.p, cands.len);
    sb_putc(out, ']');
    sb_putc(out, '}');
    sb_free(&cands);
    wv_free(&dirs);
}

static void h_config(JV* body, SBuf* out) {
    JV* sp = jv_obj_get(body, "slangPath");
    if (!sp || sp->type != JV_STR || !sp->s[0]) { resp_err(out, "slangPath 为空"); return; }
    wchar_t* w = utf8_to_wide(sp->s);
    if (!path_exists_w(w)) {
        char msg[512];
        char* u = wide_to_utf8(w);
        _snprintf(msg, sizeof(msg), "slangPath 不存在: %s", u ? u : "");
        msg[sizeof(msg) - 1] = '\0';
        free(u);
        free(w);
        resp_err(out, msg);
        return;
    }
    set_slang_path_w(w);
    free(w);
    log_line("config", "会话已校准");
    sb_puts(out, "{\"ok\":true,\"slangPath\":");
    sb_json_wstr(out, g_slang);
    sb_puts(out, ",\"spmPath\":");
    if (g_spm) sb_json_wstr(out, g_spm); else sb_puts(out, "null");
    sb_putc(out, '}');
}

static void mkdirs_parent_w(const wchar_t* dest) {
    wchar_t* dir = path_parent_w(dest);
    if (!dir) return;
    /* 逐段创建 */
    for (wchar_t* p = dir; *p; p++) {
        if ((*p == L'\\' || *p == L'/') && p != dir && !(p[-1] == L':')) {
            wchar_t save = *p;
            *p = L'\0';
            if (wcslen(dir) > 2 && !dir_exists_w(dir)) CreateDirectoryW(dir, NULL);
            *p = save;
        }
    }
    if (!dir_exists_w(dir)) CreateDirectoryW(dir, NULL);
    free(dir);
}

static void h_copy(JV* body, SBuf* out) {
    JV* src = jv_obj_get(body, "src");
    JV* dst = jv_obj_get(body, "dest");
    if (!src || src->type != JV_STR || !src->s[0] || !dst || dst->type != JV_STR || !dst->s[0]) {
        resp_err(out, "src/dest 为空");
        return;
    }
    wchar_t* sw = utf8_to_wide(src->s);
    wchar_t* dw = utf8_to_wide(dst->s);
    if (!path_exists_w(sw)) {
        free(sw); free(dw);
        resp_err(out, "src 不存在");
        return;
    }
    mkdirs_parent_w(dw);
    if (CopyFileW(sw, dw, FALSE)) {
        sb_puts(out, "{\"ok\":true}");
        log_line("copy", "产物复制完成");
    } else {
        resp_err(out, "CopyFile 失败");
    }
    free(sw);
    free(dw);
}

static void h_exists(JV* body, SBuf* out) {
    JV* p = jv_obj_get(body, "path");
    if (!p || p->type != JV_STR || !p->s[0]) { resp_err(out, "path 为空"); return; }
    wchar_t* w = utf8_to_wide(p->s);
    sb_puts(out, "{\"ok\":true,\"exists\":");
    sb_puts(out, path_exists_w(w) ? "true" : "false");
    sb_putc(out, '}');
    free(w);
}

/* ---- /list：递归列出目录下的文件（默认 *.sl），供页面扫描工程内源文件 ---- */
static const char* const SL_SKIP_DIRS[] = {
    "node_modules", ".git", ".vs", ".idea", "__pycache__", ".doubao", "$RECYCLE.BIN"
};

static wchar_t wc_lower(wchar_t c) { return (c >= L'A' && c <= L'Z') ? c + 32 : c; }

/* 目录名是否在跳过清单（ASCII 大小写不敏感） */
static int sl_skip_dir(const wchar_t* name) {
    for (size_t i = 0; i < sizeof(SL_SKIP_DIRS) / sizeof(SL_SKIP_DIRS[0]); i++) {
        const char* a = SL_SKIP_DIRS[i];
        size_t k = 0;
        int eq = 1;
        for (; a[k]; k++) {
            wchar_t c = wc_lower(name[k]);
            char al = (a[k] >= 'A' && a[k] <= 'Z') ? (char)(a[k] + 32) : a[k];
            if (c != (wchar_t)(unsigned char)al) { eq = 0; break; }
        }
        if (eq && name[k] == L'\0') return 1;
    }
    return 0;
}

static void sl_list_walk(const wchar_t* dir, const wchar_t* rel, const wchar_t* ext,
                         SBuf* out, int* count, int* first, int depth) {
    if (depth > 8 || *count >= 5000) return;
    wchar_t pat[1024];
    _snwprintf(pat, 1024, L"%s\\*", dir);
    WIN32_FIND_DATAW fd;
    HANDLE h = FindFirstFileW(pat, &fd);
    if (h == INVALID_HANDLE_VALUE) return;
    do {
        const wchar_t* name = fd.cFileName;
        if (name[0] == L'.' && (name[1] == L'\0' || (name[1] == L'.' && name[2] == L'\0'))) continue;
        wchar_t child[1024];
        wchar_t childrel[1024];
        if (rel[0]) _snwprintf(childrel, 1024, L"%s/%s", rel, name);
        else        _snwprintf(childrel, 1024, L"%s", name);
        if (fd.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) {
            if (sl_skip_dir(name)) continue;
            _snwprintf(child, 1024, L"%s\\%s", dir, name);
            sl_list_walk(child, childrel, ext, out, count, first, depth + 1);
        } else {
            size_t nl = wcslen(name), el = wcslen(ext);
            if (nl < el) continue;
            int match = 1;
            for (size_t i = 0; i < el; i++) {
                if (wc_lower(name[nl - el + i]) != wc_lower(ext[i])) { match = 0; break; }
            }
            if (!match) continue;
            if (*count >= 5000) break;
            char* u = wide_to_utf8(childrel);
            for (char* q2 = u; *q2; q2++) { if (*q2 == '\\') *q2 = '/'; }
            if (!*first) sb_putc(out, ',');
            *first = 0;
            sb_json_str(out, u);
            free(u);
            (*count)++;
        }
    } while (FindNextFileW(h, &fd));
    FindClose(h);
}

static void h_list(JV* body, SBuf* out) {
    JV* p = jv_obj_get(body, "path");
    if (!p || p->type != JV_STR || !p->s[0]) { resp_err(out, "path 为空"); return; }
    JV* e = jv_obj_get(body, "ext");
    const char* ext = (e && e->type == JV_STR && e->s[0]) ? e->s : ".sl";
    wchar_t* extw = utf8_to_wide(ext);
    wchar_t* w = utf8_to_wide(p->s);
    if (!path_exists_w(w)) { resp_err(out, "目录不存在"); free(w); free(extw); return; }
    sb_puts(out, "{\"ok\":true,\"files\":[");
    int count = 0, first = 1;
    wchar_t emptyrel[2] = L"";
    sl_list_walk(w, emptyrel, extw, out, &count, &first, 0);
    char nb[16];
    _snprintf(nb, 16, "%d", count);
    sb_puts(out, "],\"count\":");
    sb_puts(out, nb);
    sb_putc(out, '}');
    free(w);
    free(extw);
}

/* ---- /read：读取文本文件（UTF-8，上限 2MB），供页面在只读场景打开 .sl 预览 ---- */
static void sb_json_utf8_data(SBuf* out, const char* data, size_t n) {
    sb_putc(out, '"');
    for (size_t i = 0; i < n; i++) {
        unsigned char c = (unsigned char)data[i];
        switch (c) {
            case '"':  sb_append(out, "\\\"", 2); break;
            case '\\': sb_append(out, "\\\\", 2); break;
            case '\b': sb_append(out, "\\b", 2); break;
            case '\f': sb_append(out, "\\f", 2); break;
            case '\n': sb_append(out, "\\n", 2); break;
            case '\r': sb_append(out, "\\r", 2); break;
            case '\t': sb_append(out, "\\t", 2); break;
            default:
                if (c < 0x20) {
                    char t[8];
                    _snprintf(t, 8, "\\u%04x", c);
                    sb_append(out, t, 6);
                } else {
                    sb_putc(out, (char)c);
                }
        }
    }
    sb_putc(out, '"');
}

static void h_read(JV* body, SBuf* out) {
    JV* p = jv_obj_get(body, "path");
    if (!p || p->type != JV_STR || !p->s[0]) { resp_err(out, "path 为空"); return; }
    wchar_t* w = utf8_to_wide(p->s);
    FILE* f = _wfopen(w, L"rb");
    free(w);
    if (!f) { resp_err(out, "打开文件失败（不存在或无权限）"); return; }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (sz < 0 || sz > 2 * 1024 * 1024) { fclose(f); resp_err(out, "文件为空或超过 2MB 上限"); return; }
    char* buf = (char*)malloc(sz > 0 ? (size_t)sz : 1);
    if (!buf) { fclose(f); resp_err(out, "内存不足"); return; }
    size_t rd = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    sb_puts(out, "{\"ok\":true,\"text\":");
    sb_json_utf8_data(out, buf, rd);
    sb_putc(out, '}');
    free(buf);
}

/* ---- /write：把 UTF-8 文本内容写盘（覆盖），供页面把 compileFiles 变更直接写回 .jsonc ---- */
static void h_write(JV* body, SBuf* out) {
    JV* p = jv_obj_get(body, "path");
    JV* c = jv_obj_get(body, "content");
    if (!p || p->type != JV_STR || !p->s[0] || !c || c->type != JV_STR) { resp_err(out, "path/content 为空"); return; }
    wchar_t* w = utf8_to_wide(p->s);
    FILE* f = _wfopen(w, L"wb");
    free(w);
    if (!f) { resp_err(out, "打开文件失败（路径无效、目录不存在或被占用）"); return; }
    size_t n = fwrite(c->s, 1, strlen(c->s), f);
    int closed = (fclose(f) == 0);
    if (!closed) { resp_err(out, "写入失败（fclose 错误）"); return; }
    sb_puts(out, "{\"ok\":true,\"bytes\":");
    char nb[24];
    _snprintf(nb, 24, "%zu", n);
    sb_puts(out, nb);
    sb_putc(out, '}');
}

/* ==================== HTTP 层 ==================== */

static void send_all(SOCKET s, const char* buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        int n = send(s, buf + off, (int)(len - off), 0);
        if (n <= 0) return;
        off += (size_t)n;
    }
}

static void send_response(SOCKET s, const char* body, size_t body_len) {
    char head[640];
    int hn = _snprintf(head, sizeof(head),
        "HTTP/1.1 200 OK\r\n"
        "Content-Type: application/json; charset=utf-8\r\n"
        "Access-Control-Allow-Origin: *\r\n"
        "Access-Control-Allow-Methods: GET,POST,OPTIONS\r\n"
        "Access-Control-Allow-Headers: Content-Type\r\n"
        "Access-Control-Allow-Private-Network: true\r\n"
        "Connection: close\r\n"
        "Content-Length: %zu\r\n"
        "\r\n", body_len);
    send_all(s, head, (size_t)hn);
    if (body_len) send_all(s, body, body_len);
}

static void handle_client(SOCKET c) {
    SBuf req;
    sb_init(&req);
    char tmp[8192];
    size_t header_end = 0;
    /* 读到头部结束 */
    for (;;) {
        int n = recv(c, tmp, sizeof(tmp), 0);
        if (n <= 0) { sb_free(&req); return; }
        sb_append(&req, tmp, (size_t)n);
        /* 找 \r\n\r\n */
        for (size_t k = header_end; k + 3 < req.len; k++) {
            if (req.p[k] == '\r' && req.p[k + 1] == '\n' && req.p[k + 2] == '\r' && req.p[k + 3] == '\n') {
                header_end = k + 4;
                goto got_headers;
            }
        }
        header_end = req.len > 3 ? req.len - 3 : 0;
        if (req.len > 65536) break; /* 头部异常大，放弃 */
    }
    return;
got_headers: {
        /* 解析请求行与方法 */
        char method[8] = { 0 };
        char path[512] = { 0 };
        sscanf(req.p, "%7s %511s", method, path);
        /* Content-Length */
        size_t content_len = 0;
        {
            const char* cl = strstr(req.p, "Content-Length:");
            if (!cl) cl = strstr(req.p, "content-length:");
            if (cl) content_len = (size_t)strtoul(cl + 15, NULL, 10);
            if (content_len > HTTP_BODY_CAP) content_len = HTTP_BODY_CAP;
        }
        /* 读满 body */
        while (req.len - header_end < content_len) {
            int n = recv(c, tmp, sizeof(tmp), 0);
            if (n <= 0) break;
            sb_append(&req, tmp, (size_t)n);
        }

        SBuf out;
        sb_init(&out);

        if (strcmp(method, "OPTIONS") == 0) {
            send_response(c, "{}", 2);
            sb_free(&req);
            sb_free(&out);
            return;
        }

        const char* body_ptr = req.p + header_end;
        size_t body_len = req.len - header_end;
        JV* jv = (body_len && content_len) ? jv_parse(body_ptr, body_len) : NULL;

        /* 去掉 query string */
        char* q = strchr(path, '?');
        if (q) *q = '\0';

        if (strcmp(method, "GET") == 0 && strcmp(path, "/health") == 0) {
            h_health(&out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/run") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_run(jv, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/start") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_start(jv, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/poll") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_poll(jv, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/kill") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_kill(jv, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/detect") == 0) {
            h_detect(jv, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/config") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_config(jv, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/copy") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_copy(jv, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/exists") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_exists(jv, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/list") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_list(jv, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/write") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_write(jv, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/read") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_read(jv, &out);
        } else {
            resp_err(&out, "not found");
        }
        jv_free(jv);
        send_response(c, out.p ? out.p : "{}", out.len);
        sb_free(&req);
        sb_free(&out);
    }
}

/* ==================== 监听器与 accept 循环（控制台/服务共用） ==================== */

static SOCKET make_listener(int port) {
    SOCKET s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (s == INVALID_SOCKET) {
        elog("[boot] socket 创建失败");
        return INVALID_SOCKET;
    }
    BOOL reuse = TRUE;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, (const char*)&reuse, sizeof(reuse));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((unsigned short)port);
    inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr);
    if (bind(s, (struct sockaddr*)&addr, sizeof(addr)) == SOCKET_ERROR) {
        elog("[boot] 端口 %d 绑定失败（可能已被占用：检查其他实例或 PowerShell 版桥接）", port);
        closesocket(s);
        return INVALID_SOCKET;
    }
    if (listen(s, 16) == SOCKET_ERROR) {
        elog("[boot] listen 失败");
        closesocket(s);
        return INVALID_SOCKET;
    }
    return s;
}

static HANDLE g_stop_event = NULL;

static void accept_loop(SOCKET s) {
    for (;;) {
        SOCKET c = accept(s, NULL, NULL);
        if (c == INVALID_SOCKET) {
            if (g_service) {
                /* 服务模式：监听 socket 被 STOP 处理器关闭后走到这里 */
                if (g_stop_event && WaitForSingleObject(g_stop_event, 0) == WAIT_OBJECT_0) break;
                Sleep(50);
                continue;
            }
            continue;
        }
        handle_client(c);
        closesocket(c);
    }
}

static void init_base_and_detect(void) {
    wchar_t exe[32768];
    GetModuleFileNameW(NULL, exe, 32768);
    g_base = path_parent_w(exe);
    detect_slang_defaults();
}

/* ==================== Windows 服务模式 ==================== */

#define SERVICE_NAME_W L"SLangPMService"

static SOCKET g_listen_sock = INVALID_SOCKET;
static SERVICE_STATUS g_svc_status;
static SERVICE_STATUS_HANDLE g_svc_handle = NULL;

static void svc_set_status(DWORD state, DWORD wait_hint) {
    g_svc_status.dwCurrentState = state;
    g_svc_status.dwWaitHint = wait_hint;
    g_svc_status.dwCheckPoint++;
    SetServiceStatus(g_svc_handle, &g_svc_status);
}

static void WINAPI svc_ctrl_handler(DWORD code) {
    if (code == SERVICE_CONTROL_STOP || code == SERVICE_CONTROL_SHUTDOWN) {
        svc_set_status(SERVICE_STOP_PENDING, 5000);
        if (g_stop_event) SetEvent(g_stop_event);
        if (g_listen_sock != INVALID_SOCKET) {
            closesocket(g_listen_sock); /* 让阻塞的 accept 立刻返回 */
            g_listen_sock = INVALID_SOCKET;
        }
    }
}

static void open_logfile(void) {
    size_t need = wcslen(g_base) + 32;
    wchar_t* p = (wchar_t*)malloc(need * sizeof(wchar_t));
    _snwprintf(p, need, L"%s\\slpm-server.log", g_base);
    /* 日志超 1MB 归零重写 */
    struct _stat64 st;
    if (_wstat64(p, &st) == 0 && st.st_size > 1024 * 1024) _wremove(p);
    g_log = _wfopen(p, L"ab");
    free(p);
}

static void WINAPI svc_main(DWORD argc, LPWSTR* argv) {
    (void)argc;
    (void)argv;
    g_svc_handle = RegisterServiceCtrlHandlerW(SERVICE_NAME_W, svc_ctrl_handler);
    if (!g_svc_handle) return;
    memset(&g_svc_status, 0, sizeof(g_svc_status));
    g_svc_status.dwServiceType = SERVICE_WIN32_OWN_PROCESS;
    svc_set_status(SERVICE_START_PENDING, 3000);

    g_service = 1;
    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
        svc_set_status(SERVICE_STOPPED, 0);
        return;
    }
    init_base_and_detect();
    open_logfile();
    elog("[service] 启动中…");
    g_listen_sock = make_listener(SERVER_PORT_DEFAULT);
    if (g_listen_sock == INVALID_SOCKET) {
        elog("[service] 监听失败，服务退出");
        svc_set_status(SERVICE_STOPPED, 0);
        return;
    }
    g_stop_event = CreateEventW(NULL, TRUE, FALSE, NULL);
    {
        char* u = wide_to_utf8(g_slang);
        elog("[service] 运行中 http://127.0.0.1:%d slang=%s", SERVER_PORT_DEFAULT, u ? u : "(未探测到)");
        free(u);
    }
    svc_set_status(SERVICE_RUNNING, 0);
    accept_loop(g_listen_sock);
    elog("[service] 收到停止指令，退出");
    if (g_log) { fclose(g_log); g_log = NULL; }
    svc_set_status(SERVICE_STOPPED, 0);
}

/* ==================== 入口 ==================== */

int main(int argc, char** argv) {
    /* 服务模式：slpm-server.exe --service（由 SCM 拉起） */
    if (argc > 1 && (strcmp(argv[1], "--service") == 0 || strcmp(argv[1], "-s") == 0)) {
        SERVICE_TABLE_ENTRYW te[2];
        te[0].lpServiceName = SERVICE_NAME_W;
        te[0].lpServiceProc = svc_main;
        te[1].lpServiceName = NULL;
        te[1].lpServiceProc = NULL;
        StartServiceCtrlDispatcherW(te);
        return 0;
    }

    /* 控制台模式：双击运行 / slpm-server.exe [端口] */
    SetConsoleOutputCP(65001);
    SetConsoleCP(65001);

    WSADATA wsa;
    if (WSAStartup(MAKEWORD(2, 2), &wsa) != 0) {
        printf("[boot] WSAStartup 失败\n");
        return 1;
    }

    init_base_and_detect();

    int port = SERVER_PORT_DEFAULT;
    if (argc > 1) port = atoi(argv[1]);

    SOCKET s = make_listener(port);
    if (s == INVALID_SOCKET) {
        printf("按回车关闭…\n");
        getchar();
        return 1;
    }

    printf("============================================================\n");
    printf("  SLang 工程管理 · 本地命令服务 (C99)\n");
    printf("  监听: http://127.0.0.1:%d\n", port);
    {
        char* u = wide_to_utf8(g_slang);
        printf("  slang: %s\n", u ? u : "(未探测到，页面点 🔎 检查 CLI)");
        free(u);
        u = wide_to_utf8(g_spm);
        printf("  spm:   %s\n", u ? u : "(未找到)");
        free(u);
    }
    printf("  回到浏览器页面，CLI 徽章会显示在线。本窗口即执行日志。\n");
    printf("  提示：运行 安装服务.ps1 可注册为 Windows 服务（开机自启、无需开窗口）。\n");
    printf("============================================================\n");
    fflush(stdout);

    accept_loop(s);
    return 0;
}
