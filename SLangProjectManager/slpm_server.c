/* ============================================================
 * slpm_server.c — SLang 工程管理 · 命令服务（C99 · 跨平台单文件）
 *
 * 2026-12-30 合并：原 slpm_server.c（Win32）与 slpm_server_linux.c（POSIX）
 * 合并为一个源文件。共享主干（JSON 解析 / 配置与 token / 全部端点 / HTTP 层）
 * 统一为 char* + UTF-8 API；平台差异收敛在两处：
 *   ① 头部 shim 层：Windows 宽字符转换 / x_fopen / x_stat / x_unlink / x_mkdir /
 *      dirent 适配 / socket 类型适配 / 兼容宏（本地文件与目录都用 UTF-8 路径直调）；
 *   ② #if 分支：进程栈（CreateProcess+Job 对象 vs fork/exec+进程组）、
 *      slang 探测候选、SCM 服务模式 vs 前台运行、main 入口差异。
 *
 * 端点（两平台协议完全一致）：
 *   GET  /health  {"ok":true,"bridge":"slang-pm-c99","slangPath":..,"spmPath":..,"root":..,"auth":..}
 *   POST /run     {"argv":["slang","compile","X"],"cwd":"..","timeoutSec":30}
 *                 → {"ok":true,"runId":"c99","exitCode":0,"timedOut":false,
 *                    "durationMs":512,"stdout":"..","stderr":".."}
 *   POST /start   {"argv":[..],"cwd":".."} → 异步 {"ok":true,"pid":1234}
 *   POST /poll    {"pid":1234} → {"ok":true,"running":..,"exitCode":..,"stdout":增量,"stderr":..}
 *   POST /kill    {"pid":1234} → 整树终止（Job / 进程组）{"ok":true}
 *   POST /detect  {"roots":[..]} → {"ok":true,"found":..,"candidates":[..]}
 *   POST /config  {"slangPath":".."} 或 {"root":".."} → 校准会话 / 默认工作根目录（持久化）
 *   POST /copy    {"src":"..","dest":".."} / POST /exists {"path":".."}
 *   POST /list    {"dir":"..","ext":".sl"} / POST /read {"path":".."} / POST /write {"path":"..","content":".."}
 *   GET  /token   → 当前 token 与来源（仅本机可查）
 *   POST /lsdir   {"path":"..|空"} → 远程目录定位（空 = $HOME / %USERPROFILE%）
 *   POST /tree    {"path":".."} → 远程整树扫描（深度 12 / 30000 条上限）
 *   GET  其它     → exe 同目录静态文件（单层文件名白名单，"/" 默认回 工程管理.html）
 *
 * 安全边界：默认仅监听 127.0.0.1（配置文件 listen=0.0.0.0 开放远程）；
 * 非回环来源的 POST 必须带授权 token（X-Slpm-Token 或 Authorization: Bearer）；
 * token 来源：slpm-server.jsonc 固定 token → 一直可用；未配置则动态生成 32 位 hex
 * 持久化到 slpm-token.txt（重启沿用，删除即重新生成）；/health 与 GET 静态页豁免；
 * /run 仅接受 argv[0] ∈ {slang, spm}；TCP 回环才信任 X-Real-IP（nginx 反代透传）。
 *
 * 编译：
 *   Linux:  gcc -O2 -Wall -Wextra -std=c99 slpm_server.c -o slpm-server
 *   Windows: cl /nologo /utf-8 /O2 /W4 /D_CRT_SECURE_NO_WARNINGS slpm_server.c
 *            /Fe:slpm-server.exe /link ws2_32.lib advapi32.lib
 * ============================================================ */
#if defined(_WIN32)
#define _CRT_RAND_S  /* rand_s：动态 token 随机源（无需额外链接库） */
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <windows.h>
#include <direct.h>
#else
#define _GNU_SOURCE /* strdup/readlink/usleep/strncasecmp/localtime_r/PATH_MAX（-std=c99 下需显式开启） */
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <signal.h>
#include <dirent.h>
#include <limits.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <sys/time.h>
#endif
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <stddef.h>
#include <stdarg.h>
#include <ctype.h>
#include <time.h>
#include <sys/stat.h>

#define SERVER_PORT_DEFAULT 7788
#define STDOUT_CAP (1024u * 1024u)          /* 单次执行输出截断上限 1MB */
#define HTTP_BODY_CAP (4u * 1024u * 1024u)  /* 请求体上限 4MB */
#define TIMEOUT_DEFAULT_MS 90000L
#define TIMEOUT_MAX_MS 600000L
#define TMP_PATH_CAP 520                    /* 临时输出文件路径缓冲 */

/* ==================== 平台适配层 ====================
 * 共享主干只写 char* + UTF-8；文件/目录访问一律走 x_* 包装。
 * ============================================================ */
#if defined(_WIN32)
typedef SOCKET sock_t;
#define INVALID_SOCK INVALID_SOCKET
#define close_sock(s) closesocket(s)
typedef int SL_SOCKLEN_T;
typedef DWORD pid_t;
typedef SSIZE_T ssize_t; /* POSIX ssize_t shim（basetsd.h 随 windows.h 引入） */
#define S_ISDIR(m) (((m) & _S_IFMT) == _S_IFDIR)
#define strdup _strdup
#define strcasecmp _stricmp
#define strncasecmp _strnicmp
#define PATH_MAX 32768
#define localtime_r(t, tm) localtime_s((tm), (t))
static int g_service = 0;   /* 1 = Windows 服务模式 */
static HANDLE g_stop_event = NULL;
#else
typedef int sock_t;
#define INVALID_SOCK (-1)
#define close_sock(s) close(s)
typedef socklen_t SL_SOCKLEN_T;
#endif

#if defined(_WIN32)
typedef struct _stat64 xstat_t;
#else
typedef struct stat xstat_t;
#endif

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

#if defined(_WIN32)
/* ==================== Windows 专属：宽字符缓冲 / 编码转换 / 文件目录 shim ==================== */

typedef struct { wchar_t* p; size_t len, cap; } WBuf;

static void wb_init(WBuf* b) { b->p = NULL; b->len = 0; b->cap = 0; }

static void wb_reserve(WBuf* b, size_t need) {
    if (b->len + need + 1 <= b->cap) return;
    size_t nc = b->cap ? b->cap : 256;
    while (nc < b->len + need + 1) nc *= 2;
    b->p = (wchar_t*)realloc(b->p, nc * sizeof(wchar_t));
    b->cap = nc;
}

static void wb_putc(WBuf* b, wchar_t c) {
    wb_reserve(b, 1);
    b->p[b->len++] = c;
    b->p[b->len] = L'\0';
}

static void wb_free(WBuf* b) { free(b->p); b->p = NULL; b->len = b->cap = 0; }

static wchar_t* utf8_to_wide(const char* s) {
    if (!s) return NULL;
    int n = MultiByteToWideChar(CP_UTF8, 0, s, -1, NULL, 0);
    if (n <= 0) return _wcsdup(L"");
    wchar_t* w = (wchar_t*)malloc((size_t)n * sizeof(wchar_t));
    if (w) MultiByteToWideChar(CP_UTF8, 0, s, -1, w, n);
    return w;
}

static char* wide_to_utf8(const wchar_t* s) {
    if (!s) return NULL;
    int n = WideCharToMultiByte(CP_UTF8, 0, s, -1, NULL, 0, NULL, NULL);
    if (n <= 0) return _strdup("");
    char* c = (char*)malloc((size_t)n);
    if (c) WideCharToMultiByte(CP_UTF8, 0, s, -1, c, n, NULL, NULL);
    return c;
}

/* UTF-8 路径的文件/目录访问 shim（共享主干统一从这里走，中文/非 ASCII 路径不丢码） */
static FILE* x_fopen(const char* path, const char* mode) {
    wchar_t* wp = utf8_to_wide(path);
    wchar_t wm[8];
    size_t k = 0;
    for (; mode[k] && k < 7; k++) wm[k] = (wchar_t)mode[k];
    wm[k] = L'\0';
    FILE* f = wp ? _wfopen(wp, wm) : NULL;
    free(wp);
    return f;
}

static int x_stat(const char* path, xstat_t* st) {
    wchar_t* wp = utf8_to_wide(path);
    int r = wp ? _wstat64(wp, st) : -1;
    free(wp);
    return r;
}

static int x_unlink(const char* path) {
    wchar_t* wp = utf8_to_wide(path);
    int r = wp ? _wremove(wp) : -1;
    free(wp);
    return r;
}

static int x_mkdir(const char* path) {
    wchar_t* wp = utf8_to_wide(path);
    int r = wp ? _wmkdir(wp) : -1;
    free(wp);
    return r;
}

/* dirent 适配：共享主干的 opendir/readdir/closedir 在 Windows 上走 FindFirstFileW */
struct dirent { char d_name[1024]; };

typedef struct {
    HANDLE h;
    WIN32_FIND_DATAW fd;
    int first;
    struct dirent ent;
} DIR;

static DIR* opendir(const char* path) {
    size_t need = strlen(path) + 8;
    wchar_t* pattern = (wchar_t*)malloc(need * sizeof(wchar_t));
    if (!pattern) return NULL;
    wchar_t* w = utf8_to_wide(path);
    _snwprintf(pattern, need, L"%s\\*", w ? w : L"");
    free(w);
    DIR* d = (DIR*)calloc(1, sizeof(DIR));
    if (!d) { free(pattern); return NULL; }
    d->h = FindFirstFileW(pattern, &d->fd);
    free(pattern);
    if (d->h == INVALID_HANDLE_VALUE) { free(d); return NULL; }
    d->first = 1;
    return d;
}

static struct dirent* readdir(DIR* d) {
    if (!d->first) {
        if (!FindNextFileW(d->h, &d->fd)) return NULL;
    }
    d->first = 0;
    char* u = wide_to_utf8(d->fd.cFileName);
    if (u) {
        size_t n = strlen(u);
        if (n >= sizeof(d->ent.d_name)) n = sizeof(d->ent.d_name) - 1;
        memcpy(d->ent.d_name, u, n);
        d->ent.d_name[n] = '\0';
        free(u);
        return &d->ent;
    }
    d->ent.d_name[0] = '\0';
    return &d->ent;
}

static void closedir(DIR* d) {
    if (d) {
        if (d->h != INVALID_HANDLE_VALUE) FindClose(d->h);
        free(d);
    }
}

#else
/* POSIX：x_* 直通（共享主干统一走 x_*，语义两平台一致） */
static FILE* x_fopen(const char* path, const char* mode) { return fopen(path, mode); }
static int x_stat(const char* path, xstat_t* st) { return stat(path, st); }
static int x_unlink(const char* path) { return unlink(path); }
static int x_mkdir(const char* path) { return mkdir(path, 0755); }
#endif


static char* dup_str(const char* s) { return strdup(s ? s : ""); }

