;;;; markdown-nodes.lisp — Markdown 块 -> document 节点 + document codec。
;;;;
;;;; 从 eikonal.chat 迁入；解析器在 markdown.lisp。这里只依赖 document/API，
;;;; 不依赖聊天。图片/公式 resolver 和 link maker 由 markdown 包自己的动态变量提供；
;;;; 聊天调用时用 let 绑定它们。
(cl:in-package #:eikonal.markdown)

(defvar *inline-resolver-context* nil
  "Dynamic context for inline resolvers: an INLINE-RESOLVER-CONTEXT or NIL.

Chat binds it while projecting a message, so a relative image path resolves
against the message's directory.  Direct callers get a fresh empty context.")

(defun current-inline-resolver-context ()
  "The active resolver context, or a fresh empty one."
  (or *inline-resolver-context*
      (eikonal.document:make-inline-resolver-context)))

(defun markdown-run-nodes (runs &key bold heading-level)
  "把 Markdown 的 run 表变成节点；图片/公式/链接交给已注册的 resolver。

:bold / :italic / :code 等仍落成节点属性；resolver 只负责把语法 payload 变成对象。
没有 resolver 时退回纯文本/alt/label。

合并后的引用块用 `(:line t)` run 表示引用内部的换行；这里落成 LINE-BREAK，块级
消费者（tree/chat/typesetter）不必再各自解析引用行。
"
  (let ((context (current-inline-resolver-context)))
    (mapcar (lambda (run)
              (if (getf run :line)
                  (eikonal.document:make-line-break)
                  (let* ((image (getf run :image))
                         (math (getf run :math))
                         (link (getf run :link))
                         (plain-link-p
                           (and link
                                (not (or (getf run :bold) (getf run :italic)
                                         (getf run :code) (getf run :strikethrough)
                                         image (getf run :script)))))
                         (object
                           (cond
                             (image
                              (eikonal.document:call-inline-resolver
                               :image (list :url image :alt (getf run :text))
                               context))
                             (math
                              (eikonal.document:call-inline-resolver
                               :math math context))
                             (plain-link-p
                              (eikonal.document:call-inline-resolver
                               :link (list :label (getf run :text)
                                           :url link)
                               context)))))
                    (cond
                      (object
                       (eikonal.document:make-inline-object
                        object
                        :attributes (when heading-level
                                      (list :heading-level heading-level))))
                      (plain-link-p
                     (eikonal.document:make-text-run
                        (getf run :text)
                        :attributes (append (list :link link)
                                            (when (getf run :script)
                                              (list :script (getf run :script)))
                                            (when heading-level
                                              (list :heading-level heading-level)))))
                      (t
                       (eikonal.document:make-text-run
                        (getf run :text)
                        :attributes (append (when (or bold (getf run :bold))
                                              '(:bold t))
                                            (when heading-level
                                              (list :heading-level heading-level))
                                            (when (getf run :italic) '(:italic t))
                                            (when (getf run :code) '(:code t))
                                            (when (getf run :strikethrough)
                                              '(:strikethrough t))
                                            (when (getf run :script)
                                              (list :script (getf run :script)))
                                            (when image
                                              (list :image image))
                                            (when link
                                              (list :link link)))))))))
            runs)))

(defun markdown-indent-prefix (block)
  (let ((indent (min (or (getf block :indent) 0) 16)))
    (and (plusp indent)
         (eikonal.document:make-text-run
          (make-string (* 2 indent) :initial-element #\Space)))))

(defun markdown-line-nodes (nodes)
  "一行：NODES 后跟一个 LINE-BREAK。"
  (append nodes (list (eikonal.document:make-line-break))))

(defun markdown-string-columns (string)
  "STRING 在等宽网格里占几列：拉丁 1、汉字/全角 2。

表格的列宽与补空格按**显示列**算，不按字符数。否则「名称/中文名」和「foo」
都被当成 3 个字符宽，表头与表体的竖线永远对不齐（旧聊天视图有这条，迁到
document 节点时丢了）。"
  (loop for character across string
        sum (if (> (char-code character) 127) 2 1)))

(defun markdown-block-id (block)
  "同属一块的节点共用的 id：围栏用首行源起点（解析器算好），其他块用自己的起点。

聊天/呈现层按这个 id 分组（块身份是内容事实），不再靠 `:CODE-FIRST` /
`:TABLE-LAST` 这类画法提示反推「哪行属于哪块」。
"
  (or (getf block :block-start)
      (getf block :source-start)))

(defun markdown-block-nodes (block)
  "一个 Markdown 块 -> 若干节点（行内节点 + LINE-BREAK）。

表格不再走摊平投影（聊天/预览都用树里的 :TABLE 块）；这里的 :TABLE 分支已删。"
  (case (getf block :kind)
    (:blank
     (list (eikonal.document:make-line-break)))
    (:rule
     ;; 水平线是**块**，不是 8 个 U+2500 文本字符：块宽撑满可用宽，绘制层画贯穿线。
     ;; 以前聊天里只有一条约 150px 的短线（2026-11-16 GUI 审查 §3.2）。
     (markdown-line-nodes
      (list (eikonal.document:make-block :rule nil))))
    (:code
     (markdown-line-nodes
      (list (eikonal.document:make-text-run
             (getf block :text)
             :attributes (append (list :code t :code-block t
                                       :block-id (markdown-block-id block)
                                       :block-kind :code)
                                 (when (getf block :block-first)
                                   (list :block-first t))
                                 (when (getf block :block-last)
                                   (list :block-last t))
                                 (when (getf block :language)
                                   (list :code-language
                                         (getf block :language))))))))
    (:link-definition nil)
    (:indented-code
     (let ((lines (getf block :text))
           (id (markdown-block-id block)))
       (loop for line in lines
             for first = t then nil
             append (append (unless first
                              (list (eikonal.document:make-line-break)))
                            (list (eikonal.document:make-text-run
                                   line
                                   :attributes (append (list :code t :code-block t
                                                             :block-id id
                                                             :block-kind :code)
                                                       (when (getf block :block-first)
                                                         (list :block-first t))
                                                       (when (getf block :block-last)
                                                         (list :block-last t)))))))))
    (:math-block
     ;; 块级公式把 :MODE 标成 :DISPLAY：resolver 据此选展示式（$$ 里的 ∑/∫ 上下限
     ;; 才在上下而不是旁边）。行内 $...$ 不带 mode，按行内排版。
     (let* ((expression (getf block :text))
            (context (current-inline-resolver-context))
            (object (eikonal.document:call-inline-resolver
                     :math expression
                     (and context
                          (eikonal.document:make-inline-resolver-context
                           :base-directory
                           (eikonal.document:inline-resolver-context-base-directory
                            context)
                           :source (eikonal.document:inline-resolver-context-source context)
                           :mode :display)))))
       (markdown-line-nodes
        (if object
            (list (eikonal.document:make-inline-object object))
            (list (eikonal.document:make-text-run
                   expression :attributes '(:code t)))))))
    (:html
     (loop for line in (getf block :text)
           append (markdown-line-nodes
                   (list (eikonal.document:make-text-run line)))))
    (:heading
     (markdown-line-nodes (markdown-run-nodes (getf block :runs)
                                              :bold t
                                              :heading-level (getf block :level))))
    (:task
     ;; 列表项是**块**：marker/空格由排版层合成，不再是正文里的字面文本。
     ;; 以前聊天把 `- ` / `2. ` 拼进 text-run，光标走到 marker 后面时停在
     ;; 那个空格里（空格半宽），看起来像“光标只占汉字一半”，下一格才到正文
     ;; （用户 2026-11-16 报）。块化后正文路径从字符本身开始，marker 不占
     ;; 正文位置。
     (list (eikonal.document:make-block
            :list-item
            (markdown-run-nodes (getf block :runs))
            :attributes (append
                         (list :marker (getf block :marker)
                               :indent (getf block :indent)
                               :ordered nil
                               :checked (getf block :checked))
                         (when (markdown-block-id block)
                           (list :block-id (markdown-block-id block)))))))
    (:bullet
     (list (eikonal.document:make-block
            :list-item
            (markdown-run-nodes (getf block :runs))
            :attributes (append
                         (list :marker (getf block :marker)
                               :indent (getf block :indent)
                               :ordered nil)
                         (when (markdown-block-id block)
                           (list :block-id (markdown-block-id block)))))))
    (:numbered
     (list (eikonal.document:make-block
            :list-item
            (markdown-run-nodes (getf block :runs))
            :attributes (append
                         (list :marker (getf block :marker)
                               :indent (getf block :indent)
                               :ordered t)
                         (when (markdown-block-id block)
                           (list :block-id (markdown-block-id block)))))))
    (:quote
     ;; 引用是块，不是字面 `> ` 文本：块级消费者据此画左侧强调条/缩进。
     ;; 以前聊天把源码 marker 直接画出来（2026-11-16 GUI 审查 §3.1）。
     (markdown-line-nodes
      (list (eikonal.document:make-block
             :quote (markdown-run-nodes (getf block :runs))))))
    (t
     (markdown-line-nodes (markdown-run-nodes (getf block :runs))))))


;;; ---------------------------------------------------------------------------
;;; Markdown document codec
;;; ---------------------------------------------------------------------------

(defun make-markdown-document-from-blocks (blocks)
  "BLOCKS 的渲染投影：块 → 摊平节点。

拆分出来是为了让一次解析同时喂 blocks 与 document（IN1.2 的派生缓存）；调用方
已有 blocks 时不必再解析一遍。"
  (let ((nodes (loop for block in blocks
                     append (markdown-block-nodes block))))
    ;; UD3.3：渲染投影只是临时的通用 simple-document，不定义 Markdown 专属
    ;; 文档类；内容真相仍是 eikonal.eikon:eikon-document 树。
    (make-instance 'eikonal.document:simple-document
                   :nodes (coerce nodes 'vector))))

(defun make-markdown-document (text)
  "TEXT 的渲染投影：块 → 摊平节点。"
  (make-markdown-document-from-blocks (markdown-blocks text)))
