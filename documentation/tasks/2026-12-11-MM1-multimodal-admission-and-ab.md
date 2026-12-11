# MM1 多模态准入与 A/B 可信度（eikonal.harness）

状态：**design**（2026-12-11，未开工）；拥有文件全部在 `../eikonal.harness`：
`native/attachment/src/attachment-local-image.lisp`、`native/tool-bundle/src/tool-fs-read-image.lisp`、
`native/attachment/tests/`、`eval/ab/run-eikonal.lisp`、`eval/ab/report*`、`docs/PORT-DIFF.md`、
`eval/README.md`。**本页是窗口 brief；harness 仓没有独立 tasks 目录，路线图仍挂在
`docs/replan-2026-12.md`。**

## 0. 为什么现在做

- `read_image` 是自开发回路的「眼睛」，2026-12-11 08:50 起靠 header 准入工作
  （`68e146c`），但 `%png-facts`（`attachment-local-image.lisp:151`）不读 IHDR 的
  bit depth（offset 24），统一写 `:depth :uchar`：**16-bit PNG 会被放行**，而
  `read_image` 的工具描述（`tool-fs-read-image.lisp:334`）明确说「16-bit 会被拒」。
  GIF / 带 metadata 的图在重编码处失败，错误没有统一成模型可读的 refusal
  （`:attachment-write-failed` 只特判 16-bit 文本，其余 rethrow）。
- 没有任何已提交的端到端测试覆盖「真 PNG → read_image → tool message → provider wire」；
  真实 1446×896 PNG 只是提交信息里的手工验证。
- A/B 的 `command` 检查（`eval/ab/run-eikonal.lisp:74`）在 `:ignore-error-status t` 后
  无条件返回 T，两条任务恒过；DSH 版本没钉（README 写 `0.2.2-alpha.2-351`、本机
  checkout `0.2.1-rc.2`、实跑 `0.2.2-rc.5`），原始结果入库缺失，25 条任务全是文本，
  不覆盖多模态。

## 1. 目标

1. 准入与描述一致：不支持的头必须在准入处拒，且拒绝信息模型可读。
2. 一条端到端 fixture 证明请求里真的有 image part。
3. A/B 的每条 check 都能失败；报告记录运行版本；至少覆盖一次图像任务。

## 2. 切片

### S1 位深与拒绝面

- `%png-facts` 读 `%u8 data 24`（bit depth）与 color type：非 8-bit → 返回
  `:unsupported-bit-depth`（或统一 `detected-image` 的 `:depth` 事实），由
  `prepare-image-file` 给出可读 refusal。
- GIF / metadata / 超预算：统一成 `:refused <reason>` 的模型可读文本，不 rethrow
  内部 condition；`read_image` 的 `:attachment-write-failed` 分支改成通用投影。
- 补 fixture：8-bit RGBA、16-bit RGB、带 tEXt 的 PNG、动画 GIF；断言 16-bit 被拒。

**验收**：`read_image` 一张 16-bit PNG → tool result 是 refusal，没有外发请求；
描述、实现、PORT-DIFF 三处一致。

### S2 端到端 wire fixture

- 一条 scenario / test：真 PNG → `read_image` → 模拟下一步请求 → `messages-prepare-images`
  → 序列化后的请求体里出现 image part（字节/结构断言，不联网）。
- 覆盖 `:tool` role（`03b785f` 的回归点）：tool message 带图时整段 history 可发送。
- 记录 provider 侧的 image 参数（media type/尺寸/字节），与 `ca3d10c` 的 pass-through
  行为对齐；target 小于源图时不 resize 的偏差写进 `PORT-DIFF.md`。

**验收**：fixture 绿；把 `%image-role-supported-p` 改回只允许 `:user` 时 fixture 红。

### S3 A/B 公平性与版本

- `command` check 返回真实 exit code（去掉 `:ignore-error-status t` 或读 `uiop:run-program`
  的第二个返回值）。
- 报告头记录 `dsh --version`、harness commit、模型名、温度/seed（有就记）。
- `.ab/` 原始结果入库或压缩入库（至少 eikonal 侧）；报告注明单次运行。
- 加 2 条图像任务（看 PNG 回答内容/比较两张图），否则评测看不见刚修的能力。

**验收**：故意改坏一条 fixture，A/B 报 FAIL；报告里能看到版本行；图像任务在两边都跑。

## 3. 约束

- 不追上游版本（`PORT-DIFF.md` 的「上游冻结」决定不变）；新模块理由必须是 eikonal 需求。
- header-only 是明确的降级，不要求引入解码器；但拒绝面必须诚实、可读。
- 不把 A/B 做成门禁；它是报告。
- 改 harness 后记得同步 `../eikonal/dev/deps.sexp` 的 pin（SD1 的收口项）。
- eikonal 侧要重启才加载 harness 改动；验证前先重启。

## 4. 新会话 brief

先读 `%png-facts`、`prepare-image-file`、`messages-prepare-images`、`read_image` 的描述
与 `eval/ab/run-eikonal.lisp` 的 check 分发。S1 最独立，先做；S2 依赖 `fixtures/wire/`
的既有形状；S3 最后跑（要 API key）。开工前在 `../eikonal` 拿锁，避免 pin 并发。

## 5. 结果（未开工）

（完成后写：拒绝面表、fixture 名与断言、A/B 版本行与图像任务结果、PORT-DIFF 更新、
pin 是否同步。）