/* ==================== 路径工具 ==================== */

static int path_exists(const char* p) {
    xstat_t st;
    return p && x_stat(p, &st) == 0;
}

static int dir_exists(const char* p) {
    xstat_t st;
    return p && x_stat(p, &st) == 0 && S_ISDIR(st.st_mode);
}

/* 取路径父目录（返回 malloc 串，无父返回 NULL；兼容 / 与 \） */
static char* path_parent(const char* p) {
    const char* last = NULL;
    for (const char* q = p; *q; q++) {
        if (*q == '/' || *q == '\\') last = q;
    }
    if (!last || last == p) return NULL;
    size_t n = (size_t)(last - p);
    /* 根目录 "/" 情形：父为 "/" */
    if (n == 0) n = 1;
    char* r = (char*)malloc(n + 1);
    memcpy(r, p, n);
    r[n] = '\0';
    return r;
}

/* 规范化绝对路径（目标不存在时回退为手工拼接的绝对路径） */
#if defined(_WIN32)
static char* path_normalize(const char* p) {
    wchar_t* w = utf8_to_wide(p);
    wchar_t buf[PATH_MAX];
    DWORD n = w ? GetFullPathNameW(w, PATH_MAX, buf, NULL) : 0;
    free(w);
    if (n > 0 && n < PATH_MAX) {
        char* u = wide_to_utf8(buf);
        if (u) return u;
    }
    /* 回退：已是绝对路径直接返回；否则按 CWD 拼 */
    if ((p[0] && p[1] == ':') || p[0] == '\\' || p[0] == '/') return dup_str(p);
    char cwd[PATH_MAX];
    if (!_getcwd(cwd, sizeof(cwd))) return dup_str(p);
    size_t need = strlen(cwd) + strlen(p) + 4;
    char* out = (char*)malloc(need);
    snprintf(out, need, "%s\\%s", cwd, p);
    return out;
}
#else
static char* path_normalize(const char* p) {
    char resolved[PATH_MAX];
    if (realpath(p, resolved) != NULL) return dup_str(resolved);
    /* realpath 失败（路径可能尚不存在）：按 CWD 拼绝对路径 */
    char cwd[PATH_MAX];
    if (!getcwd(cwd, sizeof(cwd))) return dup_str(p);
    if (p[0] == '/') return dup_str(p);
    size_t need = strlen(cwd) + strlen(p) + 2;
    char* out = (char*)malloc(need);
    snprintf(out, need, "%s/%s", cwd, p);
    return out;
}
#endif

#if defined(_WIN32)
static char* path_exe_dir(void) {
    wchar_t buf[PATH_MAX];
    DWORD n = GetModuleFileNameW(NULL, buf, PATH_MAX);
    if (n <= 0) return dup_str(".");
    buf[PATH_MAX - 1] = L'\0';
    char* u = wide_to_utf8(buf);
    char* dir = path_parent(u ? u : ".");
    free(u);
    return dir ? dir : dup_str(".");
}
#else
static char* path_exe_dir(void) {
    char buf[PATH_MAX];
    ssize_t n = readlink("/proc/self/exe", buf, sizeof(buf) - 1);
    if (n <= 0) return dup_str(".");
    buf[n] = '\0';
    char* dir = path_parent(buf);
    return dir ? dir : dup_str(".");
}
#endif

/* ==================== 日志（控制台 + 文件日志） ==================== */

static FILE* g_log = NULL;  /* slpm-server.log（UTF-8，超 1MB 归零） */

static void elog(const char* fmt, ...) {
    char buf[2048];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf) - 1, fmt, ap);
    va_end(ap);
    buf[sizeof(buf) - 1] = '\0';
    printf("%s\n", buf);
    fflush(stdout);
    if (g_log) {
        time_t t = time(NULL);
        struct tm tmv;
        localtime_r(&t, &tmv);
        fprintf(g_log, "[%04d-%02d-%02d %02d:%02d:%02d] %s\n",
                tmv.tm_year + 1900, tmv.tm_mon + 1, tmv.tm_mday,
                tmv.tm_hour, tmv.tm_min, tmv.tm_sec, buf);
        fflush(g_log);
    }
}

static void log_line(const char* tag, const char* msg) {
    elog("[%s] %s", tag, msg ? msg : "");
}

static void open_logfile(const char* base) {
    size_t need = strlen(base) + 32;
    char* p = (char*)malloc(need);
    snprintf(p, need, "%s/slpm-server.log", base);
    xstat_t st;
    if (x_stat(p, &st) == 0 && st.st_size > 1024 * 1024) x_unlink(p);
    g_log = x_fopen(p, "ab");
    free(p);
}
/* ==================== 最小 JSON 解析器 ====================
 * 支持 object/array/string(\u 转义)/number/true/false/null。
 * 与 Windows 版逐字同源；字符串保存为 UTF-8。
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
            if (!b.p) return dup_str("");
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
                    snprintf(t, sizeof(t), "\\u%04x", (unsigned)c);
                    sb_puts(b, t);
                } else {
                    sb_putc(b, (char)c);
                }
        }
    }
    sb_putc(b, '"');
}
/* ==================== 全局配置（slang/spm 路径会话） ==================== */

static char* g_slang = NULL;
static char* g_spm = NULL;
static char* g_base = NULL; /* exe 所在目录 */

static void set_slang_path(char* slang_path) {
    free(g_slang);
    g_slang = dup_str(slang_path);
    free(g_spm);
    g_spm = NULL;
    char* dir = path_parent(slang_path);
    if (dir) {
        size_t need = strlen(dir) + 16;
        char* cand = (char*)malloc(need);
        #if defined(_WIN32)

        snprintf(cand, need, "%s/spm.exe", dir);

        #else

        snprintf(cand, need, "%s/spm", dir);

        #endif
        if (path_exists(cand)) g_spm = cand;
        else free(cand);
        free(dir);
    }
}
#if defined(_WIN32)
static void detect_slang_defaults(void) {
    char* dirs[8];
    size_t nd = 0;
    /* 相对 exe 的开发目录：<base>\..\out\cli-release（dev 树布局） */
    {
        size_t need = strlen(g_base) + 64;
        char* raw = (char*)malloc(need);
        snprintf(raw, need, "%s/../out/cli-release", g_base);
        dirs[nd++] = path_normalize(raw);
        free(raw);
    }
    /* 部署布局：<base>\..\slang */
    {
        size_t need = strlen(g_base) + 64;
        char* raw = (char*)malloc(need);
        snprintf(raw, need, "%s/../slang", g_base);
        dirs[nd++] = path_normalize(raw);
        free(raw);
    }
    dirs[nd++] = dup_str("C:/slang");
    for (size_t k = 0; k < nd; k++) {
        size_t need = strlen(dirs[k]) + 16;
        char* cand = (char*)malloc(need);
        snprintf(cand, need, "%s/slang.exe", dirs[k]);
        if (path_exists(cand)) {
            set_slang_path(cand);
            free(cand);
            break;
        }
        free(cand);
    }
    for (size_t k = 0; k < nd; k++) free(dirs[k]);
}
#else
static void detect_slang_defaults(void) {
    char* dirs[8];
    size_t nd = 0;
    /* 相对 exe 的开发目录：<base>/../out/cli-release（dev 树布局） */
    {
        size_t need = strlen(g_base) + 64;
        char* raw = (char*)malloc(need);
        snprintf(raw, need, "%s/../out/cli-release", g_base);
        dirs[nd++] = path_normalize(raw);
        free(raw);
    }
    /* Linux 部署布局：<base>/../slang/slang（如 /opt/slpm-server → /opt/slang） */
    {
        size_t need = strlen(g_base) + 64;
        char* raw = (char*)malloc(need);
        snprintf(raw, need, "%s/../slang", g_base);
        dirs[nd++] = path_normalize(raw);
        free(raw);
    }
    dirs[nd++] = dup_str("/opt/slang");
    for (size_t k = 0; k < nd; k++) {
        size_t need = strlen(dirs[k]) + 16;
        char* cand = (char*)malloc(need);
        snprintf(cand, need, "%s/slang", dirs[k]);
        if (path_exists(cand)) {
            set_slang_path(cand);
            free(cand);
            break;
        }
        free(cand);
    }
    for (size_t k = 0; k < nd; k++) free(dirs[k]);
}
#endif
/* ==================== 会话配置（token / 根目录 / 监听） ====================
 * 配置文件 slpm-server.jsonc（与 exe 同目录）：
 *   { "listen": "0.0.0.0", "port": 7788, "token": "固定token或空", "root": "默认工作根目录或空" }
 * token 规则：
 *   - 配置了固定 token → 一直可用；
 *   - 未配置 → 首次启动从 /dev/urandom 生成 32 位 hex，持久化到 slpm-token.txt
 *     （重启沿用；删除该文件即重新生成）。
 * 授权边界：非回环来源的 POST 请求必须带 X-Slpm-Token 头（或 Authorization: Bearer）；
 *   /health 与 GET（静态页）豁免；/token 仅限本机查询。
 * ============================================================ */

static char* g_listen = NULL;    /* 监听地址，默认 127.0.0.1；远程访问需 0.0.0.0 */
static int   g_port_cfg = SERVER_PORT_DEFAULT;
static char* g_cfg_token = NULL; /* 配置文件里的固定 token（可空） */
static char* g_root = NULL;      /* 默认工作根目录（可空 = 页面自行定位） */
static char* g_token = NULL;     /* 实际生效 token（固定或动态） */

static char* config_path(char* buf, size_t cap) {
    snprintf(buf, cap, "%s/slpm-server.jsonc", g_base);
    buf[cap - 1] = '\0';
    return buf;
}

static char* token_file_path(char* buf, size_t cap) {
    snprintf(buf, cap, "%s/slpm-token.txt", g_base);
    buf[cap - 1] = '\0';
    return buf;
}

static void persist_config(void) {
    char path[PATH_MAX + 64];
    config_path(path, sizeof(path));
    /* 值经 JSON 转义后写入（listen/port/token/root 四键，缺省键写空值保结构） */
    SBuf b;
    sb_init(&b);
    sb_puts(&b, "{\n  \"listen\": ");
    sb_json_str(&b, g_listen ? g_listen : "127.0.0.1");
    sb_puts(&b, ",\n  \"port\": ");
    {
        char nb[16];
        snprintf(nb, sizeof(nb), "%d", g_port_cfg);
        sb_puts(&b, nb);
    }
    sb_puts(&b, ",\n  \"token\": ");
    sb_json_str(&b, g_cfg_token ? g_cfg_token : "");
    sb_puts(&b, ",\n  \"root\": ");
    sb_json_str(&b, g_root ? g_root : "");
    sb_puts(&b, "\n}\n");
    FILE* f = x_fopen(path, "wb");
    if (f) {
        fwrite(b.p, 1, b.len, f);
        fclose(f);
        elog("[config] 已写回 %s", path);
    } else {
        elog("[config] 写回失败（无写权限）：%s", path);
    }
    sb_free(&b);
}

