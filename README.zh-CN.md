# quard-star-riscv64-net

[English](README.md) | **简体中文**

[![host-tests](https://github.com/Quchaosheng/quard-star-riscv64-net/actions/workflows/host-tests.yml/badge.svg)](https://github.com/Quchaosheng/quard-star-riscv64-net/actions/workflows/host-tests.yml)
[![m8-smoke](https://github.com/Quchaosheng/quard-star-riscv64-net/actions/workflows/m8-smoke.yml/badge.svg)](https://github.com/Quchaosheng/quard-star-riscv64-net/actions/workflows/m8-smoke.yml)
[![release](https://img.shields.io/github/v/release/Quchaosheng/quard-star-riscv64-net)](https://github.com/Quchaosheng/quard-star-riscv64-net/releases/latest)
[![license](https://img.shields.io/github/license/Quchaosheng/quard-star-riscv64-net)](LICENSE)

这是一个面向定制 QEMU quard-star 机器的 C 语言 RISC-V64 SMP 操作系统。其
内核/平台代码和 TCP/IP 核心按[源码迁移](docs/source-migration.zh-CN.md)中记录的
固定历史版本选择性迁移；这些原始仓库目前无法公开独立获取，因此固定版本是来源
记录，不代表仍可独立取回的输入。系统设计参考 rCore-Tutorial，内置 TCP/IP 核心
只有迁移记录中列出的唯一来源基线。项目集成 OpenSBI domain 配置、专用的 FreeRTOS
可信 hart、VirtIO 块设备与网络设备以及 FatFs。

当前 M8 配置启动 7 个运行 SMP 内核的 hart 和 1 个隔离的 FreeRTOS hart。
可重复执行的 QEMU/TAP 验收测试覆盖 SMP、存储、网络、应用协议、可信调度，以及
由 OpenSBI domain 配置并在 QEMU 中观测到的 PMP 强制内存访问隔离；运行过程不依赖公网。

## QEMU 演示

<a href="docs/assets/qemu-m8-demo.mp4"><img src="docs/assets/qemu-m8-demo.gif" alt="42 秒 M8 QEMU/TAP 证据回放动图"></a>

该动图由已提交的证据回放 MP4 原始帧生成；点击可打开完整的 42 秒 MP4。

这段 42 秒视频由一次真实通过的 M8 运行生成。渲染前，脚本会校验
`qemu.log`、`trusted.log` 和 `m5-peer.stats` 中的每一项展示结果。它是后处理的
证据回放，不是屏幕录制，也不是 QEMU/终端的实时画面；ffmpeg 根据已校验的摘要
用 `drawbox` 和字幕合成画面。配套的[证据清单](docs/assets/qemu-m8-demo-evidence.json)
记录源文件和媒体文件的 SHA-256 摘要；媒体本身不构成额外的运行时证据。

在 Ubuntu 24.04/26.04 或 WSL2 中完整复现运行和视频：

```sh
make demo
```

若 `out/m8` 中已有通过验收的产物，可用 `make demo-render` 重新渲染。
依赖、校验规则和输出文件见 [QEMU 演示说明](docs/qemu-demo.zh-CN.md)。定时、
手动和发布标签触发的 M8 工作流也会重新生成媒体，并将其放入
`m8-serial-logs` 产物包。

## 项目概览

| 领域 | 已实现范围 |
| --- | --- |
| CPU | RISC-V64；hart 0-6 运行同一个 SMP 内核，hart 7 运行独立 FreeRTOS domain |
| 固件 | OpenSBI HSM、TIME、IPI、domain 配置，以及 QEMU 验证的 PMP 访问限制 |
| 内核 | Sv39、每 hart 状态、调度、迁移、异常、中断、定时器、系统调用和同步 |
| 存储 | 共用 VirtIO MMIO/virtqueue 层、VirtIO block、FatFs 和带代次校验的文件句柄 |
| 网络 | VirtIO net、Ethernet、ARP、IPv4、ICMP、UDP、已测试的 TCP 子集、回环和 socket |
| 应用 | Ping、UDP 检查、基于 TCP 的 HTTP、DNS、NTP，以及带 SHA-256 校验的 1 MiB TFTP 传输 |
| 可信运行时 | hart 7 上的 FreeRTOS S-mode 调度器、可信内存、UART2 和 SBI 定时器 tick |
| 验证 | 主机测试、QEMU/TAP 冒烟测试、稳定串口标记、压力测试和性能报告 |

## 系统架构

```mermaid
flowchart TB
    QEMU["QEMU quard-star 机器<br/>8 个 RISC-V64 hart"] --> SBI["OpenSBI<br/>HSM、TIME、IPI、domain、PMP"]

    subgraph UNTRUSTED["普通 domain"]
        HARTS["hart 0-6"] --> KERNEL["SMP C 内核"]
        KERNEL --> CORE["Sv39、调度、异常、中断、<br/>定时器、系统调用"]
        KERNEL --> STORAGE["VirtIO block + FatFs"]
        KERNEL --> NET["VirtIO net + TCP/IP 协议栈"]
        CORE --> APPS["用户应用"]
        APPS --> NET
        APPS --> STORAGE
    end

    subgraph TRUSTED["可信 domain"]
        HART7["hart 7"] --> RTOS["FreeRTOS S-mode 运行时"]
        RTOS --> TUART["UART2 轮询日志"]
        RTOS --> TTIME["SBI TIME 调度 tick"]
    end

    SBI --> HARTS
    SBI --> HART7
    STORAGE --> VBLK["VirtIO block MMIO"]
    NET --> VNET["VirtIO net MMIO"]
    VNET <--> TAP["Linux TAP<br/>192.168.100.0/24"]

    PMP["OpenSBI 配置的 PMP 边界"] -. "禁止访问可信内存和 UART2" .-> UNTRUSTED
    PMP -. "禁止访问普通内存和设备" .-> TRUSTED
```

OpenSBI 为普通内核和可信运行时提供不同的 CPU 与设备视图。hart 7 不会加入
普通内核的分配器、调度器、锁、中断路由或网络栈。当前安全证据仅适用于 QEMU
模型，精确边界见[当前限制](docs/limitations.zh-CN.md)。

### 启动与隔离流程

```mermaid
sequenceDiagram
    participant Q as QEMU
    participant S as OpenSBI
    participant B as hart 0
    participant C as hart 1-6
    participant T as hart 7

    Q->>S: 复位全部 8 个 hart
    S->>S: 解析 domain DTB 并安装 PMP 规则
    S->>B: 携带内核 DTB 进入普通内核
    S->>T: 进入可信 FreeRTOS 镜像
    B->>B: 初始化内存、异常、中断、PLIC 和调度器
    loop 每个普通从 hart
        B->>S: 调用 SBI HSM hart_start
        S->>C: 进入从 hart 启动路径
        C-->>B: 发布 online 状态
    end
    T->>S: 通过 SBI TIME 设置调度 tick
    T-->>T: 启动 FreeRTOS 调度器
    B-->>B: 探测对可信内存和 UART2 的拒绝访问
    T-->>T: 探测对普通内存的拒绝访问
```

M8 要求两个方向的读取、写入和取指访问均产生 fault。普通侧和可信侧的汇总
标记分别是 `QS:PMP_UNTRUSTED_DENY_OK` 与 `QS:PMP_TRUSTED_DENY_OK`；只有
UART2 出现 `QS:TRUSTED_SCHED_OK` 后，可信调度才算通过。

## 数据路径

### Socket 与网络流程

TCP/IP 协议状态由一个网络核心线程集中管理。进程可在任意普通 hart 上运行，
但 socket 操作必须通过请求队列，之后才能修改网络状态。

```mermaid
flowchart LR
    APP["hart 0-6 上的进程"] --> SYSCALL["Socket 系统调用"]
    SYSCALL --> REQ["网络请求队列"]
    REQ --> EXEC["串行网络核心"]
    EXEC --> SOCK["Socket 层"]
    SOCK --> L4["UDP 或 TCP"]
    L4 --> IP["IPv4 + ICMP"]
    IP --> L2["ARP + Ethernet"]
    L2 --> NETIF["VirtIO netif"]
    NETIF <--> RING["RX/TX virtqueue"]
    RING <--> DEVICE["QEMU VirtIO net"]
    DEVICE <--> TAP["tap0"]
    TAP <--> PEER["确定性本地对端<br/>DNS、HTTP、NTP、TFTP、echo"]
    EXEC --> WAKE["完成并唤醒"]
    WAKE --> APP
```

### 存储与文件传输流程

```mermaid
flowchart LR
    DISK["生成的磁盘镜像"] <--> VBLK["QEMU VirtIO block"]
    VBLK <--> VQ["共用 virtqueue 层"]
    VQ <--> BIO["块 I/O"]
    BIO <--> FAT["FatFs"]
    FAT <--> FILE["内核文件 API"]

    SERVER["本地 TFTP 服务<br/>1 MiB 测试文件"] --> TAP["TAP 对端"]
    TAP --> VNET["VirtIO net"]
    VNET --> UDP["IPv4 + UDP + TFTP"]
    UDP --> HASH["SHA-256 校验"]
    HASH --> FILE
```

M8 构建始终重新生成磁盘镜像，避免旧镜像或已写满镜像改变 TFTP 与 FatFs
验收路径的结果。

## 快速开始

### 支持环境

- Ubuntu 24.04 或 26.04，可直接运行，也可使用 WSL2。
- RISC-V bare-metal GCC/binutils 工具链。
- `make check-env` 检查的构建工具与开发头文件。
- QEMU 端到端测试所需的 Linux TUN/TAP 权限。

原生 Windows 网络不属于验收环境。仓库位于 Windows 时请使用 WSL2。

### 准备依赖

```sh
git clone --recurse-submodules \
  https://github.com/Quchaosheng/quard-star-riscv64-net.git
cd quard-star-riscv64-net

make check-env
make deps
```

`make deps` 会初始化锁定版本的直接子模块，并获取
`third_party/fatfs.lock` 中记录的 FatFs 压缩包。

### 运行主机测试

```sh
make test-host
```

主机测试只执行 Makefile 中 `test-host` 注册的主机脚本和契约检查。单独的
`test-build` 目标是依赖构建产物的构建契约，不属于仅主机测试。主机测试不会启动
QEMU、创建 TAP 接口或启动系统；系统本身通过 `make run` 或 `make m8-smoke` 启动。

`test-host` 目标包含 89 个 shell 检查：68 个行为、脚本和运行检查，加上 21 个源码契约
检查。单独的 `test-build` 目标再增加 1 个依赖构建产物的构建契约。这些是脚本数量，
不是单个断言数量，也不是 QEMU 运行时用例数量。

### 构建并运行完整系统

```sh
make m8-build
sudo -E make m8-smoke
```

`make m8-build` 会在 `out/m8` 下生成构建产物，并写出 `out/m8/manifest.json`，
其中记录提交号、包含未提交与未跟踪改动的树摘要、锁定的子模块与补丁标识、
FatFs 锁文件摘要、工具链版本，以及每个缓存产物的摘要。直接执行
`sudo -E make m8-smoke` 是 CI 使用的、与当前源码构建相配套的完整验收入口。

`make run` 会在不重新构建的前提下重跑缓存产物，但仅当
`scripts/m8-manifest.sh verify` 确认该缓存属于当前工作树与依赖集合时才会执行。
若内核、可信固件、平台、补丁或依赖输入发生变化，产物被替换，提交号不同，
或清单缺失，运行会以具名原因和 `make m8-build` 指令失败，而不会把陈旧输出
当作当前源码的验证结果。清单匹配时，运行无需重新构建即可继续。

如需有意运行更旧的构建，仍可使用 `QS_ALLOW_STALE_ARTIFACT=1 make run`。该路径会在
stderr 给出警告，且本次运行、其日志与渲染出的证据都会带上
`QS:M8_BUILD_IDENTITY`，记录实际执行的构建标识，使旧构建证据无法被误读为
当前源码证据。

冒烟测试会创建并配置 `tap0`，启动确定性的本地协议对端，启动完整的 8-hart
机器，检查所有稳定标记，并在退出时清理网络资源。无需公网 DNS 和互联网连接。

### 查看结果

M8 将证据写入 `out/m8`：

| 文件 | 内容 |
| --- | --- |
| `kernel.log` | OpenSBI 和普通内核 UART 输出 |
| `trusted.log` | FreeRTOS hart 7 的 UART2 输出 |
| `qemu.log` | 冒烟测试合并控制台输出 |
| `qemu.err` | QEMU 诊断信息 |
| `m5-peer.stats` | TAP 对端计数器和传输观测值 |

成功运行必须包含 `QS:TEST_PASS:m8-smoke`。任何 `QS:TEST_FAIL` 都优先于后续
输出。调试命令和标记解释见[构建与调试](docs/build-debug.zh-CN.md)。

## 验收流程

```mermaid
flowchart TD
    START["make m8-smoke"] --> TAP["创建 TAP 和本地协议对端"]
    TAP --> BOOT["启动打过补丁的 QEMU quard-star 机器"]
    BOOT --> SMP{"hart 0-6 全部 online？"}
    SMP -- 否 --> FAIL["失败并保留日志"]
    SMP -- 是 --> TRUST{"FreeRTOS 已就绪并完成调度？"}
    TRUST -- 否 --> FAIL
    TRUST -- 是 --> PMP{"双向 PMP 探测通过？"}
    PMP -- 否 --> FAIL
    PMP -- 是 --> IO["VirtIO block、FatFs 和网络检查"]
    IO --> PROTO["ICMP、UDP/TCP、DNS、HTTP、NTP、TFTP"]
    PROTO --> HASH{"1 MiB TFTP SHA-256 一致？"}
    HASH -- 否 --> FAIL
    HASH -- 是 --> PASS["QS:TEST_PASS:m8-smoke"]
    PASS --> CLEAN["收集证据并移除 TAP"]
    FAIL --> CLEAN
```

| 验收门槛 | 必需证据 |
| --- | --- |
| SMP | `QS:HART_ONLINE:0` 至 `QS:HART_ONLINE:6` |
| 可信启动 | `QS:TRUSTED_READY` |
| 可信调度 | 调度 tick 后出现 `QS:TRUSTED_SCHED_OK` |
| 普通 domain 拒绝访问 | OpenSBI 配置的 PMP 权限；`QS:PMP_UNTRUSTED_DENY_OK` 及读、写、取指标记 |
| 可信 domain 拒绝访问 | OpenSBI 配置的 PMP 权限；`QS:PMP_TRUSTED_DENY_OK` 及读、写、取指标记 |
| 文件传输 | `QS:M7E_TFTP_1M_OK`，且对端无未完成数据包 |
| 总体结果 | `QS:TEST_PASS:m8-smoke` 且不存在 `QS:TEST_FAIL` |

## CI 与发布流程

```mermaid
flowchart TD
    CHANGE["Push 或 Pull Request"] --> HOST["host-tests<br/>Ubuntu 24.04"]
    HOST --> UNIT["make test-host"]

    TAG["推送 v* 标签"] --> TAGHOST["host-tests"]
    TAG --> M8["m8-smoke 工作流"]
    WEEKLY["每周定时"] --> M8
    MANUAL["手动触发"] --> M8
    PR["Pull Request"] --> PATHS["按变更路径分类"]
    PATHS --> M8
    PATHS -->|"仅文档"| SKIP["跳过运行时层级"]

    M8 --> CHECKOUT["检出直接子模块"]
    CHECKOUT --> DEPS["安装工具、恢复缓存、准备 FatFs"]
    DEPS --> BUILD["make m8-build"]
    BUILD --> SMOKE["sudo -E make m8-smoke"]
    SMOKE --> CONTRACTS["make test-build"]
    CONTRACTS --> ARTIFACT["上传 m8-serial-logs<br/>前序失败时仍尝试上传"]

    UNIT --> REVIEW["合并决策"]
    TAGHOST --> RELEASE["发布证据"]
    ARTIFACT --> RELEASE
```

GitHub Actions 在每次 push 和 Pull Request 时运行主机测试。主机 job 只运行主机
测试，不能证明 QEMU、TAP、网络或 PMP 证据。M8 每周运行、可手动触发，并会为每个
`v*` 发布标签自动运行。Pull Request 按变更路径纳入：`scripts/m8-tier.sh` 以
Pull Request 基线与当前检出的 Pull Request 修订（合并结果，即基线加上本次改动）
比对差异，再经 `scripts/m8-paths.sh` 选择运行时层级，
因此仅文档改动会跳过运行时层级，而 `kernel/`、`trusted/`、`platform/`、`patches/`、
`third_party/`、`user/`、运行时构建与测试脚本、`Makefile` 或工作流本身的任何改动
仍会运行完整 M8 验收层级。手动 `workflow_dispatch` 可在任意版本上强制使用完整层级。
层级划分刻意保持粗粒度：不提供裁剪版运行时层级，因为部分冒烟与完整 M8 验收无法区分。

层级选择器按失败关闭（fail closed）处理：基线或 head 版本不在本地检出中、`git diff`
报错、或变更路径列表为空时，都会选择完整层级并在 stderr 说明原因。这不是假设：
该门禁的第一版把 `git diff` 直接管道给 `m8-paths.sh`，用 `set -eu` 但没有 `pipefail`。
运行 38252078739 对一个改动了 `.github/`、`scripts/` 和 `tests/` 的 Pull Request
选择了 `tier: none`，原因是 `git diff` 在未取到的 head 上失败，而管道仍以 0 退出，
读取方把空列表当成了“仅文档改动”。看不到差异的门禁必须运行层级，而不是跳过。

同一批运行也暴露了版本为什么从未被取到：checkout 使用了
`fetch-depth: ${{ ... && 0 || 1 }}`，这在表达式语言里不是三元运算——`0` 是假值，
因此实际取到的是 `1`，每个 Pull Request 都在单提交克隆上做路径判定。现在表达式已
取反：Pull Request 会取完整历史，仅文档改动会真正跳过运行时层级，而不是落到
失败关闭路径上。

job 会记录所选层级、源码版本、自身冒烟墙钟时间以及恢复出的缓存大小。2026-10-25 至
2026-11-30 连续六次成功的每周运行测得：冒烟墙钟时间 31-44 秒（最近三次均为 36 秒），
`out/m8` 输出 60 MB，恢复缓存 467 MB，整个 job 墙钟时间 3.7-4.8 分钟，涵盖依赖安装、
缓存构建、冒烟、产物上传与清理。该层级在 Pull Request 上先作为参考性证据运行；
只有当这些运行显示缓存命中率与冒烟时长可接受后，才应在分支保护中将其设为必需。

`host-tests` job 中的 `make test-host` 只执行 Makefile 中 `test-host` 注册的脚本，
不会启动 QEMU 或 TAP。M8 job 在 `make m8-build` 之后运行直接的
`sudo -E make m8-smoke` 才会启动系统，随后运行 `make test-build`。运行时声明必须以
M8 job 的串口日志、对端统计、冒烟退出状态和上传产物为依据；`make test-build` 是
构建契约检查，不能替代冒烟验收。上传的产物集包含记录被测提交的
`source-revision.txt`，保留 14 天；job 在上传后删除 `out/m8`。

## 实施里程碑

```mermaid
flowchart LR
    M0["M0<br/>仓库基线"] --> M1["M1<br/>单 hart 启动"]
    M1 --> M2["M2<br/>SMP 与压力测试"]
    M2 --> M3["M3<br/>共用 VirtIO"]
    M3 --> M4["M4<br/>VirtIO net + TAP"]
    M4 --> M5["M5<br/>IPv4 + ping"]
    M5 --> M6["M6<br/>Socket、UDP、TCP"]
    M6 --> M7["M7<br/>DNS、HTTP、NTP、TFTP"]
    M7 --> M8["M8<br/>7 + 1 hart"]
    M8 --> M9["M9<br/>CI、文档、发布"]
```

分阶段的 `m1-*` 到 `m8-*` 脚本仍可用于针对性回归和故障定位。当前发布目标
是累计功能完整的 M8 配置。

## 仓库结构

| 路径 | 职责 |
| --- | --- |
| `kernel/` | SMP 内核、驱动、FatFs 移植、文件层和 TCP/IP 协议栈 |
| `user/` | 链接进测试镜像的用户应用 |
| `trusted/` | FreeRTOS S-mode 平台、移植层、调度演示和 UART2 驱动 |
| `platform/quard-star/` | 共用内存映射、启动资源和 domain/内核 DTS 文件 |
| `scripts/` | 环境、依赖、分阶段构建、冒烟、压力、TAP 和报告工具 |
| `tests/host/` | 主机单元、行为、脚本和契约测试 |
| `.github/workflows/` | 快速主机 CI 和完整 M8 QEMU/TAP CI |
| `third_party/` | 固定版本的上游子模块和锁定的 FatFs 源码包 |
| `patches/` | 项目自有的 QEMU 与 OpenSBI 集成补丁 |
| `docs/` | 设计、构建、迁移、限制和性能文档 |

第三方版本与许可证记录在 [THIRD_PARTY.md](THIRD_PARTY.md)。自有源码迁移
基线记录在[源码迁移](docs/source-migration.zh-CN.md)。

## 性能报告

可从 M8 集成测试产物或 M6C2 TCP 累计压力测试产物生成校验后的报告：

```sh
python3 scripts/perf-baseline.py --help
```

报告工具仅接受 `m8` 和 `m6c2-stress` 阶段，并以事务方式更新 JSON 与
Markdown 输出。时间数据只用于可比环境中的观测，不是跨主机 CI 通过阈值。
采集与比较规则见[性能基线](docs/performance-baseline.zh-CN.md)。

## 发布状态

当前版本为 `v1.0.2`，其精确发布提交已通过主机 CI 和 M8 QEMU/TAP 验收。

`v1.0.2` 是维护版本，使发布标签执行完整 M8 验收工作流，并强化性能报告校验
和输出回滚。它保留 `v1.0.1` 的维护内容，不扩展 `v1.0.0` 的协议或硬件支持边界。

`v1.0.0` 在 hart 7 引入 S-mode FreeRTOS 调度器，以及 OpenSBI domain 配置的、
在 QEMU 中进行双向探测的 PMP 权限。hart 7 获得 8 MiB 可信内存和 UART2；在经过
测试的 QEMU 模型中，hart 0-6 无权访问它们。

## 当前边界

- 仅支持 IPv4；未实现 IPv6、DHCP、TLS、HTTPS 和网络卸载。
- TCP 是经过测试的子集，不是完整 RFC 实现。累计 M8 验收只通过 HTTP 测试客户端路径；专门的 `m6c1-smoke`、`m6c2-smoke` 和 `m6c2-stress` 才分别覆盖已测试的握手、序号/确认、重传、关闭、监听/接收、echo 和压力路径。被动关闭路径已简化；发送采用停等式单段，单个载荷最多 512 B，固定 RTO 为 500 ms；未实现 TCP 选项、拥塞控制、RTT 估计和 SACK。
- 验收网络固定为 `192.168.100.0/24`；公网连接是可选项。
- TFTP 仅覆盖已测试的读取路径和 `windowsize=4`。
- 文件层是小型 FatFs 测试接口，不是 POSIX VFS。
- 隔离结果仅覆盖 QEMU 模型，不代表物理硬件、DMA 或侧信道安全。
- 原生 Windows TAP 网络不属于验收环境。

扩展安全或协议声明前，请阅读[当前限制](docs/limitations.zh-CN.md)。

## 文档

| 文档 | 用途 |
| --- | --- |
| [设计与实施说明](docs/quard-star-riscv64-net-design.md) | 详细架构、资源契约、里程碑和验收标准 |
| [构建与调试](docs/build-debug.zh-CN.md) | 环境、命令、日志、GDB 和故障定位 |
| [QEMU 演示](docs/qemu-demo.zh-CN.md) | 复现或重新渲染已验证的 M8 视频 |
| [当前限制](docs/limitations.zh-CN.md) | 安全、协议、平台和测试边界 |
| [性能基线](docs/performance-baseline.zh-CN.md) | 产物报告和比较规则 |
| [源码迁移](docs/source-migration.zh-CN.md) | 代码来源、归属措辞和迁移基线 |
| [第三方清单](THIRD_PARTY.zh-CN.md) | 依赖版本与许可证 |

## 开发工作流

项目包含直接实现、上游组件集成和 AI 辅助迭代。每项能力都通过源码、测试以及 QEMU/TAP 验收标记复核；计划文本和生成文本不作为运行证据。公开 Git 历史保持不改。

## 致谢

内核设计参考了清华大学开源 rCore 项目的思路。感谢 rCore 贡献者让操作系统
概念和实现技术更容易被学习者理解。代码来源见[源码迁移](docs/source-migration.zh-CN.md)。

项目自有代码按仓库中的 [MIT License](LICENSE) 分发。捆绑的第三方组件保留
各自的上游许可证。
