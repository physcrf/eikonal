;;; 性能/内存预算（Q1-A6）。
;;;
;;; 记录基线，审计拿「当前值 vs 基线」比对：
;;;   * 超过 **上限**（:limit-ms / :limit-mb）→ 审计红；
;;;   * 比基线慢 20% 以上但没破上限 → 打印 `!! 回归 > 20%`（报警但不红，机器差异不该
;;;     拦住提交）；
;;;   * 数字与上限都写在这个文件里，审计只读它。
;;;
;;; 场景（数字是 2026-11-04 本机实测，SBCL 2.6 / Ubuntu 26.04）：
;;;   :large-text      10MB 纯文本文档的建模与取正文
;;;   :chat-5k         5000 条消息的聊天 document 投影
;;;   :typeset-viewport 5000 条消息的首次排版
;;;   :incremental     一条消息追加后重新取排版（增量路径）
;;;   :long-line-1mb   1MB 单行（minified JSON/日志）的建模、取正文与排版
;;;   :word-motion-20k 20k 行文档上一次 C-右（document-word-range 每次取整篇纯文本）
;;;
;;; 更新基线：跑 `sbcl --non-interactive --load dev/audits/check-perf-budget.lisp`
;;; 看它打印的 @@@ PERF 行，把 :baseline-ms / :baseline-mb 改成新值并改 :recorded。
;;; **上限不要跟着调**，除非有理由（那等于把预算删了）。
;;;
;;; 30 分钟编辑 soak 不进这个审计（太慢），见 dev/bench/soak.sh。

(:format 1
 :recorded "2026-11-11"
 :scenarios
  ((:id :large-text
    :baseline-ms 500 :limit-ms 3000
    :baseline-mb 120 :limit-mb 400
    :note "10MB 文本：make-text-document + plain-text + node-count")
   (:id :chat-5k
    :baseline-ms 60 :limit-ms 2500
    :baseline-mb 160 :limit-mb 400
    :note "5000 条消息的 chat-session-document（message-node 投影）")
   (:id :typeset-viewport
    :baseline-ms 120 :limit-ms 2500
    :baseline-mb 200 :limit-mb 500
    :note "5000 条消息首次 typeset（宽 800）")
   (:id :incremental
    :baseline-ms 10 :limit-ms 1500
    :baseline-mb 0 :limit-mb 0
    :note "追加一条消息后的增量排版（不重新数内存）")
   (:id :long-line-1mb
    :baseline-ms 100 :limit-ms 1500
    :baseline-mb 7 :limit-mb 300
    :note "1MB 单行：make-text-document + plain-text + node-count + typeset（宽 800）")
   (:id :word-motion-20k
    :baseline-ms 6 :limit-ms 500
    :baseline-mb 5 :limit-mb 200
    :note "20k 行文档上 document-word-range 一次 C-右（取整篇纯文本 + 边界）")))