static void load_config(void) {
    char path[PATH_MAX + 64];
    config_path(path, sizeof(path));
    FILE* f = x_fopen(path, "rb");
    if (!f) return;
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (sz <= 0 || sz > 64 * 1024) { fclose(f); return; }
    char* buf = (char*)malloc((size_t)sz + 1);
    size_t rd = fread(buf, 1, (size_t)sz, f);
    fclose(f);
    buf[rd] = '\0';
    JV* cfg = jv_parse(buf, rd);
    free(buf);
    if (!cfg || cfg->type != JV_OBJ) { jv_free(cfg); return; }
    JV* v;
    if ((v = jv_obj_get(cfg, "listen")) && v->type == JV_STR && v->s[0]) {
        free(g_listen);
        g_listen = dup_str(v->s);
    }
    if ((v = jv_obj_get(cfg, "port")) && v->type == JV_NUM && v->num > 0 && v->num < 65536) {
        g_port_cfg = (int)v->num;
    }
    if ((v = jv_obj_get(cfg, "token")) && v->type == JV_STR) {
        free(g_cfg_token);
        g_cfg_token = v->s[0] ? dup_str(v->s) : NULL;
    }
    if ((v = jv_obj_get(cfg, "root")) && v->type == JV_STR && v->s[0]) {
        free(g_root);
        g_root = dup_str(v->s);
    }
    jv_free(cfg);
    elog("[config] 已加载 %s（listen=%s port=%d root=%s）", path,
         g_listen ? g_listen : "127.0.0.1", g_port_cfg, g_root ? g_root : "(未配置)");
}

static void ensure_token(void) {
    /* ① 配置了固定 token：一直可用 */
    if (g_cfg_token && g_cfg_token[0]) {
        g_token = dup_str(g_cfg_token);
        elog("[token] 使用配置文件固定 token");
        return;
    }
    /* ② 动态生成：slpm-token.txt 持久化（重启沿用；删除即重新生成） */
    char path[PATH_MAX + 64];
    token_file_path(path, sizeof(path));
    FILE* f = x_fopen(path, "rb");
    if (f) {
        char t[256] = { 0 };
        size_t n = fread(t, 1, sizeof(t) - 1, f);
        fclose(f);
        while (n && (t[n - 1] == '\n' || t[n - 1] == '\r' || t[n - 1] == ' ' || t[n - 1] == '\t')) t[--n] = '\0';
        if (n >= 16) {
            g_token = dup_str(t);
            elog("[token] 沿用已生成的动态 token（%s）", path);
            return;
        }
    }
#if defined(_WIN32)
    unsigned int rnd[4];
    for (int k = 0; k < 4; k++) {
        if (rand_s(&rnd[k]) != 0) rnd[k] = (unsigned int)GetTickCount() ^ (unsigned int)(GetCurrentProcessId() * 2654435761u);
    }
#else
    unsigned char rnd[16];
    size_t got = 0;
    {
        FILE* u = x_fopen("/dev/urandom", "rb");
        if (u) {
            got = fread(rnd, 1, sizeof(rnd), u);
            fclose(u);
        }
    }
    if (got < sizeof(rnd)) {
        /* 兜底：时间+进程号混合（urandom 不可用的极简环境） */
        unsigned seed = (unsigned)time(NULL) ^ (unsigned)getpid();
        for (size_t k = got; k < sizeof(rnd); k++) {
            seed = seed * 1103515245u + 12345u;
            rnd[k] = (unsigned char)(seed >> 16);
        }
    }
#endif
    char hex[33];
    for (int k = 0; k < 16; k++) snprintf(hex + k * 2, 3, "%02x", ((unsigned char*)rnd)[k]);
    f = x_fopen(path, "wb");
    if (f) {
        fwrite(hex, 1, 32, f);
        fclose(f);
        #if !defined(_WIN32)

        chmod(path, 0600);

        #endif
        elog("[token] 已生成动态 token 并写入 %s（仅本机可查：/token）", path);
    } else {
        elog("[token] token 已生成（无法写 %s，重启会变化）", path);
    }
    g_token = dup_str(hex);
}
static int header_value(const char* head, size_t head_len, const char* name, char* out, size_t out_cap) {
    size_t nl = strlen(name);
    for (size_t k = 0; k + nl + 1 < head_len; k++) {
        if ((head[k] == '\n' || k == 0)) {
            size_t ls = (head[k] == '\n') ? k + 1 : k;
            if (head[ls] == '\r') ls++;
            if (ls + nl + 1 > head_len) break;
            int match = 1;
            for (size_t m = 0; m < nl; m++) {
                if (tolower((unsigned char)head[ls + m]) != tolower((unsigned char)name[m])) { match = 0; break; }
            }
            if (!match || head[ls + nl] != ':') continue;
            size_t vs = ls + nl + 1;
            while (vs < head_len && (head[vs] == ' ' || head[vs] == '\t')) vs++;
            size_t ve = vs;
            while (ve < head_len && head[ve] != '\r' && head[ve] != '\n') ve++;
            size_t vn = ve - vs;
            /* Authorization: Bearer xxx → 取 Bearer 之后 */
            if (vn > 7 && strncasecmp(head + vs, "Bearer ", 7) == 0) {
                vs += 7;
                while (vs < ve && head[vs] == ' ') vs++;
                vn = ve - vs;
            }
            if (vn >= out_cap) vn = out_cap - 1;
            memcpy(out, head + vs, vn);
            out[vn] = '\0';
            /* 去尾空白 */
            while (vn && (out[vn - 1] == ' ' || out[vn - 1] == '\t')) out[--vn] = '\0';
            return vn > 0;
        }
    }
    return 0;
}
/* ==================== 命令执行（进程组整树超时击杀） ==================== */

static void resp_err(SBuf* out, const char* msg); /* 前置声明（异步端点在本段使用） */

static volatile long g_spawn_seq = 0;

#if defined(_WIN32)
static long now_ms(void) {
    return (long)GetTickCount64();
}
#else
static long now_ms(void) {
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return (long)(ts.tv_sec * 1000L + ts.tv_nsec / 1000000L);
}
#endif

/* 生成临时目录下的输出文件路径（%TEMP% / $TMPDIR，UTF-8 返回） */
#if defined(_WIN32)
static void make_tmp_log_path(char* buf, size_t cap, const char* tag) {
    wchar_t tmpdir[520];
    DWORD n = GetTempPathW(510, tmpdir);
    if (n == 0 || n >= 510) wcscpy(tmpdir, L".");
    wchar_t wbuf[520];
    long seq = (long)InterlockedIncrement(&g_spawn_seq);
    _snwprintf(wbuf, 520, L"%sslpm_%hs_%lu_%ld.log", tmpdir, tag,
               (unsigned long)GetCurrentProcessId(), seq);
    char* u = wide_to_utf8(wbuf);
    snprintf(buf, cap, "%s", u ? u : ".");
    free(u);
}
#else
static void make_tmp_log_path(char* buf, size_t cap, const char* tag) {
    const char* tmpdir = getenv("TMPDIR");
    if (!tmpdir || !tmpdir[0]) tmpdir = "/tmp";
    long seq = __sync_add_and_fetch(&g_spawn_seq, 1);
    snprintf(buf, cap, "%s/slpm_%s_%ld_%ld.log", tmpdir, tag,
             (long)getpid(), seq);
    buf[cap - 1] = '\0';
}
#endif

/* 从临时输出文件追加读取增量（*offset 记已读位置），子进程写文件期间可安全共享读 */
#if defined(_WIN32)
static void append_file_delta(SBuf* dst, const char* path, long long* offset) {
    wchar_t* w = utf8_to_wide(path);
    HANDLE h = w ? CreateFileW(w, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE,
                               NULL, OPEN_EXISTING, 0, NULL) : INVALID_HANDLE_VALUE;
    free(w);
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
                    if (total + (long long)n > avail) n = (DWORD)(avail - total);
                    sb_append(dst, tmp, (size_t)n);
                    total += (long long)n;
                }
                *offset += total;
            }
        }
    }
    CloseHandle(h);
}
#else
static void append_file_delta(SBuf* dst, const char* path, long long* offset) {
    FILE* f = fopen(path, "rb");
    if (!f) return;
    if (fseek(f, 0, SEEK_END) == 0) {
        long sz = ftell(f);
        if (sz > 0) {
            long long avail = (long long)sz - *offset;
            if (avail > 0 && fseek(f, (long)*offset, SEEK_SET) == 0) {
                char tmp[8192];
                long long total = 0;
                size_t n;
                while (total < avail && (n = fread(tmp, 1, sizeof(tmp), f)) > 0) {
                    if (total + (long long)n > avail) n = (size_t)(avail - total);
                    sb_append(dst, tmp, n);
                    total += (long long)n;
                }
                *offset += total;
            }
        }
    }
    fclose(f);
}
#endif

static char* read_file_full(const char* path) {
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
    return b.p ? b.p : dup_str("");
}

/* ==================== 进程栈（两平台同一 char* API） ==================== */

#if defined(_WIN32)
/* ==================== 命令执行（Job 对象整树超时击杀） ==================== */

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
   文件重定向（等价 cmd 的 `> file`）两条通道都有输出。
   Job 对象：超时/终止时整树击杀 + 句柄关闭兜底。
   入参与 POSIX 分支一致（char* UTF-8），内部转宽字符。 */
