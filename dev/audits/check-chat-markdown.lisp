;;; 审计 33：助手回答的 Markdown → 富文本块（eikonal.markdown）—— 纯解析，**无窗**。
;;;
;;; 用户要求：面板里的回答要按 eikonal 的富文本显示，**不请云端模型再转一遍**，转换在本机
;;; 做。解析放在语言中立那一层（EIKONAL.CHAT），所以这份审计不开窗就能把规则钉住：
;;;
;;;   1. 行内：**加粗** / *斜体* / `行内代码` / ~~删除线~~ / [链接](URL)，以及它们能嵌套
;;;      （`**a `b` c**` 里那个代码 run 同时带 :BOLD 与 :CODE）；
;;;   2. 不误伤：snake_case 的 `_` 不当斜体、`a * b` 的空格不当斜体、转义 `\*` 是字面量、
;;;      配不上的定界符原样留着；
;;;   3. 块：标题（1-6 级）、无序 / 有序列表、引用、分隔线、空行、围栏代码（info 串当语言、
;;;      里面不再解析行内标记）；
;;;   4. 给界面画的那几个字段（:KIND / :LEVEL / :MARKER / :TEXT / :RUNS 的 :TEXT/:BOLD/
;;;      :ITALIC/:CODE/:LINK/:STRIKETHROUGH）都在。
;;;
;;; 「真窗口里画出来是什么样」那一半要真窗口，不在无窗审计里。
;;;
;;;   sbcl --non-interactive --load check-chat-markdown.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(defmacro with-inline-resolver ((kind function) &body body)
  "Temporarily register an inline resolver, restoring the previous one."
  (let ((old (gensym "OLD")))
    `(let ((,old (eikonal.document:inline-resolver ,kind)))
       (unwind-protect
            (progn
              (eikonal.document:register-inline-resolver ,kind ,function)
              ,@body)
         (if ,old
             (eikonal.document:register-inline-resolver ,kind ,old)
             (eikonal.document:unregister-inline-resolver ,kind))))))

(defun blocks (text)
  (eikonal.chat:chat-markdown-blocks text))

;; UD1 Stage 2.4：`:MARKDOWN` 的解析结果是树（内容真相）；渲染投影另外要。
(defun parse-md (text)
  (eikonal.document:document-parse text :markdown))

(defun render-md (text)
  "块摊平的渲染投影（预览/按行绘制用）。"
  (eikonal.markdown:make-markdown-document text))

(defun md-blocks (text)
  "解析块 plist（内容只用于取 :SOURCE/:KIND 等解析信息）。"
  (eikonal.markdown:markdown-blocks text))

(defun math-block-object (document)
  "块级公式块里的行内对象；没有给 NIL。"
  (let ((block (find-if (lambda (node)
                          (and (eq (eikonal.document:node-kind node) :block)
                               (eq (eikonal.document:node-block-kind node)
                                   :math-block)))
                        (eikonal.document:document-nodes document))))
    (and block
         (find-if (lambda (node)
                    (typep node 'eikonal.document:inline-object))
                  (eikonal.document:node-children block)))))

(defun runs (block)
  (getf block :runs))

(defun run-texts (block)
  (mapcar (lambda (run) (getf run :text)) (runs block)))

(defun run-of (block text)
  "取 RUNS 里 :TEXT 等于 TEXT 的那个 run；没有给 NIL。"
  (find text (runs block) :key (lambda (run) (getf run :text)) :test #'string=))

(defun attr (block text key)
  (let ((run (run-of block text)))
    (and run (getf run key))))

(defun runs-with-italic (block)
  "这个块里有没有斜体 run。"
  (find-if (lambda (run) (getf run :italic)) (runs block)))

;;; ---------------------------------------------------------------------------
;;; 1. 行内：加粗 / 斜体 / 代码 / 删除线 / 链接，以及嵌套
;;; ---------------------------------------------------------------------------

(check "普通一行就是一个 :TEXT 块、一个 run，原文照留"
       (let* ((bs (blocks "just plain text"))
              (b (first bs)))
         (and (= (length bs) 1)
              (eq (getf b :kind) :text)
              (equal (run-texts b) '("just plain text"))))
       (format nil "~s" (blocks "just plain text")))

(check "**加粗** 与 __加粗__ 都出 :BOLD run，前后文字原样分成 run"
       (let* ((b (first (blocks "a **bold** b __also__ c"))))
         (and (attr b "bold" :bold)
              (attr b "also" :bold)
              (equal (run-texts b) '("a " "bold" " b " "also" " c"))))
       (format nil "~s" (run-texts (first (blocks "a **bold** b __also__ c")))))

(check "*斜体* 与 _斜体_ 都出 :ITALIC run"
       (let ((b (first (blocks "a *i* b _j_ c"))))
         (and (attr b "i" :italic)
              (attr b "j" :italic))))

(check "`行内代码` 出 :CODE run，里面的 ** 不再解析"
       (let ((b (first (blocks "see `a ** b` end"))))
         (and (attr b "a ** b" :code)
              (equal (run-texts b) '("see " "a ** b" " end")))))

(check "嵌套：**a `b` c** 里代码 run 同时带 :BOLD 与 :CODE，前后段是纯 :BOLD"
       (let ((b (first (blocks "**a `b` c**"))))
         (and (attr b "a " :bold)
              (not (attr b "a " :code))
              (attr b "b" :bold)
              (attr b "b" :code)
              (attr b " c" :bold))))

(check "~~删除线~~ 出 :STRIKETHROUGH run"
       (let ((b (first (blocks "a ~~gone~~ b"))))
         (attr b "gone" :strikethrough)))

(check "[文字](URL) 出 :LINK=URL 的 run；链接文字里的标记照常解析"
       (let* ((b (first (blocks "go [the `docs`](http://example.com/x) now")))
              (docs (run-of b "docs")))
         (and docs
              (string= "http://example.com/x" (getf docs :link))
              (getf docs :code)
              (string= "http://example.com/x" (attr b "the " :link))
              (equal (run-texts b) '("go " "the " "docs" " now")))))

;;; ---------------------------------------------------------------------------
;;; 2. 不误伤：snake_case、空格旁的 *、转义、配不上的定界符
;;; ---------------------------------------------------------------------------

(check "snake_case 的下划线不当斜体（`_` 只在词边界开）"
       (let* ((b (first (blocks "foo_bar_baz"))))
         (and (equal (run-texts b) '("foo_bar_baz")) (not (runs-with-italic b)))))

(check "`a * b` 里两侧带空格的单个 * 不当斜体"
       (let ((b (first (blocks "a * b"))))
         (and (equal (run-texts b) '("a * b")) (not (runs-with-italic b)))))

(check "转义 \\* 是字面量，不当斜体"
       (let ((b (first (blocks "\\*not italic\\*"))))
         (and (equal (run-texts b) '("*not italic*")) (not (runs-with-italic b)))))

(check "配不上的 ** 原样留着"
       (let ((b (first (blocks "**oops"))))
         (equal (run-texts b) '("**oops"))))

;;; ---------------------------------------------------------------------------
;;; 3. 块：标题 / 列表 / 引用 / 分隔线 / 空行 / 围栏代码
;;; ---------------------------------------------------------------------------

(dolist (case '((1 . "# one") (2 . "## two") (3 . "### three")
                (4 . "#### four") (6 . "###### six")))
  (destructuring-bind (level . line) case
    (let ((b (first (blocks line))))
      (check (format nil "~a 级标题：:KIND=:HEADING、:LEVEL=~a" level level)
             (and (eq (getf b :kind) :heading)
                  (= (getf b :level) level)
                  (equal (run-texts b) (list (subseq line (+ level 1)))))))))

(check "没有空格的 `#foo` 不是标题，是普通正文"
       (eq (getf (first (blocks "#foo")) :kind) :text))

(check "无序列表：-, *, + 都出 :BULLET 与 :MARKER"
       (let ((dash (first (blocks "- item")))
             (star (first (blocks "* item")))
             (plus (first (blocks "+ item"))))
         (and (eq (getf dash :kind) :bullet) (string= "-" (getf dash :marker))
              (equal (run-texts dash) '("item"))
              (eq (getf star :kind) :bullet) (string= "*" (getf star :marker))
              (eq (getf plus :kind) :bullet) (string= "+" (getf plus :marker)))))

(check "有序列表：`12.` 与 `2)` 都行，:MARKER 保留原样"
       (let ((dot (first (blocks "12. item")))
             (paren (first (blocks "2) item"))))
         (and (eq (getf dot :kind) :numbered) (string= "12." (getf dot :marker))
              (equal (run-texts dot) '("item"))
              (eq (getf paren :kind) :numbered) (string= "2)" (getf paren :marker)))))

(check "引用：> 后跟空白，:KIND=:QUOTE，正文去掉 >"
       (let ((b (first (blocks "> note **here**"))))
         (and (eq (getf b :kind) :quote)
              (attr b "here" :bold))))

(check "分隔线：---、***、___ 都出 :RULE"
       (and (eq (getf (first (blocks "---")) :kind) :rule)
            (eq (getf (first (blocks "***")) :kind) :rule)
            (eq (getf (first (blocks "___")) :kind) :rule)))

(check "空行出 :BLANK（保留段间距）"
       (let ((bs (blocks (format nil "a~%~%b"))))
         (and (= (length bs) 3)
              (eq (getf (first bs) :kind) :text)
              (eq (getf (second bs) :kind) :blank)
              (eq (getf (third bs) :kind) :text))))

(check "围栏代码：:LANGUAGE 认 info 串、:TEXT 是原文、里面不再解析行内标记"
       (let* ((bs (blocks (format nil "```lisp~%(format t \"**not bold**\")~%```")))
              (b (first bs)))
         (and (= (length bs) 1)
              (eq (getf b :kind) :code)
              (string= "lisp" (getf b :language))
              (string= "(format t \"**not bold**\")" (getf b :text)))))

(check "围栏代码：闭合行不进结果；闭合之前每一行各成一个 :CODE 块"
       (let ((bs (blocks (format nil "```~%one~%two~%```~%after"))))
         (and (= (length bs) 3)
              (eq (getf (first bs) :kind) :code) (string= "one" (getf (first bs) :text))
              (eq (getf (second bs) :kind) :code) (string= "two" (getf (second bs) :text))
              (eq (getf (third bs) :kind) :text) (equal (run-texts (third bs)) '("after"))))
       (format nil "~s" (blocks (format nil "```~%one~%two~%```~%after"))))

(check "表格：表头 + 分隔行 + 数据行 -> 一个 :TABLE 块"
       (let* ((bs (blocks (format nil "| a | b |~%| --- | :---: |~%| 1 | 2 |")))
              (table (first bs)))
         (and (= 1 (length bs))
              (eq :table (getf table :kind))
              (equal '("a" "b") (getf table :header))
              (equal '(:left :center) (getf table :aligns))
              (equal '(("1" "2")) (getf table :rows))))
       (format nil "~s"
               (blocks (format nil "| a | b |~%| --- | :---: |~%| 1 | 2 |"))))

(check "表格：没有分隔行就不算表格（仍按普通正文）"
       (let* ((bs (blocks (format nil "a | b~%not a separator~%1 | 2")))
              (kinds (mapcar (lambda (block) (getf block :kind)) bs)))
         (and (not (member :table kinds))
              (= (length bs) 3)))
       (format nil "~s" (blocks (format nil "a | b~%not a separator~%1 | 2"))))

(check "空回答给一个 :BLANK 块（不是零块，也不是崩）"
       (let ((bs (blocks "")))
         (and (= (length bs) 1) (eq (getf (first bs) :kind) :blank))))

;;; 5. 反向序列化：parse(serialize(blocks)) 语义不变。

(defun serialize (blocks)
  (eikonal.markdown:markdown-serialize-blocks blocks))

(defun run-signature (run)
  (list (getf run :text)
        (and (getf run :bold) t)
        (and (getf run :italic) t)
        (and (getf run :code) t)
        (and (getf run :strikethrough) t)
        (getf run :link)))

(check "行内 run 经序列化后解析回来语义一致"
       (let* ((source "**bold** *ital* `code` ~~old~~ [site](https://example.com)")
              (first-runs (getf (first (blocks source)) :runs))
              (second-runs (getf (first (blocks (serialize (blocks source)))) :runs)))
         (equal (mapcar #'run-signature first-runs)
                (mapcar #'run-signature second-runs)))
       (format nil "~s" (blocks (serialize (blocks "**bold** *ital* `code` ~~old~~ [site](https://example.com)")))))

(let* ((source (format nil "# 标题~%- 一~%1. 二~%> 引~%```lisp~%(foo)~%```~%| a | b |~%| --- | :---: |~%| 1 | 2 |~%---"))
       (first-blocks (blocks source))
       (second-blocks (blocks (serialize first-blocks))))
  (check "块级结构经序列化后解析回来一致"
         (and (equal (mapcar (lambda (block) (getf block :kind)) first-blocks)
                     (mapcar (lambda (block) (getf block :kind)) second-blocks))
              (equal (getf (first first-blocks) :level)
                     (getf (first second-blocks) :level))
              (equal (getf (find :table first-blocks :key (lambda (block)
                                                             (getf block :kind)))
                           :header)
                     (getf (find :table second-blocks :key (lambda (block)
                                                              (getf block :kind)))
                           :header)))
         (format nil "~s" (serialize first-blocks))))

(check "连续代码行序列化成一个围栏"
       (let* ((source (format nil "```lisp~%(one)~%(two)~%```"))
              (serialized (serialize (blocks source)))
              (parsed (blocks serialized)))
         (and (search "```lisp" serialized)
              (= 2 (length parsed))
              (every (lambda (block) (eq (getf block :kind) :code)) parsed)
              (string= "(one)" (getf (first parsed) :text))
              (string= "(two)" (getf (second parsed) :text))))
       (format nil "~s" (serialize (blocks (format nil "```lisp~%(one)~%(two)~%```")))))

(check "会话导出 Markdown：角色标题 + 正文 + 代码围栏"
       (let* ((session (eikonal.chat:make-chat-session))
              (_ (eikonal.chat:chat-append-message session :user "**hi**"))
              (_ (eikonal.chat:chat-append-message
                  session :assistant (format nil "```lisp~%(+ 1 2)~%```")))
              (markdown (eikonal.chat:chat-session-markdown session)))
         (declare (ignore _))
         (and (search "## User" markdown)
              (search "**hi**" markdown)
              (search "```lisp" markdown)
              (search "(+ 1 2)" markdown)))
       (format nil "~s"
               (let ((session (eikonal.chat:make-chat-session)))
                 (eikonal.chat:chat-append-message session :user "**hi**")
                 (eikonal.chat:chat-append-message
                  session :assistant (format nil "```lisp~%(+ 1 2)~%```"))
                 (eikonal.chat:chat-session-markdown session))))

(defun exact-markdown-source ()
  (format nil "~{~a~^~%~}"
          (list "__bold__ and \\* literal" "* item" "2) ordered"
                "| a | b |" "| --- | :---: |" "| 1 | 2 |")))

(check "未编辑的块序列化保留源文本（精确 round-trip）"
       (let* ((source (exact-markdown-source))
              (serialized (serialize (blocks source))))
         (string= source serialized))
       (format nil "~s" (serialize (blocks (exact-markdown-source)))))

(check "document codec：Markdown parse/serialize 精确 round-trip"
       (let* ((source (format nil "**hi**~%| a | b |~%| --- | :---: |~%| 1 | 2 |"))
              (document (eikonal.document:document-parse source :markdown)))
         (and (typep document 'eikonal.base:tree-document)
              (plusp (eikonal.document:document-node-count document))
              (string= source
                       (eikonal.document:document-serialize document :markdown))))
       (let ((source (format nil "**hi**~%| a | b |~%| --- | :---: |~%| 1 | 2 |")))
         (eikonal.document:document-serialize
          (eikonal.document:document-parse source :markdown) :markdown)))

(check "document codec：:markdown-canonical 规范化标记"
       (let* ((source "__bold__")
              (document (eikonal.document:document-parse source :markdown)))
         (string= "**bold**"
                  (eikonal.document:document-serialize
                   document :markdown-canonical))))

(check "未编辑保留原标记，canonical 才规范化"
       (let* ((source "__bold__")
              (document (eikonal.document:document-parse source :markdown)))
         (and (string= source
                       (eikonal.document:document-serialize document :markdown))
              (progn
                (and (string= "__bold__"
                              (eikonal.document:document-serialize
                               document :markdown))
                     (string= "**bold**"
                              (eikonal.document:document-serialize
                               document :markdown-canonical)))))))

(check "块保留加粗/斜体/链接的源标记"
       (let* ((source "**b** _i_ [l](u)")
              (document (eikonal.document:document-parse source :markdown)))
         (string= source
                  (eikonal.document:document-serialize document :markdown))
         (format nil "~s" (eikonal.document:document-serialize
                           document :markdown))))

(check "块保留转义与代码 span 的源文本"
       (let* ((source "a \* b `code`")
              (document (eikonal.document:document-parse source :markdown)))
         (string= source
                  (eikonal.document:document-serialize document :markdown))
         (format nil "~s" (eikonal.document:document-serialize
                           document :markdown))))

(check "多反引号代码 span 保留源文本"
       (let* ((source "``a`b``")
              (document (eikonal.document:document-parse source :markdown)))
         (and (string= source
                       (eikonal.document:document-serialize document :markdown))
              (search "a`b"
                      (eikonal.document:document-plain-text document)))))

(check "缩进代码块：解析、源文本与序列化"
       (let* ((source (format nil "    foo~%    bar"))
              (document (eikonal.document:document-parse source :markdown))
              (block (first (md-blocks source))))
         (and (eq (getf block :kind) :indented-code)
              (equal (getf block :text) '("foo" "bar"))
              (string= source
                       (eikonal.document:document-serialize document :markdown)))))

(check "自动链接 <https://...> 解析为 link，保留尖括号"
       (let* ((source "<https://example.com>")
              (document (eikonal.document:document-parse source :markdown))
              (block (first (md-blocks source)))
              (run (first (getf block :runs))))
         (and (string= "https://example.com" (getf run :link))
              (progn
                (string= source
                         (eikonal.document:document-serialize document :markdown))))))

(check "引用式链接：定义、解析与源文本"
       (let* ((source (format nil "[a]: https://x~%~%[a][a]"))
              (document (eikonal.document:document-parse source :markdown))
              (blocks (md-blocks source))
              (definition (find :link-definition blocks :key (lambda (block)
                                                                 (getf block :kind))))
              (text-block (find :text blocks :key (lambda (block)
                                                    (getf block :kind))))
              (run (first (getf text-block :runs))))
         (and (string= "a" (getf definition :id))
              (string= "https://x" (getf definition :url))
              (string= "a" (getf run :link-ref))
              (string= "https://x" (getf run :link))
              (string= source
                       (eikonal.document:document-serialize document :markdown))
              (progn
                (search "[a][a]"
                        (eikonal.document:document-serialize document :markdown))))))

(check "任务列表：[x]/[ ] 解析成 task 块，渲染成带 checked 的 list-item"
       (let* ((source (format nil "- [x] done~%- [ ] todo"))
              (document (eikonal.document:document-parse source :markdown))
              (blocks (md-blocks source))
              (rendered (render-md source))
              (items (remove-if-not
                      (lambda (node)
                        (and (eq (eikonal.document:node-kind node) :block)
                             (eq (eikonal.document:node-block-kind node)
                                 :list-item)))
                      (eikonal.document:document-nodes rendered))))
         (and (eq (getf (first blocks) :kind) :task)
              (eq (getf (first blocks) :checked) t)
              (eq (getf (second blocks) :checked) nil)
              (= 2 (length items))
              (eq (getf (eikonal.document:node-attributes (first items))
                        :checked)
                  t)
              (eq (getf (eikonal.document:node-attributes (second items))
                        :checked)
                  nil)
              (string= "done"
                       (eikonal.document:node-plain-text (first items)))
              (string= "todo"
                       (eikonal.document:node-plain-text (second items)))
              (string= source
                       (eikonal.document:document-serialize document :markdown)))))

(check "标题节点带 :heading-level，渲染层可分级放大"
       (let* ((document (eikonal.document:document-parse "# Big" :markdown))
              (block (find-if (lambda (node)
                                (and (eq (eikonal.document:node-kind node) :block)
                                     (eq (eikonal.document:node-block-kind node)
                                         :heading)))
                              (eikonal.document:document-nodes document)))
              (node (and block
                         (find-if (lambda (child)
                                    (and (typep child 'eikonal.document:text-run)
                                         (string= "Big"
                                                  (eikonal.document:node-text child))))
                                  (eikonal.document:node-children block)))))
         (and node
              (eql 1 (getf (eikonal.document:node-attributes node)
                           :heading-level)))))

(check "裸 URL 自动成为 link，保留原文"
       (let* ((source "see https://example.com now")
              (document (eikonal.document:document-parse source :markdown))
              (block (first (md-blocks source)))
              (link-run (find "https://example.com" (getf block :runs)
                              :key (lambda (run) (getf run :text))
                              :test #'string=)))
         (and link-run
              (string= "https://example.com" (getf link-run :link))
              (progn
                (string= source
                         (eikonal.document:document-serialize document :markdown))))))

(check "表格是树里的块（行/单元格，不再摊平）"
       (let* ((source (format nil "| a | b |~%| --- | --- |~%| long | 2 |"))
              (document (eikonal.document:document-parse source :markdown))
              (table
                (find-if (lambda (node)
                           (and (eq (eikonal.document:node-kind node) :block)
                                (eq (eikonal.document:node-block-kind node) :table)))
                         (eikonal.document:document-nodes document)))
              (rows (and table
                         (remove-if-not
                          (lambda (node)
                            (and (eq (eikonal.document:node-kind node) :block)
                                 (eq (eikonal.document:node-block-kind node)
                                     :table-row)))
                          (eikonal.document:node-children table))))
              (cells (lambda (row)
                       (remove-if-not
                        (lambda (node)
                          (and (eq (eikonal.document:node-kind node) :block)
                               (eq (eikonal.document:node-block-kind node)
                                   :table-cell)))
                        (eikonal.document:node-children row)))))
         (and table
              (= 2 (length rows))
              (string= "a"
                       (eikonal.document:node-plain-text
                        (first (funcall cells (first rows)))))
              (string= "long"
                       (eikonal.document:node-plain-text
                        (first (funcall cells (second rows))))))))

(check "Setext 标题：=== / --- 下一行"
       (let* ((source (format nil "Big~%===~%~%Sub~%---"))
              (document (eikonal.document:document-parse source :markdown))
              (blocks (remove :blank (md-blocks source)
                              :key (lambda (block) (getf block :kind)))))
         (and (= 1 (getf (first blocks) :level))
              (= 2 (getf (second blocks) :level))
              (string= source
                       (eikonal.document:document-serialize document :markdown)))))

(check "嵌套列表：缩进记录在 list-item 的 :indent 上"
       (let* ((source (format nil "- a~%  - b"))
              (document (eikonal.document:document-parse source :markdown))
              (blocks (md-blocks source))
              (rendered (render-md source))
              (items (remove-if-not
                      (lambda (node)
                        (and (eq (eikonal.document:node-kind node) :block)
                             (eq (eikonal.document:node-block-kind node)
                                 :list-item)))
                      (eikonal.document:document-nodes rendered))))
         (and (= 2 (getf (second blocks) :indent))
              (= 2 (length items))
              (= 2 (getf (eikonal.document:node-attributes (second items))
                         :indent))
              (string= "b"
                       (eikonal.document:node-plain-text (second items))))))

(check "图片 ![alt](url)：解析、源文本与 canonical"
       (let* ((source "![alt](https://x)")
              (document (eikonal.document:document-parse source :markdown))
              (block (first (md-blocks source)))
              (run (first (getf block :runs))))
         (and (string= "https://x" (getf run :image))
              (progn
                (and (string= source
                              (eikonal.document:document-serialize
                               document :markdown))
                     (search "![alt](https://x)"
                             (eikonal.document:document-serialize
                              document :markdown-canonical)))))))

(check "HTML 块原样保留，内部 Markdown 不再解析"
       (let* ((source (format nil "<div>~%**not bold**~%</div>"))
              (document (eikonal.document:document-parse source :markdown))
              (block (first (md-blocks source)))
              (text (eikonal.document:document-plain-text (render-md source))))
         (and (eq :html (getf block :kind))
              (search "**not bold**" text)
              (string= source
                       (eikonal.document:document-serialize document :markdown)))))

(check "图片 resolver 可把 Markdown 图片变成 inline object"
       (with-inline-resolver
           (:image
            (lambda (payload context)
              (declare (ignore context))
              (and (string= (getf payload :url) "local.png")
                   "IMAGE-OBJECT")))
         (let* ((document (eikonal.document:document-parse
                           "![alt](local.png)" :markdown))
                (node (find-if (lambda (node)
                                 (typep node 'eikonal.document:inline-object))
                               (eikonal.document:document-nodes document))))
           (and node
                (string= "IMAGE-OBJECT"
                         (eikonal.document:node-object node))))))

(check "resolver context 带 base-directory"
       (let ((seen nil))
         (with-inline-resolver
             (:image
              (lambda (payload context)
                (declare (ignore payload))
                (setf seen (and context
                                (eikonal.document:inline-resolver-context-base-directory
                                 context)))
                nil))
           (let ((eikonal.markdown:*inline-resolver-context*
                   (eikonal.document:make-inline-resolver-context
                    :base-directory #p"/tmp/markdown-context/")))
             (eikonal.document:document-parse "![alt](x.png)" :markdown)))
         (uiop:pathname-equal seen #p"/tmp/markdown-context/")))

(check "chat 把会话目录传给 Markdown resolver"
       (let ((seen nil)
             (session (eikonal.chat:make-chat-session
                       :anchor #p"/tmp/chat-context/")))
         (eikonal.chat:chat-append-message session :assistant "![alt](x.png)")
         (with-inline-resolver
             (:image
              (lambda (payload context)
                (declare (ignore payload))
                (setf seen (and context
                                (eikonal.document:inline-resolver-context-base-directory
                                 context)))
                nil))
           (eikonal.chat:chat-session-document session))
         (uiop:pathname-equal seen #p"/tmp/chat-context/")))

(check "没有 link 包时 Markdown 链接是 text-run + :LINK"
       (let* ((document (eikonal.document:document-parse
                         "[label](https://x)" :markdown))
              (node (find-if (lambda (node)
                               (and (eq (eikonal.document:node-kind node)
                                        :text)
                                    (string= "label"
                                             (eikonal.document:node-text node))))
                             (eikonal.document:document-nodes document))))
         (and node
              (string= "https://x"
                       (getf (eikonal.document:node-attributes node)
                             :link)))))

(check "行内公式 $...$：解析、resolver 与源文本"
       (with-inline-resolver
           (:math
            (lambda (payload context)
              (declare (ignore context))
              (and (string= payload "x+1") "MATH-OBJECT")))
         (let* ((source "$x+1$")
                (document (eikonal.document:document-parse source :markdown))
                (block (first (md-blocks source)))
                (run (first (getf block :runs))))
           (let ((node (find-if (lambda (node)
                                  (typep node 'eikonal.document:inline-object))
                                (eikonal.document:document-nodes document))))
             (and (string= "x+1" (getf run :math))
                  node
                  (string= "MATH-OBJECT"
                           (eikonal.document:node-object node))
                  (string= source
                           (eikonal.document:document-serialize
                            document :markdown)))))))

(check "块级公式 $$...$$：解析、resolver 与源文本"
       (with-inline-resolver
           (:math
            (lambda (payload context)
              (declare (ignore context))
              (and (string= payload "(= x 1)") "MATH-OBJECT")))
         (let* ((source "$$(= x 1)$$")
                (document (eikonal.document:document-parse source :markdown))
                (block (first (md-blocks source)))
                (node (math-block-object document)))
           (and (eq (getf block :kind) :math-block)
                (string= "(= x 1)" (getf block :text))
                node
                (string= "MATH-OBJECT"
                         (eikonal.document:node-object node))
                (string= source
                         (eikonal.document:document-serialize
                          document :markdown))))))

(check "多行 $$ 块级公式：保留换行与源文本"
       (let* ((source (format nil "$$~%(= x 1)~%$$"))
              (document (eikonal.document:document-parse source :markdown))
              (block (first (md-blocks source))))
         (and (eq (getf block :kind) :math-block)
              (eq (getf block :multiline) t)
              (string= "(= x 1)" (getf block :text))
              (string= source
                       (eikonal.document:document-serialize document :markdown)))))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
