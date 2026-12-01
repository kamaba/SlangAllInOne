# SLang 开源说明与声明（Open Source Notice & Disclaimer）

**中文为主，文末附英文摘要 / English summary at the end.**

本文档是 [SlangAllInOne](https://github.com/kamaba/SlangAllInOne) 及其发布物（Release 包、模块包、插件）的开源说明与法律声明的集中入口。仓库总览见 [README.md](README.md)，工程构成见 [PROJECTS.md](PROJECTS.md)。

---

## 1. 项目开源说明

**SLang（S语言）** 是一门从零构建的静态类型语言：编译器前端把 `.sl` 源码编译为 SLIR 模块包，C99 虚拟机执行。本项目**以开源方式发布全部核心链路**：

| 组成 | 开源情况 | 说明 |
|------|----------|------|
| 编译器前端（C#/.NET 8） | ✅ 开源 | [kamaba/simple_language](https://github.com/kamaba/simple_language) |
| 统合宿主 slang / spm / LSP（C#/.NET 8） | ✅ 开源 | 本仓库 |
| 标准库 Core / Math / Std / HttpServer（SL 源码） | ✅ 开源 | 本仓库 `SLangCore\Lib\` |
| C99 虚拟机 csimple_lang | ✅ 开源 | 源码随仓库体系分发；Release 包内以运行时二进制形态提供 |
| 发布包内第三方运行时 | 随包附带 | 各自遵循其原始许可证，见 §3 |

- **主许可证**：[Apache License 2.0](LICENSE)（与 mbedtls 的许可证选择一致，见 §3.2）。
- 你可以自由地：**商用、修改、分发、私有化部署、学习研究**，需保留版权与许可证声明（Apache-2.0 §4）。
- 修改本项目并分发时，需在修改文件上标注（Apache-2.0 §4(b)）；许可证默认授予专利许可（§3），并有专利报复条款（§9）。

## 2. 版权声明

```
Copyright 2026 kamaba (https://github.com/kamaba)

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
```

- 项目名 **SLang / S语言** 与仓库标识保留给本项目作者；分叉或二次分发时不得暗示官方背书（Trademark notice）。
- 向本项目提交的 PR / 文档，默认视为以 Apache-2.0 授权项目使用。

## 3. 第三方组件声明

### 3.1 C VM 静态链接组件（随官方发布包分发）

以下组件随 C VM 静态链接并在**每个官方发布包内附带许可证全文**（`csimple_lang/third_party/LICENSES/`，发布包内同步附带）：

| 组件 | 版本 | 许可证 | 用途 |
|------|------|--------|------|
| yyjson | 0.13.0 | MIT | JSON 解析 |
| LZ4 | 1.10.0 | BSD-2-Clause | 压缩 |
| zlib | 1.3.2 | zlib License | 压缩 |
| mimalloc | 3.5.0 | MIT | 内存分配器 |
| TLSF | 3.1 | BSD-3-Clause | 固定块分配器 |
| Mbed TLS | 3.6.7 | Apache-2.0（见 §3.2） | TLS / 加密 |
| SQLite | 3.54.0 | Public domain | 数据库（**动态链接** `sqlite3.dll/.so`，非静链） |

本地改动与裁剪明细（Apache-2.0 §4 要求的声明）：Mbed TLS 未改上游源码仅新增 2 个本地配置头；zlib 仅编译内存 compress/uncompress 子集；TLSF 许可声明在 `.c` 顶部复制一份；yyjson / LZ4 / mimalloc 原样引入。逐条见 [`csimple_lang/third_party/LICENSES/NOTICE.md`](../csimple_lang/third_party/LICENSES/NOTICE.md)。

### 3.2 Mbed TLS 许可证选择

Mbed TLS 为 Apache-2.0 / GPL-2.0-or-later 双许可。**本项目分发物仅选择 Apache-2.0**，明确不选择 GPL 选项——这保证闭源产品可以合法使用本语言运行时。

### 3.3 可选插件附带的组件（不随官方发布包默认分发）

| 组件 | 许可证 | 分发方式 | 限制 |
|------|--------|----------|------|
| MySQL Connector/C 6.1.11（编入 `sl_mysql_lib.dll`） | **GPL-2.0** | 单独分发 | 闭源再分发受 GPL-2.0 约束（需 Oracle 商业授权或满足 FOSS Exception） |
| Mono 运行时 + BCL 程序集 | 各自许可证 | 仅 `csharp_mono` 插件附带 | 见插件内 THIRD_PARTY_NOTICES |
| CPython 3.14 可嵌入运行时 | PSF License | 仅 `python_cpython` 插件附带 | 见插件内 THIRD_PARTY_NOTICES |

`sl_mysql_lib.dll` 因 GPL-2.0 静链原因**不进入官方 Release 包**；需要 MySQL 模块的闭源场景请评估 Oracle 商业授权或自行以源码构建。

## 4. 免责声明（Disclaimer）

1. **按现状提供**：本项目及其发布物按 Apache-2.0 "AS IS" 基础提供，**不附带任何明示或默示的担保**——包括但不限于适销性、特定用途适用性、不侵权、无缺陷无病毒。
2. **责任上限**：作者与贡献者对使用本项目造成的任何直接/间接损失（数据丢失、业务中断、利润损失等）**不承担责任**（Apache-2.0 §7）；Apache-2.0 §8 的责任范围以法律强制性条款为准。
3. **生产环境风险自担**：本语言与运行时仍在快速迭代（当前版本语义与 ABI 可能随版本变化），用于生产前请自行完成充分测试；建议为关键业务保留回退与数据备份机制。
4. **非官方渠道产物无背书**：仅 [GitHub Releases](https://github.com/kamaba/SlangAllInOne/releases) 与 [simple-lang.top](https://simple-lang.top/) 发布的产物受官方维护；其他渠道下载的包请自行校验来源与完整性。
5. **示例与文档**：仓库内的示例代码、AI 协作文档、教程按"演示用途"编写，直接用于业务前请自行评审。

## 5. 贡献与反馈

- Issue / PR：[github.com/kamaba/SlangAllInOne](https://github.com/kamaba/SlangAllInOne)（先开 issue 对齐方向）。
- 行为准则：对事不对人，技术讨论保持证据与复现步骤。
- 所有贡献默认按 Apache-2.0 授予本项目。

---

## English Summary

**SLang** is a statically-typed language built from scratch (C# compiler frontend + C99 VM). The whole toolchain is released under the **Apache License 2.0**. You may use, modify, distribute and deploy commercially, provided attribution is kept (Apache-2.0 §4).

The C VM statically links: yyjson 0.13.0 (MIT), LZ4 1.10.0 (BSD-2-Clause), zlib 1.3.2 (zlib License), mimalloc 3.5.0 (MIT), TLSF 3.1 (BSD-3-Clause), Mbed TLS 3.6.7 (**Apache-2.0 elected; GPL option NOT elected**), and dynamically links SQLite 3.54.0 (public domain). Full license texts ship in every official release bundle (`third_party/LICENSES/`).

Optional add-ons distributed separately: MySQL Connector/C 6.1.11 (GPL-2.0, compiled into `sl_mysql_lib.dll` — **excluded from official releases**), Mono runtime (`csharp_mono` plugin), CPython 3.14 embeddable runtime (PSF License, `python_cpython` plugin).

The software is provided **"AS IS", WITHOUT WARRANTY OF ANY KIND**; authors and contributors are not liable for any damages (Apache-2.0 §7/§8). Only artifacts from GitHub Releases and [simple-lang.top](https://simple-lang.top/) are officially maintained.
