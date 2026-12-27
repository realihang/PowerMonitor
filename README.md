# PowerMonitor

[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Shell](https://img.shields.io/badge/Shell-Bash-green.svg)](https://www.gnu.org/software/bash/)
[![Platform](https://img.shields.io/badge/Platform-Linux-blue.svg)](https://github.com/realihang/PowerMonitor)

**One terminal, two views of your Linux jobs.** See which GPU a process uses, how much memory it holds and where it ranks by CPU usage.

**一屏查看 Linux 服务器上的 GPU 和 CPU 任务。** 用进程编号（PID）对照两个面板，查找占用显存的任务及其 CPU、内存使用情况。

[English](#english) · [中文](#中文) · [Offline tests / 离线测试](#tests) · [Changelog](#changelog)

![Sample output showing two active GPUs, an idle GPU and the CPU process list / 两张显卡运行任务，一张空闲，下方为 CPU 进程](docs/terminal.svg)

> **Simulated data · 模拟数据**
>
> PID `6821` is on GPU 1 at 82 °C. GPU 2 has no compute jobs.
>
> PID `6821` 所在的 1 号卡温度为 82 °C。2 号卡没有计算任务。

<details>
<summary>Plain text from the demo / 查看演示命令的纯文本输出</summary>

```text
GPU Tasks
PID     USER         GPU TEMP/C  POWER/W  UTIL%  VRAM/MiB   CPU-TIME  COMMAND
3142    alice          0     67   183.25     86      6144   01:18:22  python train.py --epochs 40
6821    bob            1     82   247.80     98     12288   00:41:09  python eval.py --set night
-       -              2     36    15.80      0         0          -  [IDLE]

CPU Tasks
PID     USER          PR  NI   VIRT/KiB   RES/KiB STAT    %CPU  %MEM   CPU-TIME  COMMAND
3142    alice         19   0    8849200   3214000 Rl     320.5   4.8   01:18:22  python train.py --epochs 40
6821    bob           19   0    5184200   2048000 Sl     125.2   3.1   00:41:09  python eval.py --set night
7180    alice         19   0     302400     68400 S        2.8   0.1   00:00:08  python plot.py
7410    demo          19   0     102400     51200 S        0.2   0.1   00:00:04  bash

Review flagged PIDs: 6821
```

</details>

## English

### Quick start

Use Bash 4+ and Linux `ps` from procps-ng. The GPU panel uses `nvidia-smi` from the NVIDIA driver. The CPU panel still works on machines without it.

```bash
git clone https://github.com/realihang/PowerMonitor.git
cd PowerMonitor
bash tests/test_myjob.sh --demo   # Simulated processes only
source ./myjob.sh
myjob                            # Your live jobs
```

For a single run, use `bash myjob.sh`. To keep `myjob` available in new Bash sessions, copy [myjob.sh](myjob.sh) to `~/.script/myjob.sh` and add `source ~/.script/myjob.sh` to `~/.bashrc` once. No username edit is required. A nonempty `USER_NAME` overrides `USER`, and a username on the command line takes precedence.

| Command | Result |
| --- | --- |
| `myjob -w` | Refresh after a one-second pause. Stop with Ctrl+C. |
| `myjob -a` | Include other users and idle GPUs. |
| `myjob -c 'train.py --epochs'` | Find this exact, case-sensitive substring in the full command, before shortening it for display. |
| `myjob -i 0` | Restrict the GPU panel to device 0. The CPU ranking stays independent. |
| `myjob alice` | Show Alice's tasks. With `-a`, highlight Alice's rows. |
| `myjob --watch --all --id 1 --cmd python` | Combine filters. Use `myjob --help` for all options. |

### Reading the panels

- The CPU panel lists the 15 highest-CPU matches and any additional GPU processes shown above. A job using two GPUs appears once in the CPU panel. `CPU-TIME` is cumulative processor time.
- Yellow and cyan highlight the selected user's jobs. Gray indicates other users. Green `[IDLE]` means no reported compute processes. A failed GPU query displays an availability message instead.
- Red indicates GPU temperature ≥ 80 °C, CPU usage ≥ 2000%, or a zombie process (`Z`). Check the listed PIDs and the device before taking action. PowerMonitor only displays information.
- Redirected output is plain text. Use `NO_COLOR=1 myjob` to disable color in a terminal. Review command arguments for private data before sharing a screenshot.

## 中文

### 快速上手

需要 Bash 4 及以上版本，以及 Linux 的 `ps`（procps-ng）。GPU 面板读取 NVIDIA 驱动附带的 `nvidia-smi`。没有 NVIDIA 显卡时仍能查看 CPU 任务。

```bash
git clone https://github.com/realihang/PowerMonitor.git
cd PowerMonitor
bash tests/test_myjob.sh --demo   # 先用模拟数据看效果
source ./myjob.sh
myjob                            # 查看自己的实际任务
```

只查看一次可直接运行 `bash myjob.sh`。若希望新终端也能使用 `myjob`，把 [myjob.sh](myjob.sh) 复制到 `~/.script/myjob.sh`，在 `~/.bashrc` 中添加一行 `source ~/.script/myjob.sh`。脚本默认读取 `USER`，已有的非空 `USER_NAME` 优先，命令行指定的用户名优先级最高。

| 参数 | 示例 | 效果 |
| --- | --- | --- |
| `-w` / `--watch` | `myjob -w` | 每轮显示后等待一秒再刷新，用 Ctrl+C 退出 |
| `-a` / `--all` | `myjob -a` | 同时显示其他用户的任务和空闲显卡 |
| `-c` / `--cmd` | `myjob -c 'train.py --epochs'` | 在完整命令中按字面匹配，区分大小写。用引号保留空格 |
| `-i` / `--id` | `myjob -i 0` | 只看 0 号卡，CPU 排名仍独立计算 |
| 用户名 | `myjob alice` | 只查看 alice 的任务。配合 `-a` 时突出显示 alice |
| `-h` / `--help` | `myjob --help` | 显示帮助 |

组合示例 `myjob -w -a -i 1 -c python` 会持续刷新，GPU 面板只显示 1 号卡上命令含 `python` 的任务，CPU 面板显示所有用户的匹配任务。

### 怎么看面板

- CPU 面板按使用率列出前 15 个匹配进程，并补上 GPU 面板中未进前 15 的进程。同一进程使用多张卡时，CPU 面板只显示一次。`CPU-TIME` 表示累计 CPU 时间。
- 黄色与青色表示选定用户的任务，灰色表示其他用户的任务。绿色 `[IDLE]` 表示显卡没有报告计算进程。查询失败会单独提示。使用命令过滤时会隐藏空闲卡。
- GPU 温度达到 80 °C、CPU 使用率达到 2000% 或出现僵尸进程（`Z`）时，相关行会标红。底部列出的 PID 供人工核查。脚本只读，不会终止进程。
- 重定向输出时自动关闭颜色，终端中可用 `NO_COLOR=1 myjob` 关闭颜色。分享截图前请检查命令参数中是否含有隐私信息。

### How a refresh works · 刷新流程

```mermaid
flowchart LR
    P["ps · 进程快照"] --> F["Filter by user and command<br/>筛选用户和命令"]
    F --> G["GPU tasks · 显卡任务"]
    N["nvidia-smi · 设备与进程"] -->|PID| G
    F --> C["CPU top 15 · CPU 排名前 15"]
    G --> D["CPU panel · 去重合并"]
    C --> D
```

<a id="tests"></a>

## Offline tests · 离线测试

The test script supplies sample outputs for `ps` and `nvidia-smi` and replaces `sleep` to exercise two refreshes. No GPU is required. Run these commands from the repository root.

测试用固定样本替代真实进程和显卡查询，并模拟两次刷新。无需 GPU，在仓库根目录运行即可。

```bash
bash tests/test_myjob.sh --demo
bash tests/test_myjob.sh
shellcheck -x myjob.sh tests/test_myjob.sh  # Optional / 可选
```

## Changelog

### Unreleased

- Reuse one process snapshot per refresh, handle missing GPUs and validate options.
- Preserve literal filters in watch mode and show flagged PIDs for review.
- Add a hardware-free demo and regression checks.

### v1.0.0 — 2026-03-27

- Initial release with GPU and CPU panels, watch mode, filtering and alerts.