static int spawn_common(const char* exe, char** args, size_t nargs, const char* cwd,
                        char* out_path, size_t out_cap, char* err_path, size_t err_cap,
                        pid_t* outPid, pid_t* outPgid, HANDLE* outProc, HANDLE* outJob,
                        char* errbuf, size_t errcap) {
    *outPid = 0;
    *outPgid = 0;
    *outProc = *outJob = NULL;
    errbuf[0] = '\0';

    make_tmp_log_path(out_path, out_cap, "out");
    make_tmp_log_path(err_path, err_cap, "err");

    /* UTF-8 → 宽字符（exe / 参数 / cwd / 输出路径） */
    wchar_t* wexe = utf8_to_wide(exe);
    wchar_t** wargs = (wchar_t**)calloc(nargs ? nargs : 1, sizeof(wchar_t*));
    for (size_t k = 0; k < nargs; k++) wargs[k] = utf8_to_wide(args[k] ? args[k] : "");
    wchar_t* wcwd = cwd ? utf8_to_wide(cwd) : NULL;

    /* 组命令行 */
    WBuf cl;
    wb_init(&cl);
    wb_quoted_arg(&cl, wexe);
    for (size_t k = 0; k < nargs; k++) {
        wb_putc(&cl, L' ');
        wb_quoted_arg(&cl, wargs[k]);
    }

    SECURITY_ATTRIBUTES sa;
    memset(&sa, 0, sizeof(sa));
    sa.nLength = sizeof(sa);
    sa.bInheritHandle = TRUE;

    wchar_t wop[TMP_PATH_CAP], wep[TMP_PATH_CAP];
    {
        wchar_t* t = utf8_to_wide(out_path);
        wcscpy(wop, t ? t : L"");
        free(t);
    }
    {
        wchar_t* t = utf8_to_wide(err_path);
        wcscpy(wep, t ? t : L"");
        free(t);
    }
    HANDLE of = CreateFileW(wop, GENERIC_WRITE, FILE_SHARE_READ, &sa,
                            CREATE_ALWAYS, 0, NULL);
    HANDLE ef = CreateFileW(wep, GENERIC_WRITE, FILE_SHARE_READ, &sa,
                            CREATE_ALWAYS, 0, NULL);
    if (of == INVALID_HANDLE_VALUE || ef == INVALID_HANDLE_VALUE) {
        _snprintf(errbuf, errcap, "CreateFile(临时输出文件) 失败 (GetLastError=%lu)", GetLastError());
        errbuf[errcap - 1] = '\0';
        if (of != INVALID_HANDLE_VALUE) CloseHandle(of);
        if (ef != INVALID_HANDLE_VALUE) CloseHandle(ef);
        wb_free(&cl);
        free(wexe);
        for (size_t k = 0; k < nargs; k++) free(wargs[k]);
        free(wargs);
        free(wcwd);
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
                             CREATE_NO_WINDOW, NULL, wcwd, &si, &pi);
    CloseHandle(of);
    CloseHandle(ef);
    if (nul != INVALID_HANDLE_VALUE) CloseHandle(nul);
    if (!ok) {
        _snprintf(errbuf, errcap, "CreateProcess 失败 (GetLastError=%lu)", GetLastError());
        errbuf[errcap - 1] = '\0';
        x_unlink(out_path);
        x_unlink(err_path);
        if (job) CloseHandle(job);
        wb_free(&cl);
        free(wexe);
        for (size_t k = 0; k < nargs; k++) free(wargs[k]);
        free(wargs);
        free(wcwd);
        return 0;
    }
    if (job) AssignProcessToJobObject(job, pi.hProcess);

    *outPid = (pid_t)pi.dwProcessId;
    *outPgid = *outPid;
    *outProc = pi.hProcess;
    *outJob = job;
    CloseHandle(pi.hThread);
    wb_free(&cl);
    free(wexe);
    for (size_t k = 0; k < nargs; k++) free(wargs[k]);
    free(wargs);
    free(wcwd);
    return 1;
}

