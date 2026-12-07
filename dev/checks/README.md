# dev/checks — 4 条核心数据完整性检查

GT1（2026-11-30）拆掉批处理门禁后，仓库里保留的**按需探针（不是门禁）**。
判据只有一条：**数据会不会坏、契约会不会断**；红是信息，不是提交关卡
（见 [`documentation/no-gates.md`](../../documentation/no-gates.md)）。覆盖：

| 文件 | 抓什么 | 检查数 |
| --- | --- | ---: |
| `check-document-model.lisp` | 节点/位置/区间/fragment/缓冲区投影 | 240 |
| `check-document-transaction.lisp` | 事务、回滚、撤销/重做、监听者契约 | 63 |
| `check-document-paths.lisp` | 路径位置、排序、编辑映射、随机属性测试 | 44 |
| `check-api-surface.lisp` | `eikonal.api` 分层表、稳定面签名基线 | 35 |

合计 382 条（2026-12-07 实测；条数以 `make test` 输出为准）。另有纯层 FiveAM 套件
（`eikonal.document/tests` 42 项、`eikonal.typesetting/tests` 215 项）由 `run.lisp` 一起跑。

## 怎么跑

```sh
make test                                    # 一个进程跑完纯层 + 4 条检查（约 6s）
make test-fast                               # 只跑纯层（秒级）
sbcl --non-interactive --load dev/checks/check-document-paths.lisp  # 单跑一条
```

单个文件也能跑：开头 `load ../bootstrap.lisp` 与 `support.lisp`，末尾由
`cl-user::*check-runner-active*` 决定要不要自己退出（runner 里不退出）。

## 失败信息

每条检查打一行 `@@@`；失败行带 `[检查文件名] 检查名`，进程退出码非 0。
`support.lisp` 只有计数器与 `check`/`report-audit`；没有失败现场 dump、看门狗或
超时环境变量——那些属于已拆掉的门禁编排。

`api-surface.sexp` 是稳定面签名基线；改稳定/实验/内部面之后用
`API_SURFACE_UPDATE=1 sbcl --non-interactive --load dev/checks/check-api-surface.lisp`
重写，并在 `CHANGELOG.md` 记一笔。

## 与旧 audits 的关系

旧 `dev/audits/` 的其余 67 个 `check-*.lisp` 已在 GT1.3 删除（git 历史保留）；
手动排查工具移到了 [`dev/probes/`](../probes)。设计文档（document-model /
architecture / rendering-roadmap）不随探针删除。
