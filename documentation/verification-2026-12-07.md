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
| `make visual-belt` | **0/19**（39s；GUI API 迁移后复跑仍 0/19） |
| `check-appearance-ui` | **40/0** |
| `check-choice-card` | **12/0** |
| `check-annotation-cache` | **2/0** |
| `check-ime-preedit` | **3/0** |
| `eikonal.pdf make test` | **3/3 PASS** |
| `make docs` / `make index` | 绿 |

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