/* 同步执行：等待退出并回收（/run 缓冲式用） */
static int run_command(const char* exe, char** args, size_t nargs,
                       const char* cwd, long timeout_ms,
                       long long* exit_code, int* timed_out,
                       char** out_stdout, char** out_stderr, long long* dur_ms) {
    char op[TMP_PATH_CAP], ep[TMP_PATH_CAP];
    HANDLE hP = NULL, hJ = NULL;
    pid_t pid = 0, pgid = 0;
    char errb[256];
    long t0 = now_ms();

    if (!spawn_common(exe, args, nargs, cwd, op, sizeof(op), ep, sizeof(ep),
                      &pid, &pgid, &hP, &hJ, errb, sizeof(errb))) {
        *exit_code = -1;
        *timed_out = 0;
        *dur_ms = 0;
        *out_stdout = dup_str("");
        *out_stderr = dup_str(errb);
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

    *dur_ms = now_ms() - t0;

    DWORD code = (DWORD)-1;
    GetExitCodeProcess(hP, &code);
    *exit_code = (long long)(signed long)code; /* 0x80000000 系按有符号处理 */

    CloseHandle(hP);
    if (hJ) CloseHandle(hJ); /* KILL_ON_JOB_CLOSE 兜底 */

    *out_stdout = read_file_full(op);
    *out_stderr = read_file_full(ep);
    x_unlink(op);
    x_unlink(ep);
    return 1;
}

#else
/* ==================== 命令执行（fork/exec + 进程组整树超时击杀） ==================== */

/* 启动进程（不等待）：stdout/stderr 重定向到临时文件。
   实测 slang 的 Front 日志与 VM println 只写控制台，不写继承的管道；
   文件重定向（等价 shell 的 `> file`）两条通道都有输出。
   子进程 setpgid(0,0) 独立进程组，终止时 kill(-pgid) 整树击杀。 */
static int spawn_common(const char* exe, char** args, size_t nargs, const char* cwd,
                        char* out_path, size_t out_cap, char* err_path, size_t err_cap,
                        pid_t* outPid, pid_t* outPgid, char* errbuf, size_t errcap) {
    *outPid = 0;
    *outPgid = 0;
    errbuf[0] = '\0';

    make_tmp_log_path(out_path, out_cap, "out");
    make_tmp_log_path(err_path, err_cap, "err");
    int of = open(out_path, O_CREAT | O_WRONLY | O_TRUNC, 0644);
    int ef = open(err_path, O_CREAT | O_WRONLY | O_TRUNC, 0644);
    if (of < 0 || ef < 0) {
        snprintf(errbuf, errcap, "open(临时输出文件) 失败 (errno=%d)", errno);
        errbuf[errcap - 1] = '\0';
        if (of >= 0) close(of);
        if (ef >= 0) close(ef);
        return 0;
    }
    int devnull = open("/dev/null", O_RDONLY);

    /* 组 argv（execv 用，无需 shell 转义） */
    size_t argc = nargs + 2;
    char** argv = (char**)calloc(argc, sizeof(char*));
    argv[0] = (char*)exe;
    for (size_t k = 0; k < nargs; k++) argv[k + 1] = args[k];
    argv[argc - 1] = NULL;

    pid_t pid = fork();
    if (pid < 0) {
        snprintf(errbuf, errcap, "fork 失败 (errno=%d)", errno);
        errbuf[errcap - 1] = '\0';
        close(of); close(ef);
        if (devnull >= 0) close(devnull);
        free(argv);
        x_unlink(out_path);
        x_unlink(err_path);
        return 0;
    }
    if (pid == 0) {
        /* 子进程：独立进程组 + 重定向 + chdir + exec */
        setpgid(0, 0);
        if (devnull >= 0) { dup2(devnull, STDIN_FILENO); close(devnull); }
        dup2(of, STDOUT_FILENO);
        dup2(ef, STDERR_FILENO);
        close(of); close(ef);
        if (cwd && chdir(cwd) != 0) _exit(126);
        execv(exe, argv);
        _exit(127);
    }
    close(of); close(ef);
    if (devnull >= 0) close(devnull);
    free(argv);

    /* 父侧也设一次进程组（消除 fork/setpgid 竞态窗口；失败忽略） */
    setpgid(pid, pid);

    *outPid = pid;
    *outPgid = pid;
    return 1;
}

/* 同步执行：等待退出并回收（/run 缓冲式用） */
static int run_command(const char* exe, char** args, size_t nargs,
                       const char* cwd, long timeout_ms,
                       long long* exit_code, int* timed_out,
                       char** out_stdout, char** out_stderr, long long* dur_ms) {
    char op[TMP_PATH_CAP], ep[TMP_PATH_CAP];
    pid_t pid = 0, pgid = 0;
    char errb[256];
    long t0 = now_ms();

    if (!spawn_common(exe, args, nargs, cwd, op, sizeof(op), ep, sizeof(ep),
                      &pid, &pgid, errb, sizeof(errb))) {
        *exit_code = -1;
        *timed_out = 0;
        *dur_ms = 0;
        *out_stdout = dup_str("");
        *out_stderr = dup_str(errb);
        return 0;
    }

    int status = 0;
    pid_t r = 0;
    *timed_out = 0;
    for (;;) {
        r = waitpid(pid, &status, WNOHANG);
        if (r == pid) break;
        if (r < 0 && errno == EINTR) continue;
        if (r < 0) { /* waitpid 异常：按 -1 收场 */
            *exit_code = -1;
            break;
        }
        if (now_ms() - t0 > timeout_ms) {
            *timed_out = 1;
            kill(-pgid, SIGKILL);
            kill(pid, SIGKILL);
            /* 最多再等 5s 收尸 */
            long kill_t0 = now_ms();
            for (;;) {
                r = waitpid(pid, &status, WNOHANG);
                if (r == pid || (r < 0 && errno != EINTR)) break;
                if (now_ms() - kill_t0 > 5000) break;
                usleep(20000);
            }
            break;
        }
        usleep(20000);
    }

    *dur_ms = now_ms() - t0;

    if (r == pid && WIFEXITED(status)) *exit_code = WEXITSTATUS(status);
    else if (r == pid && WIFSIGNALED(status)) *exit_code = 128 + WTERMSIG(status);
    else if (*exit_code < 0 && !*timed_out) *exit_code = -1;
    else if (*timed_out && !(r == pid && WIFEXITED(status))) *exit_code = -1;

    *out_stdout = read_file_full(op);
    *out_stderr = read_file_full(ep);
    x_unlink(op);
    x_unlink(ep);
    return 1;
}
#endif

/* ==================== 异步进程表（/start /poll /kill） ==================== */

typedef struct {
    int used, done;
    pid_t pid, pgid;
    char out_path[TMP_PATH_CAP];
    char err_path[TMP_PATH_CAP];
    long long out_off, err_off; /* 已读偏移，poll 增量回传 */
    long long exit_code;
    long long start_ms;
#if defined(_WIN32)
    HANDLE hProcess, hJob;
#endif
} AProc;

#define APROC_MAX 8
static AProc g_procs[APROC_MAX];

static AProc* aproc_find(pid_t pid) {
    for (int k = 0; k < APROC_MAX; k++) {
        if (g_procs[k].used && g_procs[k].pid == pid) return &g_procs[k];
    }
    return NULL;
}

static void aproc_release(AProc* a) {
    if (a->out_path[0]) x_unlink(a->out_path);
    if (a->err_path[0]) x_unlink(a->err_path);
#if defined(_WIN32)
    if (a->hProcess) { CloseHandle(a->hProcess); a->hProcess = NULL; }
    if (a->hJob) { CloseHandle(a->hJob); a->hJob = NULL; }
#endif
    memset(a, 0, sizeof(AProc));
}

static void aproc_check_done(AProc* a) {
    if (a->done) return;
#if defined(_WIN32)
    if (WaitForSingleObject(a->hProcess, 0) == WAIT_OBJECT_0) {
        DWORD code = (DWORD)-1;
        GetExitCodeProcess(a->hProcess, &code);
        a->exit_code = (long long)(signed long)code;
        if (a->hProcess) { CloseHandle(a->hProcess); a->hProcess = NULL; }
        a->done = 1;
        elog("[async] pid %lu 结束，exit %lld", (unsigned long)a->pid, a->exit_code);
    }
#else
    int status = 0;
    pid_t r = waitpid(a->pid, &status, WNOHANG);
    if (r == a->pid) {
        if (WIFEXITED(status)) a->exit_code = WEXITSTATUS(status);
        else if (WIFSIGNALED(status)) a->exit_code = 128 + WTERMSIG(status);
        else a->exit_code = -1;
        a->done = 1;
        elog("[async] pid %ld 结束，exit %lld", (long)a->pid, a->exit_code);
    } else if (r < 0 && errno == ECHILD) {
        /* 已被回收（理论不可达）：标记结束防泄漏 */
        a->exit_code = -1;
        a->done = 1;
    }
#endif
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

/* argv 载荷转字符串数组（调用方负责释放） */
static char** jv_argv_to_args(JV* av, size_t* out_n) {
    size_t nargs = av->n - 1;
    char** args = (char**)calloc(nargs ? nargs : 1, sizeof(char*));
    for (size_t k = 0; k < nargs; k++) {
        JV* it = av->items[k + 1];
        args[k] = (it && it->type == JV_STR) ? dup_str(it->s) : dup_str("");
    }
    *out_n = nargs;
    return args;
}

static void h_start(JV* body, SBuf* out) {
    JV* av = jv_obj_get(body, "argv");
    if (!av || av->type != JV_ARR || av->n < 1) { resp_err(out, "缺少 argv"); return; }
    JV* a0 = av->items[0];
    if (!a0 || a0->type != JV_STR || (strcmp(a0->s, "slang") != 0 && strcmp(a0->s, "spm") != 0)) {
        resp_err(out, "argv[0] 必须是 slang 或 spm");
        return;
    }
    const char* exe = NULL;
    if (strcmp(a0->s, "spm") == 0 && g_spm) exe = g_spm;
    else exe = g_slang;
    if (!exe) {
#if defined(_WIN32)
        resp_err(out, "未找到 slang.exe（请先在页面点 🔎 检查 CLI）");
#else
        resp_err(out, "未找到 slang（请先在页面点 🔎 检查 CLI）");
#endif
        return;
    }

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

    size_t nargs = 0;
    char** args = jv_argv_to_args(av, &nargs);
    char* cwd = NULL;
    {
        JV* c = jv_obj_get(body, "cwd");
        const char* cs = (c && c->type == JV_STR) ? c->s : "";
        char msg[700];
        if (!cs[0] || !dir_exists(cs)) {
            if (!cs[0]) snprintf(msg, sizeof(msg), "缺少 cwd（CLI 工作目录）");
            else snprintf(msg, sizeof(msg), "cwd 不存在或不是目录：%s", cs);
            msg[sizeof(msg) - 1] = '\0';
            for (size_t k = 0; k < nargs; k++) free(args[k]);
            free(args);
            resp_err(out, msg);
            return;
        }
        cwd = dup_str(cs);
    }

    char errb[256];
    pid_t pid = 0, pgid = 0;
    long q = now_ms();
#if defined(_WIN32)
    HANDLE hP = NULL, hJ = NULL;
    if (!spawn_common(exe, args, nargs, cwd,
                      slot->out_path, sizeof(slot->out_path), slot->err_path, sizeof(slot->err_path),
                      &pid, &pgid, &hP, &hJ, errb, sizeof(errb))) {
#else
    if (!spawn_common(exe, args, nargs, cwd,
                      slot->out_path, sizeof(slot->out_path), slot->err_path, sizeof(slot->err_path),
                      &pid, &pgid, errb, sizeof(errb))) {
#endif
        slot->out_path[0] = '\0';
        slot->err_path[0] = '\0';
        resp_err(out, errb);
    } else {
        slot->used = 1;
        slot->done = 0;
        slot->pid = pid;
        slot->pgid = pgid;
        slot->out_off = 0;
        slot->err_off = 0;
        slot->exit_code = -1;
        slot->start_ms = q;
#if defined(_WIN32)
        slot->hProcess = hP;
        slot->hJob = hJ;
#endif
        /* 日志 */
        {
            char argline[512];
            size_t off = 0;
            argline[0] = '\0';
            for (size_t k = 0; k < nargs; k++) {
                int w = snprintf(argline + off, sizeof(argline) - off - 1, " %s", args[k] ? args[k] : "?");
                if (w > 0) off += (size_t)w;
                if (off >= sizeof(argline) - 2) break;
            }
            argline[sizeof(argline) - 1] = '\0';
#if defined(_WIN32)
            elog("[start] pid %lu: %s%s [异步]", (unsigned long)pid, exe, argline);
#else
            elog("[start] pid %ld: %s%s [异步]", (long)pid, exe, argline);
#endif
        }
        {
            char num[32];
#if defined(_WIN32)
            snprintf(num, sizeof(num), "%lu", (unsigned long)pid);
#else
            snprintf(num, sizeof(num), "%ld", (long)pid);
#endif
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
    AProc* a = pid > 0 ? aproc_find((pid_t)pid) : NULL;
    if (!a) { resp_err(out, "进程不存在或已被回收"); return; }
    aproc_check_done(a);
    sb_puts(out, "{\"ok\":true,\"running\":");
    sb_puts(out, a->done ? "false" : "true");
    sb_puts(out, ",\"exitCode\":");
    if (a->done) {
        char num[32];
        snprintf(num, sizeof(num), "%lld", a->exit_code);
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
    AProc* a = pid > 0 ? aproc_find((pid_t)pid) : NULL;
    if (!a) { resp_err(out, "进程不存在或已被回收"); return; }
    if (a->done) {
        sb_puts(out, "{\"ok\":true,\"already\":true}");
        return;
    }
#if defined(_WIN32)
    if (a->hJob) TerminateJobObject(a->hJob, (UINT)-1);      /* Job 整树终止 */
    if (a->hProcess) TerminateProcess(a->hProcess, (UINT)-1); /* 兜底 */
    elog("[kill] pid %lu 已发送整树终止", (unsigned long)a->pid);
#else
    if (a->pgid > 0) kill(-a->pgid, SIGKILL); /* 进程组整树终止 */
    kill(a->pid, SIGKILL);
    elog("[kill] pid %ld 已发送整树终止", (long)a->pid);
#endif
    sb_puts(out, "{\"ok\":true}");
}

/* ==================== 目录列表工具（detect 用） ==================== */

typedef struct { char** v; size_t n, cap; } SV;

static void sv_push_unique(SV* w, const char* s) {
    for (size_t k = 0; k < w->n; k++) {
        if (strcmp(w->v[k], s) == 0) return;
    }
    if (w->n == w->cap) {
        w->cap = w->cap ? w->cap * 2 : 16;
        w->v = (char**)realloc(w->v, w->cap * sizeof(char*));
    }
    w->v[w->n++] = dup_str(s);
}

static void sv_free(SV* w) {
    for (size_t k = 0; k < w->n; k++) free(w->v[k]);
    free(w->v);
    w->v = NULL;
    w->n = w->cap = 0;
}

static void sv_push_roots_and_ancestors(SV* w, const char* root) {
    char* full = path_normalize(root);
    sv_push_unique(w, full);
    char* p1 = path_parent(full);
    if (p1) {
        sv_push_unique(w, p1);
        char* p2 = path_parent(p1);
        if (p2) sv_push_unique(w, p2);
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
    if (g_slang) sb_json_str(out, g_slang); else sb_puts(out, "null");
    sb_puts(out, ",\"spmPath\":");
    if (g_spm) sb_json_str(out, g_spm); else sb_puts(out, "null");
    sb_puts(out, ",\"root\":");
    if (g_root) sb_json_str(out, g_root); else sb_puts(out, "null");
    sb_puts(out, ",\"auth\":");
    sb_puts(out, g_token ? "true" : "false");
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
    const char* exe = NULL;
    if (strcmp(a0->s, "spm") == 0 && g_spm) exe = g_spm;
    else exe = g_slang;
    if (!exe) { resp_err(out, "未找到 slang（请先在页面点 🔎 检查 CLI）"); return; }

    size_t nargs = 0;
    char** args = jv_argv_to_args(av, &nargs);

    /* cwd：必须显式给出且真实存在——绝不静默回落到服务自身目录
       （否则会以服务目录为基准拼出误导性的 "project anchor not found"） */
    char* cwd = NULL;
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
        if (!dir_exists(cs)) {
            snprintf(msg, sizeof(msg), "cwd 不存在或不是目录：%s", cs);
            msg[sizeof(msg) - 1] = '\0';
            for (size_t k = 0; k < nargs; k++) free(args[k]);
            free(args);
            resp_err(out, msg);
            return;
        }
        cwd = dup_str(cs);
    }

    long timeout_ms = jv_int(jv_obj_get(body, "timeoutSec"), 90) * 1000L;
    if (timeout_ms <= 0 || timeout_ms > TIMEOUT_MAX_MS) timeout_ms = TIMEOUT_DEFAULT_MS;

    /* 执行日志 */
    {
        char argline[1024];
        size_t off = 0;
        argline[0] = '\0';
        for (size_t k = 0; k < nargs; k++) {
            int w = snprintf(argline + off, sizeof(argline) - off - 1, " %s", args[k] ? args[k] : "?");
            if (w > 0) off += (size_t)w;
            if (off >= sizeof(argline) - 2) break;
        }
        argline[sizeof(argline) - 1] = '\0';
        elog("[run] %s%s", exe, argline);
    }

    long long exit_code = -1, dur_ms = 0;
    int timed_out = 0;
    char* so = NULL, *se = NULL;
    int ok = run_command(exe, args, nargs, cwd, timeout_ms,
                         &exit_code, &timed_out, &so, &se, &dur_ms);

    elog("[run] -> exit %lld, %lldms%s", exit_code, dur_ms, timed_out ? " (超时击杀)" : "");

    sb_puts(out, ok ? "{\"ok\":true,\"runId\":\"c99\",\"exitCode\":"
                    : "{\"ok\":false,\"error\":\"执行失败\",\"exitCode\":");
    {
        char num[32];
        snprintf(num, sizeof(num), "%lld", exit_code);
        sb_puts(out, num);
    }
    sb_puts(out, timed_out ? ",\"timedOut\":true" : ",\"timedOut\":false");
    sb_puts(out, ",\"durationMs\":");
    {
        char num[32];
        snprintf(num, sizeof(num), "%lld", dur_ms);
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
    SV dirs;
    memset(&dirs, 0, sizeof(dirs));
    JV* roots = jv_obj_get(body, "roots");
    if (roots && roots->type == JV_ARR) {
        for (size_t k = 0; k < roots->n; k++) {
            JV* r = roots->items[k];
            if (r && r->type == JV_STR && r->s[0]) {
                sv_push_roots_and_ancestors(&dirs, r->s);
            }
        }
    }
    /* 默认探测目录（Linux 部署布局优先） */
    {
        size_t need = strlen(g_base) + 64;
        char* raw = (char*)malloc(need);
        snprintf(raw, need, "%s/../slang", g_base);
        char* norm = path_normalize(raw);
        sv_push_unique(&dirs, norm);
        free(norm);
        free(raw);
    }
    #if defined(_WIN32)

    sv_push_unique(&dirs, "C:/slang");

    #else

    sv_push_unique(&dirs, "/opt/slang");

    #endif

    sb_puts(out, "{\"ok\":true,\"found\":");
    const char* found = NULL;
    SBuf cands;
    sb_init(&cands);
    for (size_t k = 0; k < dirs.n; k++) {
        size_t need = strlen(dirs.v[k]) + 16;
        char* cand = (char*)malloc(need);
        snprintf(cand, need, "%s/slang", dirs.v[k]);
        int ex = path_exists(cand);
        if (k) sb_putc(&cands, ',');
        sb_puts(&cands, "{\"path\":");
        sb_json_str(&cands, cand);
        sb_puts(&cands, ",\"exists\":");
        sb_puts(&cands, ex ? "true" : "false");
        sb_putc(&cands, '}');
        if (ex && !found) found = cand;
        else free(cand);
    }
    if (found) sb_json_str(out, found); else sb_puts(out, "null");
    sb_puts(out, ",\"candidates\":[");
    if (cands.len) sb_append(out, cands.p, cands.len);
    sb_putc(out, ']');
    sb_putc(out, '}');
    sb_free(&cands);
    sv_free(&dirs);
}
static void h_config(JV* body, SBuf* out) {
    JV* sp = jv_obj_get(body, "slangPath");
    JV* rt = jv_obj_get(body, "root");
    if (rt && rt->type == JV_STR) {
        /* 设置默认工作根目录：空串清除；非空必须真实存在；写回配置文件持久化 */
        if (rt->s[0] && !dir_exists(rt->s)) {
            char msg[512];
            snprintf(msg, sizeof(msg), "root 不存在或不是目录: %s", rt->s);
            msg[sizeof(msg) - 1] = '\0';
            resp_err(out, msg);
            return;
        }
        free(g_root);
        g_root = rt->s[0] ? dup_str(rt->s) : NULL;
        persist_config();
        log_line("config", "默认工作根目录已更新并持久化");
    }
    if (sp) {
        if (sp->type != JV_STR || !sp->s[0]) { resp_err(out, "slangPath 为空"); return; }
        if (!path_exists(sp->s)) {
            char msg[512];
            snprintf(msg, sizeof(msg), "slangPath 不存在: %s", sp->s);
            msg[sizeof(msg) - 1] = '\0';
            resp_err(out, msg);
            return;
        }
        set_slang_path(sp->s);
        log_line("config", "会话已校准");
    }
    sb_puts(out, "{\"ok\":true,\"slangPath\":");
    if (g_slang) sb_json_str(out, g_slang); else sb_puts(out, "null");
    sb_puts(out, ",\"spmPath\":");
    if (g_spm) sb_json_str(out, g_spm); else sb_puts(out, "null");
    sb_puts(out, ",\"root\":");
    if (g_root) sb_json_str(out, g_root); else sb_puts(out, "null");
    sb_putc(out, '}');
}
static void mkdirs_parent(const char* dest) {
    char* dir = path_parent(dest);
    if (!dir) return;
    /* 逐段创建 */
    for (char* p = dir; *p; p++) {
        if ((*p == '/' || *p == '\\') && p != dir) {
            *p = '\0';
            if (strlen(dir) > 1 && !dir_exists(dir)) x_mkdir(dir);
            *p = '/';
        }
    }
    if (!dir_exists(dir)) x_mkdir(dir);
    free(dir);
}

static void h_copy(JV* body, SBuf* out) {
    JV* src = jv_obj_get(body, "src");
    JV* dst = jv_obj_get(body, "dest");
    if (!src || src->type != JV_STR || !src->s[0] || !dst || dst->type != JV_STR || !dst->s[0]) {
        resp_err(out, "src/dest 为空");
        return;
    }
    if (!path_exists(src->s)) {
        resp_err(out, "src 不存在");
        return;
    }
    mkdirs_parent(dst->s);
    FILE* fi = x_fopen(src->s, "rb");
    if (!fi) { resp_err(out, "src 打开失败"); return; }
    FILE* fo = x_fopen(dst->s, "wb");
    if (!fo) { fclose(fi); resp_err(out, "dest 打开失败（目录不存在或无权限）"); return; }
    char buf[65536];
    size_t n;
    int ok = 1;
    while ((n = fread(buf, 1, sizeof(buf), fi)) > 0) {
        if (fwrite(buf, 1, n, fo) != n) { ok = 0; break; }
    }
    fclose(fi);
    if (fclose(fo) != 0) ok = 0;
    if (ok) {
        sb_puts(out, "{\"ok\":true}");
        log_line("copy", "产物复制完成");
    } else {
        resp_err(out, "复制失败（写盘错误）");
    }
}

static void h_exists(JV* body, SBuf* out) {
    JV* p = jv_obj_get(body, "path");
    if (!p || p->type != JV_STR || !p->s[0]) { resp_err(out, "path 为空"); return; }
    sb_puts(out, "{\"ok\":true,\"exists\":");
    sb_puts(out, path_exists(p->s) ? "true" : "false");
    sb_putc(out, '}');
}
/* ---- /list：递归列出目录下的文件（默认 *.sl），供页面扫描工程内源文件 ---- */
static const char* const SL_SKIP_DIRS[] = {
    "node_modules", ".git", ".vs", ".idea", "__pycache__", ".doubao"
};

static int sl_skip_dir(const char* name) {
    for (size_t i = 0; i < sizeof(SL_SKIP_DIRS) / sizeof(SL_SKIP_DIRS[0]); i++) {
        if (strcmp(name, SL_SKIP_DIRS[i]) == 0) return 1;
    }
    return 0;
}

static int ext_match_ci(const char* name, const char* ext) {
    size_t nl = strlen(name), el = strlen(ext);
    if (nl < el) return 0;
    for (size_t i = 0; i < el; i++) {
        if (tolower((unsigned char)name[nl - el + i]) != tolower((unsigned char)ext[i])) return 0;
    }
    return 1;
}

static void sl_list_walk(const char* dir, const char* rel, const char* ext,
                         SBuf* out, int* count, int* first, int depth) {
    if (depth > 8 || *count >= 5000) return;
    DIR* d = opendir(dir);
    if (!d) return;
    struct dirent* e;
    while ((e = readdir(d)) != NULL) {
        const char* name = e->d_name;
        if (name[0] == '.' && (name[1] == '\0' || (name[1] == '.' && name[2] == '\0'))) continue;
        char child[1024];
        char childrel[1024];
        if (rel[0]) snprintf(childrel, sizeof(childrel), "%s/%s", rel, name);
        else        snprintf(childrel, sizeof(childrel), "%s", name);
        snprintf(child, sizeof(child), "%s/%s", dir, name);
        xstat_t st;
        if (x_stat(child, &st) != 0) continue;
        if (S_ISDIR(st.st_mode)) {
            if (sl_skip_dir(name)) continue;
            sl_list_walk(child, childrel, ext, out, count, first, depth + 1);
        } else {
            if (!ext_match_ci(name, ext)) continue;
            if (*count >= 5000) break;
            if (!*first) sb_putc(out, ',');
            *first = 0;
            sb_json_str(out, childrel);
            (*count)++;
        }
    }
    closedir(d);
}

static void h_list(JV* body, SBuf* out) {
    JV* p = jv_obj_get(body, "path");
    if (!p || p->type != JV_STR || !p->s[0]) { resp_err(out, "path 为空"); return; }
    JV* e = jv_obj_get(body, "ext");
    const char* ext = (e && e->type == JV_STR && e->s[0]) ? e->s : ".sl";
    if (!dir_exists(p->s)) { resp_err(out, "目录不存在"); return; }
    sb_puts(out, "{\"ok\":true,\"files\":[");
    int count = 0, first = 1;
    sl_list_walk(p->s, "", ext, out, &count, &first, 0);
    char nb[16];
    snprintf(nb, sizeof(nb), "%d", count);
    sb_puts(out, "],\"count\":");
    sb_puts(out, nb);
    sb_putc(out, '}');
}
/* ---- /read：读取文本文件（UTF-8，上限 2MB），供页面在只读场景打开 .sl 预览 ---- */
static void h_read(JV* body, SBuf* out) {
    JV* p = jv_obj_get(body, "path");
    if (!p || p->type != JV_STR || !p->s[0]) { resp_err(out, "path 为空"); return; }
    FILE* f = x_fopen(p->s, "rb");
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
    /* 先整体转义到临时缓冲（UTF-8 原样直通），再作为 JSON 字符串输出 */
    SBuf esc;
    sb_init(&esc);
    for (size_t i = 0; i < rd; i++) {
        unsigned char ch = (unsigned char)buf[i];
        switch (ch) {
            case '"':  sb_puts(&esc, "\\\""); break;
            case '\\': sb_puts(&esc, "\\\\"); break;
            case '\b': sb_puts(&esc, "\\b"); break;
            case '\f': sb_puts(&esc, "\\f"); break;
            case '\n': sb_puts(&esc, "\\n"); break;
            case '\r': sb_puts(&esc, "\\r"); break;
            case '\t': sb_puts(&esc, "\\t"); break;
            default:
                if (ch < 0x20) {
                    char t[8];
                    snprintf(t, sizeof(t), "\\u%04x", ch);
                    sb_puts(&esc, t);
                } else {
                    sb_putc(&esc, (char)ch);
                }
        }
    }
    /* esc 已是合法 JSON 字符串字面量内容（整体转义过），直接包引号输出，勿再二次转义 */
    sb_putc(out, '"');
    sb_puts(out, esc.p ? esc.p : "");
    sb_putc(out, '"');
    sb_putc(out, '}');
    sb_free(&esc);
    free(buf);
}

/* ---- /write：把 UTF-8 文本内容写盘（覆盖），供页面把 compileFiles 变更直接写回 .jsonc ---- */
static void h_write(JV* body, SBuf* out) {
    JV* p = jv_obj_get(body, "path");
    JV* c = jv_obj_get(body, "content");
    if (!p || p->type != JV_STR || !p->s[0] || !c || c->type != JV_STR) { resp_err(out, "path/content 为空"); return; }
    mkdirs_parent(p->s); /* 父目录不存在时逐级创建（页面远程新建工程走这条路径） */
    FILE* f = x_fopen(p->s, "wb");
    if (!f) { resp_err(out, "打开文件失败（路径无效、目录不存在或被占用）"); return; }
    size_t n = fwrite(c->s, 1, strlen(c->s), f);
    int closed = (fclose(f) == 0);
    if (!closed) { resp_err(out, "写入失败（fclose 错误）"); return; }
    sb_puts(out, "{\"ok\":true,\"bytes\":");
    char nb[24];
    snprintf(nb, sizeof(nb), "%zu", n);
    sb_puts(out, nb);
    sb_putc(out, '}');
}
/* ---- /token：查询生效 token（仅限本机 loopback；远程连接用） ---- */
static void h_token(int loopback, SBuf* out) {
    if (!loopback) { resp_err(out, "token 查询仅限本机访问（ssh 到服务器看 slpm-token.txt）"); return; }
    sb_puts(out, "{\"ok\":true,\"token\":");
    if (g_token) sb_json_str(out, g_token); else sb_puts(out, "null");
    sb_puts(out, ",\"source\":");
    sb_json_str(out, (g_cfg_token && g_cfg_token[0]) ? "fixed" : "generated");
    sb_puts(out, ",\"root\":");
    if (g_root) sb_json_str(out, g_root); else sb_puts(out, "null");
    sb_putc(out, '}');
}
/* ---- /lsdir：远程目录定位——列某目录的直属子目录与本级 .sp 工程 ----
   path 为空 = 从 $HOME 起步；返回 {"ok":true,"path":abs,"dirs":[名...],"sps":[名...]} */
static void h_lsdir(JV* body, SBuf* out) {
    JV* p = jv_obj_get(body, "path");
    const char* raw = (p && p->type == JV_STR) ? p->s : "";
    char dirpath[PATH_MAX + 64];
    if (!raw[0]) {
        #if defined(_WIN32)

        const char* home = getenv("USERPROFILE");

        #else

        const char* home = getenv("HOME");

        #endif
        if (!home || !home[0]) { resp_err(out, "无法确定起始目录（HOME 未设置），请给出绝对路径"); return; }
        snprintf(dirpath, sizeof(dirpath) - 1, "%s", home);
    } else {
        snprintf(dirpath, sizeof(dirpath) - 1, "%s", raw);
    }
    dirpath[sizeof(dirpath) - 1] = '\0';
    if (!dir_exists(dirpath)) { resp_err(out, "目录不存在"); return; }
    DIR* d = opendir(dirpath);
    if (!d) { resp_err(out, "目录打开失败（无权限）"); return; }
    SBuf dirs, sps;
    sb_init(&dirs);
    sb_init(&sps);
    int dfirst = 1, sfirst = 1;
    struct dirent* e;
    while ((e = readdir(d)) != NULL) {
        const char* name = e->d_name;
        if (name[0] == '.') continue; /* 定位导航不显示隐藏项 */
        char child[PATH_MAX + 1024];
        snprintf(child, sizeof(child) - 1, "%s/%s", dirpath, name);
        xstat_t st;
        if (x_stat(child, &st) != 0) continue;
        if (S_ISDIR(st.st_mode)) {
            if (sl_skip_dir(name)) continue;
            if (!dfirst) sb_putc(&dirs, ',');
            dfirst = 0;
            sb_json_str(&dirs, name);
        } else if (ext_match_ci(name, ".sp")) {
            if (!sfirst) sb_putc(&sps, ',');
            sfirst = 0;
            sb_json_str(&sps, name);
        }
    }
    closedir(d);
    sb_puts(out, "{\"ok\":true,\"path\":");
    sb_json_str(out, dirpath);
    sb_puts(out, ",\"dirs\":[");
    if (dirs.len) sb_append(out, dirs.p, dirs.len);
    sb_puts(out, "],\"sps\":[");
    if (sps.len) sb_append(out, sps.p, sps.len);
    sb_puts(out, "]}");
    sb_free(&dirs);
    sb_free(&sps);
}
/* ---- /tree：远程整树扫描（页面工程树数据源；全部文件类型，页面侧按需过滤） ----
   {"path": abs} → {"ok":true,"root":abs,"count":n,"truncated":bool,
                    "entries":[{"p":"相对路径","t":"d"|"f"},...]}
   上限：深度 12、条目 30000；跳过 node_modules/.git/.vs/.idea/__pycache__/.doubao/$RECYCLE.BIN */
#define TREE_MAX_DEPTH 12
#define TREE_MAX_ENTRIES 30000

static int g_tree_count;

static int name_cmp(const void* a, const void* b) {
    return strcmp(*(const char* const*)a, *(const char* const*)b);
}

static void tree_walk(const char* absdir, const char* rel, SBuf* out, int depth, int* first) {
    if (depth > TREE_MAX_DEPTH || g_tree_count >= TREE_MAX_ENTRIES) return;
    DIR* d = opendir(absdir);
    if (!d) return;
    /* 先收集本级名字并排序（目录在前由页面自行处理；这里统一字典序） */
    char** names = NULL;
    size_t nn = 0, ncap = 0;
    struct dirent* e;
    while ((e = readdir(d)) != NULL) {
        const char* name = e->d_name;
        if (name[0] == '.' && (name[1] == '\0' || (name[1] == '.' && name[2] == '\0'))) continue;
        if (sl_skip_dir(name)) continue;
        if (nn == ncap) {
            ncap = ncap ? ncap * 2 : 32;
            names = (char**)realloc(names, ncap * sizeof(char*));
        }
        names[nn++] = dup_str(name);
    }
    closedir(d);
    if (names) qsort(names, nn, sizeof(char*), name_cmp);
    for (size_t k = 0; k < nn; k++) {
        const char* name = names[k];
        if (g_tree_count >= TREE_MAX_ENTRIES) break;
        char child[PATH_MAX + 1024];
        char childrel[2048];
        snprintf(child, sizeof(child) - 1, "%s/%s", absdir, name);
        if (rel[0]) snprintf(childrel, sizeof(childrel) - 1, "%s/%s", rel, name);
        else snprintf(childrel, sizeof(childrel) - 1, "%s", name);
        xstat_t st;
        if (x_stat(child, &st) != 0) { free(names[k]); continue; }
        int isdir = S_ISDIR(st.st_mode);
        if (!*first) sb_putc(out, ',');
        *first = 0;
        sb_puts(out, "{\"p\":");
        sb_json_str(out, childrel);
        sb_puts(out, ",\"t\":");
        sb_json_str(out, isdir ? "d" : "f");
        sb_putc(out, '}');
        g_tree_count++;
        if (isdir) tree_walk(child, childrel, out, depth + 1, first);
        free(names[k]);
    }
    free(names);
}

static void h_tree(JV* body, SBuf* out) {
    JV* p = jv_obj_get(body, "path");
    if (!p || p->type != JV_STR || !p->s[0]) { resp_err(out, "path 为空"); return; }
    if (!dir_exists(p->s)) { resp_err(out, "目录不存在"); return; }
    char* root = path_normalize(p->s);
    g_tree_count = 0;
    SBuf ents;
    sb_init(&ents);
    int first = 1;
    tree_walk(root, "", &ents, 0, &first);
    sb_puts(out, "{\"ok\":true,\"root\":");
    sb_json_str(out, root);
    sb_puts(out, ",\"count\":");
    {
        char nb[16];
        snprintf(nb, sizeof(nb), "%d", g_tree_count);
        sb_puts(out, nb);
    }
    sb_puts(out, g_tree_count >= TREE_MAX_ENTRIES ? ",\"truncated\":true" : ",\"truncated\":false");
    sb_puts(out, ",\"entries\":[");
    if (ents.len) sb_append(out, ents.p, ents.len);
    sb_puts(out, "]}");
    sb_free(&ents);
    free(root);
}
/* ==================== HTTP 层 ==================== */

static void send_all(sock_t s, const char* buf, size_t len) {
    size_t off = 0;
    while (off < len) {
        ssize_t n = send(s, buf + off, (int)(len - off), 0);
        if (n <= 0) return;
        off += (size_t)n;
    }
}

/* ==================== 静态文件伺服（GET 兜底） ====================
   官网 /pm 入口跳转 http://127.0.0.1:7788/工程管理.html——按 exe 所在目录
   伺服白名单扩展名的静态文件：仅单层文件名（禁 .. / 子目录 / 绝对路径），
   URL 路径做 %XX 解码以支持中文文件名，"/" 默认回工程管理.html。 */

static void send_response(sock_t s, const char* body, size_t body_len); /* 前置声明：h_static 复用 */

static void url_decode_inplace(char* s) {
    char* w = s;
    for (const char* p = s; *p; p++) {
        if (*p == '%' && isxdigit((unsigned char)p[1]) && isxdigit((unsigned char)p[2])) {
            char hex[3] = { p[1], p[2], '\0' };
            *w++ = (char)strtoul(hex, NULL, 16);
            p += 2;
        } else {
            *w++ = *p;
        }
    }
    *w = '\0';
}

static const char* static_ctype(const char* name) {
    const char* dot = strrchr(name, '.');
    if (!dot) return NULL;
    if (strcasecmp(dot, ".html") == 0 || strcasecmp(dot, ".htm") == 0) return "text/html; charset=utf-8";
    if (strcasecmp(dot, ".md") == 0)   return "text/plain; charset=utf-8";
    if (strcasecmp(dot, ".png") == 0)  return "image/png";
    if (strcasecmp(dot, ".ico") == 0)  return "image/x-icon";
    if (strcasecmp(dot, ".js") == 0)   return "text/javascript; charset=utf-8";
    if (strcasecmp(dot, ".css") == 0)  return "text/css; charset=utf-8";
    if (strcasecmp(dot, ".json") == 0) return "application/json; charset=utf-8";
    if (strcasecmp(dot, ".ps1") == 0)  return "text/plain; charset=utf-8";
    return NULL;
}

static void h_static(sock_t c, const char* path) {
    SBuf out;
    sb_init(&out);
    char dec[512] = { 0 };
    snprintf(dec, sizeof(dec) - 1, "%s", path);
    url_decode_inplace(dec);
    if (!dec[0] || strcmp(dec, "/") == 0)
        strcpy(dec, "/\xE5\xB7\xA5\xE7\xA8\x8B\xE7\xAE\xA1\xE7\x90\x86.html"); /* 工程管理.html */
    if (dec[0] != '/' || strstr(dec, "..") || strchr(dec + 1, '/') || strchr(dec + 1, '\\')) {
        resp_err(&out, "not found");
        send_response(c, out.p ? out.p : "{}", out.len);
        sb_free(&out);
        return;
    }
    const char* ctype = static_ctype(dec);
    if (!ctype) {
        resp_err(&out, "not found");
        send_response(c, out.p ? out.p : "{}", out.len);
        sb_free(&out);
        return;
    }
    size_t need = strlen(g_base) + strlen(dec) + 4;
    char* fpath = (char*)malloc(need);
    snprintf(fpath, need, "%s%s", g_base, dec);
    FILE* f = x_fopen(fpath, "rb");
    free(fpath);
    if (!f) {
        resp_err(&out, "not found");
        send_response(c, out.p ? out.p : "{}", out.len);
        sb_free(&out);
        return;
    }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    char* buf = (char*)malloc(sz > 0 ? (size_t)sz : 1);
    size_t rd = buf ? fread(buf, 1, sz > 0 ? (size_t)sz : 0, f) : 0;
    fclose(f);
    if (!buf || sz <= 0 || rd != (size_t)sz) {
        free(buf);
        resp_err(&out, "read failed");
        send_response(c, out.p ? out.p : "{}", out.len);
        sb_free(&out);
        return;
    }
    char head[640];
    int hn = snprintf(head, sizeof(head),
        "HTTP/1.1 200 OK\r\n"
        "Content-Type: %s\r\n"
        "Access-Control-Allow-Origin: *\r\n"
        "Access-Control-Allow-Private-Network: true\r\n"
        "Connection: close\r\n"
        "Content-Length: %zu\r\n"
        "\r\n", ctype, rd);
    send_all(c, head, (size_t)hn);
    send_all(c, buf, rd);
    free(buf);
    sb_free(&out);
}
static void send_response(sock_t s, const char* body, size_t body_len) {
    char head[640];
    int hn = snprintf(head, sizeof(head),
        "HTTP/1.1 200 OK\r\n"
        "Content-Type: application/json; charset=utf-8\r\n"
        "Access-Control-Allow-Origin: *\r\n"
        "Access-Control-Allow-Methods: GET,POST,OPTIONS\r\n"
        "Access-Control-Allow-Headers: Content-Type, X-Slpm-Token, Authorization\r\n"
        "Access-Control-Allow-Private-Network: true\r\n"
        "Connection: close\r\n"
        "Content-Length: %zu\r\n"
        "\r\n", body_len);
    send_all(s, head, (size_t)hn);
    if (body_len) send_all(s, body, body_len);
}

/* 带状态码的 JSON 响应（401 未授权用；CORS 头同样要带，浏览器才能读到错误体） */
static void send_response_st(sock_t s, int status, const char* body, size_t body_len) {
    char head[640];
    int hn = snprintf(head, sizeof(head),
        "HTTP/1.1 %d %s\r\n"
        "Content-Type: application/json; charset=utf-8\r\n"
        "Access-Control-Allow-Origin: *\r\n"
        "Access-Control-Allow-Methods: GET,POST,OPTIONS\r\n"
        "Access-Control-Allow-Headers: Content-Type, X-Slpm-Token, Authorization\r\n"
        "Access-Control-Allow-Private-Network: true\r\n"
        "Connection: close\r\n"
        "Content-Length: %zu\r\n"
        "\r\n", status, status == 401 ? "Unauthorized" : "Error", body_len);
    send_all(s, head, (size_t)hn);
    if (body_len) send_all(s, body, body_len);
}
static void handle_client(sock_t c, const char* peer_ip, int loopback) {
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
    sb_free(&req);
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

        /* 生效来源判定：TCP 回环才可信任 X-Real-IP（nginx 反代透传真实客户端 IP）。
           直接连接的非回环客户端伪造该头无效——其 TCP 来源本身就不是回环。 */
        if (loopback) {
            char rip[64];
            if (header_value(req.p, header_end, "x-real-ip", rip, sizeof(rip)) && rip[0]) {
                loopback = (strcmp(rip, "127.0.0.1") == 0);
            }
        }

        /* 授权：非回环来源的 POST 必须带 token（X-Slpm-Token 或 Authorization: Bearer）；
           /health 与 GET（静态页）豁免；/token 端点内部再限制仅 loopback */
        if (!loopback && g_token && strcmp(method, "POST") == 0) {
            char tok[512];
            int got = header_value(req.p, header_end, "x-slpm-token", tok, sizeof(tok));
            if (!got) got = header_value(req.p, header_end, "authorization", tok, sizeof(tok));
            if (!got || strcmp(tok, g_token) != 0) {
                elog("[auth] %s 未授权访问 %s %s 已拒绝", peer_ip, method, path);
                SBuf o;
                sb_init(&o);
                sb_puts(&o, "{\"ok\":false,\"error\":\"unauthorized: 需要授权 token（X-Slpm-Token 头；token 见服务器 slpm-token.txt 或配置文件固定 token）\"}");
                send_response_st(c, 401, o.p, o.len);
                sb_free(&o);
                jv_free(jv);
                sb_free(&req);
                return;
            }
        }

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
        } else if (strcmp(path, "/token") == 0) {
            h_token(loopback, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/lsdir") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_lsdir(jv, &out);
        } else if (strcmp(method, "POST") == 0 && strcmp(path, "/tree") == 0) {
            if (!jv) resp_err(&out, "JSON 解析失败");
            else h_tree(jv, &out);
        } else if (strcmp(method, "GET") == 0) {
            /* GET 兜底：exe 目录静态文件（官网 /pm 跳转 /工程管理.html 用） */
            h_static(c, path);
            jv_free(jv);
            sb_free(&req);
            sb_free(&out);
            return;
        } else {
            resp_err(&out, "not found");
        }
        jv_free(jv);
        send_response(c, out.p ? out.p : "{}", out.len);
        sb_free(&req);
        sb_free(&out);
    }
}

/* ==================== 监听器与 accept 循环（两平台一致） ==================== */

static sock_t make_listener(const char* host, int port) {
    sock_t s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
    if (s == INVALID_SOCK) {
        elog("[boot] socket 创建失败");
        return INVALID_SOCK;
    }
    int reuse = 1;
    setsockopt(s, SOL_SOCKET, SO_REUSEADDR, (const char*)&reuse, sizeof(reuse));
    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_port = htons((unsigned short)port);
    if (!host || inet_pton(AF_INET, host, &addr.sin_addr) != 1) {
        elog("[boot] listen 地址无效：%s（回退 127.0.0.1）", host ? host : "(null)");
        inet_pton(AF_INET, "127.0.0.1", &addr.sin_addr);
    }
    if (bind(s, (struct sockaddr*)&addr, sizeof(addr)) < 0) {
        elog("[boot] %s:%d 绑定失败（可能已被占用：检查其他实例）",
             host ? host : "127.0.0.1", port);
        close_sock(s);
        return INVALID_SOCK;
    }
    if (listen(s, 16) < 0) {
        elog("[boot] listen 失败");
        close_sock(s);
        return INVALID_SOCK;
    }
    return s;
}

static void accept_loop(sock_t s) {
    for (;;) {
        struct sockaddr_in ca;
        SL_SOCKLEN_T cl = (SL_SOCKLEN_T)sizeof(ca);
        sock_t c = accept(s, (struct sockaddr*)&ca, &cl);
        if (c == INVALID_SOCK) {
#if defined(_WIN32)
            if (g_service) {
                /* 服务模式：监听 socket 被 STOP 处理器关闭后走到这里 */
                if (g_stop_event && WaitForSingleObject(g_stop_event, 0) == WAIT_OBJECT_0) break;
                Sleep(50);
                continue;
            }
#endif
            continue;
        }
        char ip[64] = "0.0.0.0";
        if (ca.sin_family == AF_INET) inet_ntop(AF_INET, &ca.sin_addr, ip, sizeof(ip));
        int loopback = (strcmp(ip, "127.0.0.1") == 0);
        handle_client(c, ip, loopback);
        close_sock(c);
    }
}

#if defined(_WIN32)
/* ==================== Windows 服务模式 ==================== */

#define SERVICE_NAME_W L"SLangPMService"

static sock_t g_listen_sock = INVALID_SOCK;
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
        if (g_listen_sock != INVALID_SOCK) {
            close_sock(g_listen_sock); /* 让阻塞的 accept 立刻返回 */
            g_listen_sock = INVALID_SOCK;
        }
    }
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
    g_base = path_exe_dir();
    load_config();
    ensure_token();
    detect_slang_defaults();
    open_logfile(g_base);
    elog("[service] 启动中…");
    g_listen_sock = make_listener(g_listen ? g_listen : "127.0.0.1", g_port_cfg);
    if (g_listen_sock == INVALID_SOCK) {
        elog("[service] 监听失败，服务退出");
        svc_set_status(SERVICE_STOPPED, 0);
        return;
    }
    g_stop_event = CreateEventW(NULL, TRUE, FALSE, NULL);
    elog("[service] 运行中 http://%s:%d", g_listen ? g_listen : "127.0.0.1", g_port_cfg);
    svc_set_status(SERVICE_RUNNING, 0);
    accept_loop(g_listen_sock);
    elog("[service] 收到停止指令，退出");
    if (g_log) { fclose(g_log); g_log = NULL; }
    svc_set_status(SERVICE_STOPPED, 0);
}
#endif

/* ==================== 入口 ==================== */

int main(int argc, char** argv) {
#if defined(_WIN32)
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
#else
    signal(SIGPIPE, SIG_IGN);
#endif

    g_base = path_exe_dir();
    load_config();
    ensure_token();
    detect_slang_defaults();
    open_logfile(g_base);

    int port = g_port_cfg;
    if (argc > 1) {
        if (strcmp(argv[1], "-p") == 0 && argc > 2) port = atoi(argv[2]);
        else if (atoi(argv[1]) > 0) port = atoi(argv[1]);
    }
    if (port <= 0) port = SERVER_PORT_DEFAULT;

    const char* host = g_listen ? g_listen : "127.0.0.1";
    sock_t s = make_listener(host, port);
    if (s == INVALID_SOCK) {
#if defined(_WIN32)
        printf("按回车关闭…\n");
        getchar();
#endif
        return 1;
    }

    printf("============================================================\n");
    printf("  SLang 工程管理 · 命令服务 (C99 跨平台单文件)\n");
    printf("  监听: http://%s:%d\n", host, port);
    printf("  base: %s\n", g_base);
    printf("  slang: %s\n", g_slang ? g_slang : "(未探测到，页面点 🔎 检查 CLI)");
    printf("  spm:   %s\n", g_spm ? g_spm : "(未找到)");
    printf("  root:  %s\n", g_root ? g_root : "(未配置，页面自行定位)");
    if (g_token) {
        printf("  token: %s（%s）\n", g_token,
               (g_cfg_token && g_cfg_token[0]) ? "配置文件固定 token" : "动态生成，持久化于 slpm-token.txt");
        printf("  远程访问：非本机 POST 需带 X-Slpm-Token 头；本机访问免授权\n");
    } else {
        printf("  token: 未启用（本机访问免授权）\n");
    }
    printf("  回到浏览器页面，CLI 徽章会显示在线。本窗口即执行日志。\n");
#if defined(_WIN32)
    printf("  提示：运行 安装服务.ps1 可注册为 Windows 服务（开机自启、无需开窗口）。\n");
#else
    printf("  systemd: systemctl start slpm-server（本进程前台即执行日志）\n");
#endif
    printf("============================================================\n");
    fflush(stdout);

    accept_loop(s);
#if defined(_WIN32)
    WSACleanup();
#endif
    return 0;
}

