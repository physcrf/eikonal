# 验收证据 · 2026-12-07

> 历史快照：本页记录 2026-12-07 当天**实际跑过**的命令与数字；不是门禁，也不是
> 发布声明。同日稍晚，`make docs` / `make style` / `make error-policy` /
> `make release-check` 与全部文本扫描器已删除（见 [no-gates.md](no-gates.md) §7），
> 本页的对应命令只作当时的记录。
> 任务状态见 [tasks/README.md](tasks/README.md)；历史数字以命令输出为准。

## 已完成的线

| 线 | 证据 |
| :--- | :--- |
| PF1 页面前言清理 | 旧 page-header/page-package 删除；页面测试迁移到 `modern-page-text` |
| CM1 caret 运动 | CM1.1–CM1.6；`check-caret-diagnostics` 4/0；`check-backspace-range` 17/0 |
| KN1 手势名 | `check-gesture-names` 17/0 |
| TM1 外观设置 | `check-appearance-ui` 40/0；`make chrome-icons` 26/0 |
| DO1 文档卡片 | `check-card-box` 10/0；`check-choice-card` 12/0；`check-table-grid` 3/0；`visual-belt` 0/19；eikonal.pdf test 3/3 |
| V 评审线 | V0–V5：`check-annotation-cache` 2/0；`check-ime-preedit` 3/0；`make test` 382/0 |
| RH1 | harness 全量 113/113；API 155+10；system 78；40 条 eval before/after 7/30/3→6/31/3；压缩 1650→338 |

## 本轮全量复跑（2026-12-07）

| 命令 | 结果 |
| :--- | :--- |
| `make test` | **382/0 / TEST-OK** |
| `make smoke` | **SMOKE-OK** |
| `make chrome-icons` | **26/0** |
| `make visual-belt` | **0/19**（39s；当时 19 个场景；2026-12-08 已是 23 个，见下） |
| `check-appearance-ui` | **40/0** |
| `check-choice-card` | **12/0** |
| `check-annotation-cache` | **2/0** |
| `check-ime-preedit` | **3/0** |
| `eikonal.pdf make test` | **3/3 PASS** |
| `make docs` / `make index` | 绿（两个目标已于 2026-12-07 删除，见 [no-gates.md](no-gates.md) §7） |

## RF1.0.3 全量复跑（2026-12-08）

RF1.0.3 的口径：**每个消费者套件各跑一次、各自报数**；任一消费者红时，任何
`completed` 都不成立（本表就是为此补的）。2026-12-07 那次的「全部 0 失败」
只覆盖了核心与当时跑到的包，没有覆盖下面三处红。

| 套件 | 命令 | 结果 |
| :--- | :--- | :--- |
| 核心数据不变量 | `make test` | **382/0 / TEST-OK**（5.7s） |
| 窗口冒烟 | `make smoke` | **5/0 / SMOKE-OK**（日志里有 1 条 state 目录只读告警，不影响检查） |
| 视觉安全带 | `make visual-belt` | **0/23 有差异**（35.4s；基线于 2026-12-08 重建，见 RF1.1） |
| clim 自身套件 | `asdf:test-system "eikonal.clim"` | **2193/0**（2026-12-07 是 2178/1：测试引用了未定义的符号） |
| eikon 包 | `make test`（eikonal.eikon） | **全部通过**：check-eikon-mode 95/0、check-eikon-figure 20/0 等 |
| markdown 包 | `make packages` 内 | **全部通过** |
| math 包 | `make packages` 内 | **全部通过**（2026-12-07 有 3 个文件红：旧 `make-empty-standard-buffer`） |
| pdf 包 | `make packages` 内 | **全部通过** |
| ebib 包 | `make packages` 内 | **全部通过** |
| latex 包 | `make packages` 内 | **全部通过**（2026-12-07 是加载失败：调用已删除的 `write-page-header`） |
| 全部同级包 | `make packages` | **EXIT=0**（6 个包：markdown/math/eikon/pdf/ebib/latex） |

本轮修掉的跨仓红（都是「核心绿、消费者红」）：

1. **latex 页写端**还调用 PF1 删掉的 `eikonal.page:write-page-header`，整个系统
   编译即 READ error（`check-latex` 不可运行）。改为 PF1 四段式：preamble +
   document + pagedata，payload 收集与核心 file-io 写端同一套。
2. **math 的三个 check 文件**还调用 PB1 之后不存在的
   `eikonal.editor.api:make-empty-standard-buffer`；改用
   `eikonal.base:make-empty-text-buffer`，并把页面断言从带包名符号改成
   PF1 的「短名 + `:requires`」。
3. **clim 的 single-pass 测试**引用了 `eikonal.clim::`（新 intern 的符号）里的
   `event-matches-gesture-p`，函数定义在 `eikonal.clim.internals`；同时
   `C-S-M` 的完整修饰位匹配被 K3 的单向归一去掉了（见 RF1.0.2）。

未复跑：harness `run-tests.sh`（113/113 是 2026-12-07 的数字；RF1.2 会动测试
系统与 sandbox 证据，复跑放在那条线）。`make packages` 不含 clim/export：
clim 用上面的 `asdf:test-system`，export 没有独立测试入口。

## harness（RH1）

- `HOME=/home/crf ./run-tests.sh`：**selected=113 passed=113 failed=0**
- API 套件：**155 + 10 context checks**
- boot.turn 68 / agent-loop 2542 / native.tools 2235 / host 189 /
  sandbox-policy 60 / util.timeout 88
- system 数：**78**（初始 184）；`usage-report --check` OK
- eval：40 条真实录制；before `7 PASS / 30 FAIL / 3 SKIP`，
  after `6 PASS / 31 FAIL / 3 SKIP`；压缩保真 **1650→338 tokens，20→4 messages**
- 详见 harness `docs/verification-2026-12-07.md` 与 `eval/README.md`

## 已知 limits

- CM1：真窗口按键/像素回归未跑（无活动 frame）；检查以 headless 为准。
- RH1.3：3 条 `:context-section` 在标准树没有编辑器 provider，保留 SKIP。
- RH1.4：真 bwrap 红队在本机 namespace 限制下 SKIP。
- GM1 仍是 design，未开工；V5 的 document-window 整窗迁移按条件项口径未做。
