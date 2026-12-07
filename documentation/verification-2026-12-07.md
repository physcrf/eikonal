# 验收证据 · 2026-12-07

> 本页记录当前 checkout 上**实际跑过**的命令与数字；不是门禁，也不是发布声明。
> 任务状态见 [tasks/README.md](tasks/README.md)；历史数字以命令输出为准。

## 已完成的线

| 线 | 证据 |
| :--- | :--- |
| PF1 页面前言清理 | 旧 page-header/page-package 删除；页面测试迁移到 `modern-page-text` |
| CM1 caret 运动 | `check-caret-diagnostics` 4/0；`check-backspace-range` 17/0 |
| KN1 手势名 | `check-gesture-names` 17/0 |
| TM1 外观设置 | `check-appearance-ui` 40/0；`make chrome-icons` 26/0 |
| DO1 文档卡片 | `check-card-box` 10/0；`check-choice-card` 12/0；`check-table-grid` 3/0；`visual-belt` 0/19；eikonal.pdf test 3/3 |
| V 评审线 | V0–V5：`check-annotation-cache` 2/0；`check-ime-preedit` 3/0；`make test` 382/0 |
| RH1.0 | harness `check-doc-drift` OK；`usage-report --check` 184 系统；tag `port-freeze-2026-12` |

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

## harness（RH1 切片）

- `HOME=/home/crf ./run-tests.sh`：**selected=160 passed=160 failed=0**
  - 四次 system 合并后复跑；测试系统少 4 个，selected 164→160，仍全绿
  - API 套件单独跑：**60 checks**
- boot.turn 68 / agent-loop 2542 / native.tools 2235 / host 189 /
  sandbox-local 91 / context-provider 10 / api 17 checks
- 详见 harness `docs/verification-2026-12-07.md`

## 未完成

- **RH1.1–RH1.4**：回合事务、API 收窄、活上下文、信任边界；目前只有 RH1.0
  定标（重规划、usage、eval 骨架、tag）。
- V5 的 document-window 整窗迁移按条件项口径未做（已共用样式/painter）。
