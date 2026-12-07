# P9 · Linux 安装器（.deb 方案）

> 目标：把 `package\linux-release` 发布包打成 **.deb 安装包**，与 P8 Windows
> 安装器全链同构（用户指令 2026-12-07："先把 slang 插件 module 做好，然后
> 再做安装包"）。
> 姊妹文档：[P8-Windows安装器.md](P8-Windows安装器.md)（决策先例与踩坑
> 全部继承：LSP 配额烧尽、.ps1 ASCII-only、产物落 package\dist）。

---

## 一、Linux 发布包现状（2026-12-07 实测）

`package\linux-release` 由 `build-packages.ps1 -Packages linux-release` 组装
（WSL Ubuntu 26.04：cmake clang+ninja 编 C VM `.so` + `dotnet publish -c Release`
Native AOT 宿主；`lib\`+`md\` 从同配置 win32 包复制（自动联建保证 module 同批次））：

```
<包根>\
├── slang                    Native AOT 宿主（Front + C VM，~15MB）
├── bin\libcsimple_lang_dll.so        C VM（加固 Release，JIT 默认开）
├── lib\{Core,Std,Math}.slb + .module.slb   module 全量（双名）
├── lib\linux\libsqlite3.so.0          C VM 唯一硬动态依赖（系统库捆绑）
└── md\（352 文件）
```

**无 spm、无 MLIR 工具链、无插件**：csproj PackSpm / PackMlirTools 均为
Windows 宿主门控；插件只有 dev 树 `plugin\<id>\package\linux\` 存在才可随包
（当前全仓为零——探测脚本已备好，未来有 linux 插件产物自动进链）。

## 二、安装器选型

| 候选 | 结论 |
|------|------|
| **.deb（选定）** | 本机 WSL Ubuntu 26.04 自带 dpkg-deb；dpkg 管升级/卸载/依赖；postinst 注册环境是标准姿势；腾讯云生产服务器同为 Ubuntu 系可直接 `dpkg -i` |
| .rpm | 需 rpm 工具链，本机没有 |
| makeself 自解压 .run | 无依赖但无包管理（升级=手动覆盖），非"安装包"语义 |
| AppImage | 工具链型 CLI 不合适 |

## 三、交付物

```
SlangAllInOne\
├── installer\linux\              # deb 模板真源
│   ├── control                   __VERSION__ 占位（amd64 / Depends: libc6）
│   ├── preinst                   净替换升级：先删 bin/lib/md/plugin（保 modules\ 用户数据）
│   ├── postinst                  /usr/local/bin/slang 符号链接 + /etc/profile.d/slang.sh
│   ├── postrm                    purge 时清理符号链接 + profile.d（remove 保留）
│   └── build-deb.sh              WSL 内组装：/tmp 暂存（DrvFs 0777 过不了 dpkg-deb 控制目录权限）→ dpkg-deb --build -Zxz --root-owned-group
├── scripts\
│   ├── refresh-linux-release.ps1  一键：杀锁 → build-packages linux-release（含 win32 联建）→ 插件探测同步 → 校验 → deb
│   └── build-installer-linux.ps1  单独出 deb（预检 → WSL → 报告）
└── package\dist\
    └── slang_setup_<v>_linux-x64.deb
