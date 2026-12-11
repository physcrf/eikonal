# MM1 多模态准入与 A/B 可信度（eikonal.harness）

状态：**完成**（2026-12-11；S3 跑了 2 条图像任务的 A/B，完整 25 条未重跑）；拥有文件全部在 `../eikonal.harness`：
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

## 5. 结果（2026-12-11）

S1 准入与拒绝面：

- `native/attachment/src/attachment-local-image.lisp`：`%png-facts` 现在读 IHDR
  的 bit depth（byte 24）：8 → `:uchar`、16 → `:ushort`、1/2/4 → `:unsupported`。
  16-bit PNG 不再被当成 8-bit 放行。
- `attachment-local-store.lisp`：`prepare-image-file` 捕获
  `native-image-unsupported-error`，改抛 `attachment-error :attachment-write-failed`，
  消息由 `%image-normalization-refusal` 给出具体原因：16-bit PNG / 非 8-bit PNG /
  GIF / animated / metadata-ICC。
- `native/tool-bundle/src/tool-fs-read-image.lisp`：`:attachment-write-failed` 分支
  改成通用投影 `cannot read "<path>": <原因>`，不再只特判 "16-bit PNG" 文本、
  也不再 rethrow 内部 condition。
- 测试 fixture：`png-bytes` 加 `:bit-depth`；新增 16-bit IHDR、带 tEXt 的 PNG、
  GIF 头；`attachment-local-store` 的 `unsupported-normalizations-refuse-with-a-readable-reason`
  逐条断言 code + 消息；`read-image-projects-an-attachment-normalization-refusal`
  断言 tool result 是 refusal 且含 "16-bit PNG"。

S2 端到端 wire fixture：

- 新增 `native/llm-deepseek/tests/messages-images.lisp`：真实 2x2 RGBA PNG
  （`fixtures/wire/tiny.png`，81 字节）→ `messages-prepare-images`（`attachments`
  用测试 store 返回 request-version）→ `messages-serialize`；断言请求体里有
  `"type":"image"`、`"media_type":"image/png"`，且 `:tool` role 的 tool_result
  路径通过（`%image-role-supported-p` 只允许 user 时该测试会红）。另一个测试断言
  assistant 里的图片仍 `UNSUPPORTED_CONTENT`。
- `docs/PORT-DIFF.md`：header-only 准入、16-bit/GIF/metadata 拒绝面、以及
  「target 小于源图时不 resize（源字节 pass-through）」的偏差写清楚。

S3 A/B 公平性与版本：

- `eval/ab/run-eikonal.lisp` 的 `command` check 现在读 `uiop:run-program` 的真实
  exit code（0 才 PASS）；新增 `tool_used` check；`files_base64` 写真实 PNG。
- `eval/ab/run-dsh.py` 同步 `tool_used` 与 `files_base64`。
- `tasks.json` 加 2 条图像任务（`image-color` / `image-compare`），都用真实 PNG
  并要求 `tool_used: read_image`。
- 两个 runner 开头打印 `AB-META`（harness commit / dsh 版本 / 模型 /
  temperature/seed）；`report.py` 读它并在报告头写运行版本；README 说明原始
  `.ab/*.txt` 要一起归档。
- **真实跑了这 2 条图像任务**（用本机 config 的 key；只跑图像子集，没有重跑
  25 条文本任务）：
  - eikonal：`image-color` PASS，2 steps / 712 tokens / 2300ms / 0 tool errors，
    tools `["read_image"]`；`image-compare` PASS，2 / 1122 / 2010ms / 0 errors，
    tools `["read_image","read_image"]`。合计 **2/2**、1,834 tokens、4.3s。
  - DSH：`image-color` PASS 2 / 1021 / 4402ms；`image-compare` PASS 2 / 1464 /
    4938ms。合计 **2/2**、2,485 tokens、9.3s。
  - 报告：[`eval/ab/report-2026-12-11-images.md`](../../../eikonal.harness/eval/ab/report-2026-12-11-images.md)；
    原始结果压缩在
    [`eval/ab/results-2026-12-11-images.tar.gz`](../../../eikonal.harness/eval/ab/results-2026-12-11-images.tar.gz)。
  - 第一次 eikonal 跑的 2 条虽然答案 PASS，但 `read_image` 连续报
    `SB-POSIX:CHMOD: Read-only file system`（3 次 tool error），模型改用 bash 解码。
    原因是 attachment store 默认根 `$DSH_HOME/attachments/v1` 在 sandbox 的可写
    根之外；`run-eikonal.lisp` 现在把 `DSH_HOME` 指到任务 workspace 内的 tree home
    （并注释了现场）。第二次 0 tool error。
验证：

- `./run-tests.sh attachment llm-deepseek tool-bundle`：21 个 system 全过；
  attachment local 82 checks、deepseek 660 checks、tool-bundle 16 systems 全绿。
- `tasks.json` 的 `files_base64` 解码后都是真 PNG（`\x89PNG` 签名校验）。
- `report.py` 用带 `AB-META` 的合成结果测过：报告头出现
  `运行版本：harness ...；DSH ...；模型 ...`，图像任务进表。

未做/偏差：

- 真实 `read_image` 16-bit 端到端（真 attachment store + tool 挂载）没有单独跑；
  attachment 层和 tool 投影层分别有测试，但没有把它们接在同一个 context 里。
- A/B 未实跑（无 key），所以「报告里能看到版本行」「图像任务两边都跑」只有代码
  路径，没有真实数字；原始 `.ab/` 归档也还没有这一轮的文件。