```

### 环境变量注册（对标 Windows PATH/SLANG_HOME）

| 手段 | 语义 |
|------|------|
| `/usr/local/bin/slang -> /opt/slang/slang` | **即时生效、全体用户**（/usr/local/bin 天然在 PATH）——Linux 惯例优于改 PATH |
| `/etc/profile.d/slang.sh` | `export SLANG_HOME=/opt/slang` + PATH 兜底追加（幂等 case 判断），新登录 shell 生效 |
| 卸载 | postrm purge 时删除两件；remove（升级/保留配置）不动 |

载荷全量装 `/opt/slang/`（`/usr/local/bin` 符号链接指向宿主，exe 相对定位
`<exe>\lib\`、`<exe>\bin\` 不受影响）。

## 四、验收标准

1. `refresh-linux-release.ps1` 一条命令出 `.deb`；载荷缺件预检 fatal。
2. WSL 内 `dpkg -i` 成功：`/usr/local/bin/slang` 可执行；
   `bash -lc 'echo $SLANG_HOME'` = /opt/slang；
   `/opt/slang/slang run /opt/slang/lib/Std.module.slb --no-banner` exit 0。
3. 升级 = 再次 `dpkg -i`：preinst 净替换（旧版本独有文件被清）。
4. 卸载 = `dpkg -r slang`（保留 /etc/profile.d）→ `dpkg -P slang`（全清 +
   符号链接/profile.d 删除）。

## 五、已知限制（继承 RELEASE.md）

- glibc 绑定构建机 WSL Ubuntu 26.04（老发行版需自行重编 C VM）。
- 无插件 / 无 spm / 无 MLIR AOT 工具链（Windows 专属），Math FFI
  （math_lib.dll）与 @csharp_mono 同理不可用。
- WSL 构建机一次性前置：clang+cmake+ninja+dotnet SDK+libsqlite3-dev。

## 六、执行记录（2026-12-07 实测）

- 首链路全绿：`refresh-linux-release.ps1` 一条命令 → linux-release 重建
  （361 文件，module 与 win32 联建同批次 11:15）→ deb 落
  `package\dist\slang_setup_0.0.76_linux-x64.deb`
  （**9.2 MB**，sha256 `C4EEFED92D24E7D222CD973C441DE54DE2F4EB46AA95ADCC913134E6EE5E1584`）。
- WSL2（ubuntudocker / Ubuntu 22.04）内 `dpkg -i` **安装机制全验证通过**：
  361 文件落位 `/opt/slang/`、`/usr/local/bin/slang` 符号链接可执行、
  `/etc/profile.d/slang.sh` 内容正确（SLANG_HOME=/opt/slang + PATH 兜底）；
  `dpkg -P slang` purge 后符号链接/profile.d//opt/slang 三者全清
  （`directory '/opt' not empty` 为无害警告——/opt 下有他方文件）。
- **运行冒烟在 22.04 测试机失败（预期内，非安装器缺陷）**：
  `/usr/local/bin/slang` 报 `GLIBC_2.38 not found`——载荷构建于 WSL
  Ubuntu 26.04 基线，glibc 版本绑定是 RELEASE.md 已记录的既有限制
  （§五）。安装/卸载/环境注册机制本身与 glibc 无关，全链成立；
  运行验证需在 ≥ glibc 2.38 的 Ubuntu 真机（如腾讯云生产服务器）执行。
- 插件探测：当前全仓零 linux 插件产物，同步步骤输出友好提示跳过
  （未来 `plugin\<id>\package\linux\` 出现即自动进链）。

### 踩坑实录

1. **WSL1 tar 全局损坏**：默认发行版 Ubuntu 26.04 是 WSL1，GNU tar
   1.35 对一切文件（含 `/etc/hostname`）报 `Cannot stat: Function not
   implemented`（statx ENOSYS；glibc stat 有回退所以 ls/stat 正常，极具
   迷惑性）→ deb 组装必须切 WSL2 发行版。`build-installer-linux.ps1`
   内置 **Test-Distro 自动探测**：默认发行版先测
   `tar -cf /dev/null /etc/hostname && dpkg-deb && /mnt/d`，失败则枚举
   `wsl -l -q`（输出 UTF-16 需 `-replace "`0",''`）逐个试，本机自动
   切到 ubuntudocker（WSL2 / 22.04）。
2. **dpkg-deb 选项笔误**：`--root-owned-group` 不存在，正确为
   `--root-owner-group`（免 root 打包，uid/gid 归 0）。
3. **DrvFs 0777 权限污染**：`cp -a` 从 `/mnt/d`（Windows 盘挂载）拷出
   一切文件 0777，dpkg-deb 拒绝组/全局可写的控制目录 → 暂存必须在
   WSL 原生 `/tmp` 做，且组装前 chmod 归一（目录 755、文件 644、
   slang/spm 可执行 755）。
4. Linux 维护脚本模板行尾必须 **LF**（CRLF 会让 postinst 直接
   `\r: command not found`）；模板已归一化，ASCII-only 与 .ps1 同规。
