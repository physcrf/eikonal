;;; 审计：词边界（WB1）——C-左/右、C-S-左/右、M-@、M-d/M-BS 共用一套边界。
;;;
;;; 回答三个问题：
;;;   1. 默认 provider（无词典）对同一段文本给出什么边界：中文不再整句跳、
;;;      英文/代码不回归、标点/grapheme/emoji 不拆半个字符；
;;;   2. document 适配器与纯文本边界逐项相同（C-左/右 与 M-d/M-BS 的 range 同源）；
;;;   3. 命令表接线：编辑区、聊天输入框、聊天转录、帮助、包列表都解析到同一个命令。
;;;
;;; 行为矩阵见 documentation/archive/2026-11-WB1-word-boundary.md §5。
;;;
;;;   sbcl --non-interactive --load check-word-motion.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun make-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) text)
    buffer))

(defun word-offset (text offset direction)
  (eikonal.editor.base::document-surface-word-offset text offset direction))

(defun boundary-sequence (text direction)
  "从 0（:forward）或末尾（:backward）出发的边界偏移序列。"
  (let ((limit (length text))
        (offset (if (eq direction :forward) 0 (length text)))
        (result '()))
    (loop repeat (1+ limit)
          do (let ((next (word-offset text offset direction)))
               (when (= next offset) (return))
               (push next result)
               (setf offset next)
               (when (or (and (eq direction :forward) (>= offset limit))
                         (and (eq direction :backward) (<= offset 0)))
                 (return))))
    (nreverse result)))

(defun check-sequence (name text direction expected)
  (let ((actual (boundary-sequence text direction)))
    (check name (equal actual expected)
           (format nil "得到 ~s，期望 ~s" actual expected))))

;;; ---------------------------------------------------------------------------
;;; 1. 默认 provider：文本层面的边界
;;; ---------------------------------------------------------------------------

;; 中文：每字一个单元，中文标点是边界；不再「到逗号/整句」才停。
(let ((text "今天天气很好，我们出去走走。"))
  (check-sequence "中文 C-右 按字停、标点是边界" text :forward
                  '(1 2 3 4 5 6 8 9 10 11 12 13 14))
  (check-sequence "中文 C-左 与 C-右 对称" text :backward
                  '(12 11 10 9 8 7 5 4 3 2 1 0))
  (check "中文不再整句跳（第一步只走一个字）"
         (eql (word-offset text 0 :forward) 1)
         (format nil "得到 ~s" (word-offset text 0 :forward))))

;; 英文：与旧 ALPHANUMERICP 行为一致（run 是一个词）。
(let ((text "hello world"))
  (check-sequence "英文 C-右 不变" text :forward '(5 11))
  (check-sequence "英文 C-左 不变" text :backward '(6 0)))

;; 中英混合。
(let ((text "用 eikonal 编辑中文"))
  (check-sequence "中英混合 C-右" text :forward '(1 9 11 12 13 14))
  (check-sequence "中英混合 C-左" text :backward '(13 12 11 10 2 0)))

;; 标点：英文标点仍是分隔。
(let ((text "hello, world!"))
  (check-sequence "英文标点 C-右" text :forward '(5 12 13))
  (check-sequence "英文标点 C-左" text :backward '(7 0)))

;; 代码：连字符是边界，camelCase 仍是一个词（与旧行为一致）。
(let ((text "foo-bar"))
  (check-sequence "连字符分隔" text :forward '(3 7))
  (check-sequence "连字符逐个回退" text :backward '(4 0)))
(let ((text "fooBar"))
  (check-sequence "camelCase 整段一个词" text :forward '(6))
  (check-sequence "camelCase 整段回退" text :backward '(0)))

;; 组合字符：e + U+0301 是一个 grapheme，不能被拆成两个边界。
(let ((text (concatenate 'string "caf" (string #\e) (string (code-char #x0301)))))
  (check-sequence "组合字符整簇一个词" text :forward (list (length text)))
  (check "组合字符中间没有边界"
         (not (member 4 (boundary-sequence text :forward))))
  (check-sequence "组合字符整簇回退" text :backward '(0)))

;; emoji：整簇跳过，不落在 ZWJ 序列中间。
(let ((text (concatenate 'string "hi " (string (code-char #x1F600)) " ok")))
  (check-sequence "emoji 整簇跳过" text :forward '(2 7))
  (check-sequence "emoji 整簇回退" text :backward '(5 0)))
(let ((text (concatenate 'string "a"
                         (string (code-char #x1F468)) (string (code-char #x200D))
                         (string (code-char #x1F469)) (string (code-char #x200D))
                         (string (code-char #x1F467)) "b")))
  (let ((boundaries (boundary-sequence text :forward)))
    (check "ZWJ 家庭 emoji 整簇一个单元" (equal boundaries '(1 7))
           (format nil "得到 ~s" boundaries))))

;; 边界：空文本 / 只有空白 / 文本头尾。
(check "空文本 C-右 给 0" (eql (word-offset "" 0 :forward) 0))
(check "空文本 C-左 给 0" (eql (word-offset "" 0 :backward) 0))
(check "纯空白 C-右 到末尾" (eql (word-offset "   " 0 :forward) 3))
(check "纯空白 C-左 到开头" (eql (word-offset "   " 3 :backward) 0))
(check "末尾 C-右 不动" (eql (word-offset "abc" 3 :forward) 3))
(check "开头 C-左 不动" (eql (word-offset "abc" 0 :backward) 0))

;; 换行是分隔（document 的 line-break 纯文本就是 #\Newline）。
(check-sequence "换行是分隔" (format nil "ab~%cd") :forward '(2 5))

;;; ---------------------------------------------------------------------------
;;; 2. 协议：context + 默认 provider，纯函数
;;; ---------------------------------------------------------------------------

(let* ((text "今天 weather")
       (context (eikonal.editor.base::make-motion-context
                 :text text :offset 0 :kind :prose))
       (first (eikonal.editor.base::next-word-boundary context :forward))
       (second (eikonal.editor.base::next-word-boundary context :forward)))
  (check "NEXT-WORD-BOUNDARY 返回偏移" (eql first 1)
         (format nil "得到 ~s" first))
  (check "NEXT-WORD-BOUNDARY 是纯函数（同输入同偏移）" (eql first second))
  (check "边界函数不移动光标/不改 context"
         (and (eql (eikonal.editor.base::motion-context-offset context) 0)
              (eql (eikonal.editor.base::motion-context-offset context)
                   (eikonal.editor.base::motion-context-offset context)))))

;;; ---------------------------------------------------------------------------
;;; 3. document 适配器：C-左/右 与 M-d/M-BS 的 range 同源
;;; ---------------------------------------------------------------------------

(let* ((text (format nil "今天 weather 好"))
       (buffer (make-buffer text))
       (session (eikonal.base:make-buffer-document-session buffer))
       (document (eikonal.base:session-document session))
       (caret (eikonal.document:make-document-position 0 0))
       (range (eikonal.editor.base::document-word-range document caret :forward)))
  (check "document 适配器给出一段 range" (not (null range)))
  (when range
    (let ((start (eikonal.document:document-range-start range))
          (end (eikonal.document:document-range-end range)))
      (check "document range 起点是光标"
             (eql (eikonal.editor.base::document-surface-flat-position document start) 0))
      (check "document range 终点等于纯文本边界"
             (eql (eikonal.editor.base::document-surface-flat-position document end)
                  (word-offset text 0 :forward))
             (format nil "得到 ~s，期望 ~s"
                     (eikonal.editor.base::document-surface-flat-position document end)
                     (word-offset text 0 :forward))))))

;; 光标在文本中间时，range 的两端都落在边界上。
(let* ((text "今天天气很好，我们出去走走。")
       (buffer (make-buffer text))
       (session (eikonal.base:make-buffer-document-session buffer))
       (document (eikonal.base:session-document session))
       (caret (eikonal.editor.base::document-surface-position-from-flat document 7))
       (forward (eikonal.editor.base::document-word-range document caret :forward))
       (backward (eikonal.editor.base::document-word-range document caret :backward)))
  (check "中文 range M-d 到下一个边界"
         (eql (eikonal.editor.base::document-surface-flat-position
               document (eikonal.document:document-range-end forward))
              8))
  (check "中文 range M-BS 到上一个边界"
         (eql (eikonal.editor.base::document-surface-flat-position
               document (eikonal.document:document-range-start backward))
              5)))

;;; ---------------------------------------------------------------------------
;;; 3b. kind provider（WB1 Stage 3）：代码 / 路径 / 单元格
;;; ---------------------------------------------------------------------------

(let ((context (eikonal.editor.base::make-motion-context
                :text "foo-bar" :offset 0 :kind :code)))
  (check "代码：整个标识符一个词"
         (eql 7 (eikonal.editor.base::next-word-boundary context :forward))
         (format nil "得到 ~s" (eikonal.editor.base::next-word-boundary context :forward)))
  (check "代码：回退跨过整个标识符"
         (eql 0 (eikonal.editor.base::next-word-boundary
                 (eikonal.editor.base::make-motion-context
                  :text "foo-bar" :offset 7 :kind :code)
                 :backward))))
(check "代码：空格仍是边界"
       (eql 3 (eikonal.editor.base::word-boundary-offset
               "foo bar" 0 :forward :kind :code)))
(check "代码：下划线与 $ 算标识符"
       (eql 8 (eikonal.editor.base::word-boundary-offset
               "foo_$bar" 0 :forward :kind :code)))
;; 同一段文本在 :prose 下仍是「连字符分隔」——kind 只影响 code/path。
(check "同一文本散文口径不变"
       (eql 3 (eikonal.editor.base::word-boundary-offset
               "foo-bar" 0 :forward :kind :prose)))

(let ((text "/usr/local/bin"))
  (check "路径：按段跳到 4"
         (eql 4 (eikonal.editor.base::word-boundary-offset
                 text 0 :forward :kind :path)))
  (check "路径：段边界序列"
         (equal '(4 10 14)
                (let ((result '()) (offset 0))
                  (loop repeat 10
                        for next = (eikonal.editor.base::word-boundary-offset
                                    text offset :forward :kind :path)
                        while (> next offset)
                        do (push next result) (setf offset next))
                  (nreverse result))))
  (check "路径：回退跨段"
         (eql 5 (eikonal.editor.base::word-boundary-offset
                 text 10 :backward :kind :path))))

;; kind 的来源：节点类型兜底 + mode 意见优先。
(let* ((document (make-instance
                  'eikonal.document:simple-document
                  :nodes (vector
                          (eikonal.document:make-block
                           :code
                           (list (eikonal.document:make-text-run "foo-bar")))
                          (eikonal.document:make-block
                           :table
                           (list (eikonal.document:make-text-run "cell")))
                          (eikonal.document:make-text-run "plain"))))
       (code-caret (eikonal.document:make-document-position 0 0))
       (table-caret (eikonal.document:make-document-position 1 0))
       (text-caret (eikonal.document:make-document-position 2 0)))
  (check "节点兜底：代码块是 :code"
         (eq :code (eikonal.editor.base:document-word-boundary-kind
                    nil document code-caret "foo-bar" 0)))
  (check "节点兜底：表格是 :cell"
         (eq :cell (eikonal.editor.base:document-word-boundary-kind
                    nil document table-caret "cell" 0)))
  (check "节点兜底：text-run 是 :prose"
         (eq :prose (eikonal.editor.base:document-word-boundary-kind
                     nil document text-caret "plain" 0))))

(defclass fake-code-mode () ())
(defmethod eikonal.editor.base:mode-word-boundary-kind
    ((mode fake-code-mode) document text offset)
  (declare (ignore mode document text))
  (when (> offset 3) :code))
(let ((document (make-instance 'eikonal.document:simple-document
                               :nodes (vector (eikonal.document:make-text-run
                                               "plain words"))))
      (caret (eikonal.document:make-document-position 0 8)))
  (check "mode 意见优先于节点类型"
         (eq :code (eikonal.editor.base:document-word-boundary-kind
                    (make-instance 'fake-code-mode) document caret "plain words" 8)))
  (check "mode 没意见时回落节点类型"
         (eq :prose (eikonal.editor.base:document-word-boundary-kind
                     (make-instance 'fake-code-mode) document caret "plain words" 1))))

;;; ---------------------------------------------------------------------------
;;; 4. buffer 适配器（纯文本缓冲区，没有 document surface 时）
;;; ---------------------------------------------------------------------------

(defun buffer-at-start (text)
  "内容为 TEXT、point 在开头的缓冲区（INSERT-ITEMS 会把 point 留在末尾）。"
  (let ((buffer (make-buffer text)))
    (eikonal.text.editing:move-cursor-to-line
     (eikonal.text.editing:point buffer) 0 0)
    buffer))

(let ((buffer (buffer-at-start "hello world")))
  (check "buffer 适配器英文第一步" (eql (eikonal.editor.base::%buffer-word-target
                                          buffer :forward) 5)
         (format nil "得到 ~s" (eikonal.editor.base::%buffer-word-target
                                buffer :forward))))
(let ((buffer (buffer-at-start "今天天气很好")))
  (check "buffer 适配器中文第一步只走一个字"
         (eql (eikonal.editor.base::%buffer-word-target buffer :forward) 1)
         (format nil "得到 ~s" (eikonal.editor.base::%buffer-word-target
                                buffer :forward))))

;;; ---------------------------------------------------------------------------
;;; 5. 命令表接线：一个命令入口
;;; ---------------------------------------------------------------------------

(defun keystroke-command-name (table keystroke &key (depth 0))
  "在 TABLE（含继承链）里找 KEYSTROKE 绑的命令符号；没有给 NIL。"
  (let ((tbl (eikonal.clim:find-command-table table))
        (found nil))
    (when (and tbl (< depth 8))
      (eikonal.clim:map-over-command-table-keystrokes
       (lambda (menu-name keystroke* item)
         (declare (ignore menu-name))
         (when (equal keystroke keystroke*)
           (setf found (and (eq (eikonal.clim:command-menu-item-type item) :command)
                            (first (eikonal.clim:command-menu-item-value item))))))
       tbl)
      (or found
          (loop for parent in (ignore-errors
                                (eikonal.clim:command-table-inherit-from tbl))
                thereis (keystroke-command-name parent keystroke
                                                :depth (1+ depth)))))))

(defparameter *word-motion-tables*
  '(eikonal.editor.base::document-surface-table
    eikonal.editor.base::text-editing-table
    eikonal.editor.base::document-editor
    eikonal.editor.base::chat-input-table
    eikonal.editor.base::chat-surface-table
    eikonal.editor.base::main-document-surface-table
    eikonal.editor.base::help-table
    eikonal.editor.base::help-document-table
    eikonal.editor.base::package-document-table)
  "都会收到 C-左/右 和 M-@ 的编辑/只读表（继承链上的不同入口）。")

(dolist (table *word-motion-tables*)
  (if (not (eikonal.clim:find-command-table table :errorp nil))
      (check (format nil "~a 命令表存在" table) nil "表没建出来，无法验证继承链")
      (progn
        (check (format nil "~a：C-右 走统一命令" table)
               (eq (keystroke-command-name table '(:right :control))
                   'eikonal.editor.base::com-motion-word-forward)
               (format nil "得到 ~s"
                       (keystroke-command-name table '(:right :control))))
        (check (format nil "~a：C-左 走统一命令" table)
               (eq (keystroke-command-name table '(:left :control))
                   'eikonal.editor.base::com-motion-word-backward))
        (check (format nil "~a：M-@ 走统一命令" table)
               (eq (keystroke-command-name table '(#\@ :meta))
                   'eikonal.editor.base::com-motion-mark-word))
        (check (format nil "~a：C-S-右 按词扩选" table)
               (eq (keystroke-command-name table '(:right :control :shift))
                   'eikonal.editor.base::com-motion-word-extend)))))

;; M-d / M-BS 仍然是同一对命令：它们的 range 由 DOCUMENT-WORD-RANGE 给出。
(check "M-d 绑到 kill-word"
       (eq (keystroke-command-name 'eikonal.editor.base::text-editing-table
                                   '(#\d :meta))
           'eikonal.editor.base::com-document-editor-kill-word))
(check "M-BS 绑到 erase-word"
       (eq (keystroke-command-name 'eikonal.editor.base::text-editing-table
                                   '(#\Backspace :meta))
           'eikonal.editor.base::com-document-editor-erase-word))

;; 旧的 surface 词命令已经删掉：C-左/右 不能再指向它们。
(check "C-左 不再指向旧的 surface 词命令"
       (not (eq (keystroke-command-name 'eikonal.editor.base::document-surface-table
                                        '(:left :control))
                'eikonal.editor.base::com-document-surface-backward-word)))

;;; ---------------------------------------------------------------------------
;;; 4. 可选分词 provider（WB1 Stage 4）：mode 注册，失败回落默认
;;; ---------------------------------------------------------------------------

(defclass fake-segmenter-mode () ())

(defmethod eikonal.editor.base:mode-word-boundary-provider
    ((mode fake-segmenter-mode))
  "极简「词典」：把「今天」「天气」各当一个词；其它位置给 NIL（回落默认）。"
  (declare (ignore mode))
  (lambda (text offset direction)
    (let ((today (search "今天" text))
          (weather (search "天气" text)))
      (when (and today weather)
        (ecase direction
          (:forward
           (cond ((= offset today) (+ today 2))
                 ((and (= offset (+ today 2)) (= (+ today 2) weather))
                  (+ weather 2))))
          (:backward
           (cond ((= offset (+ weather 2)) weather)
                 ((= offset weather) today))))))))

(defun context-with (mode text offset &key (kind :prose))
  (eikonal.editor.base::make-motion-context :text text :offset offset
                                           :mode mode :kind kind))

(let ((mode (make-instance 'fake-segmenter-mode)))
  (check "分词 provider：向前按词（今天 → 天气）"
         (and (= 2 (eikonal.editor.base::next-word-boundary
                    (context-with mode "今天天气" 0) :forward))
              (= 4 (eikonal.editor.base::next-word-boundary
                    (context-with mode "今天天气" 2) :forward))))
  (check "分词 provider：向后按词（天气 → 今天）"
         (and (= 2 (eikonal.editor.base::next-word-boundary
                    (context-with mode "今天天气" 4) :backward))
              (= 0 (eikonal.editor.base::next-word-boundary
                    (context-with mode "今天天气" 2) :backward))))
  (check "没注册 provider 时仍逐字（默认不回归）"
         (= 1 (eikonal.editor.base::next-word-boundary
               (context-with nil "今天天气" 0) :forward)))
  (check "provider 给 NIL 的位置回落默认"
         ;; 偏移 3 不在任何「词」的边界上，provider 给 NIL → 逐字回到 2。
         (= 2 (eikonal.editor.base::next-word-boundary
               (context-with mode "今天天气" 3) :backward)))
  (check "代码 kind 不经过自然语言分词器"
         (let ((boundary (eikonal.editor.base::next-word-boundary
                          (context-with mode "今天天气" 0 :kind :code) :forward)))
           (and boundary (> boundary 2))
           (format nil "~s" boundary))))

(defclass broken-segmenter-mode () ())

(defmethod eikonal.editor.base:mode-word-boundary-provider
    ((mode broken-segmenter-mode))
  (declare (ignore mode))
  (lambda (text offset direction)
    (declare (ignore text offset direction))
    (error "segmenter is broken")))

(check "provider 抛错时回落默认，不阻断编辑"
       (= 1 (eikonal.editor.base::next-word-boundary
             (context-with (make-instance 'broken-segmenter-mode) "今天天气" 0)
             :forward)))

;;; ---------------------------------------------------------------------------
;;; 5. 可选 :subword（WB1 Stage 3 余项）：:CODE 里按 camelCase 拆，默认关
;;; ---------------------------------------------------------------------------

(defun subword-offset (text offset direction)
  (eikonal.editor.base::word-boundary-offset
   text offset direction :kind :code :subword t))

(check "subword：fooBar 前进先停在 Foo 前"
       (and (= 3 (subword-offset "fooBar" 0 :forward))
            (= 6 (subword-offset "fooBar" 3 :forward))))
(check "subword：fooBar 后退先退回 Foo 前"
       (and (= 3 (subword-offset "fooBar" 6 :backward))
            (= 0 (subword-offset "fooBar" 3 :backward))))
(check "subword：HTTP 缩写后面拆（HTTPServer）"
       (and (= 4 (subword-offset "HTTPServer" 0 :forward))
            (= 4 (subword-offset "HTTPServer" 10 :backward))))
(check "subword：默认不开，整标识符一个词"
       (and (= 6 (eikonal.editor.base::word-boundary-offset
                  "fooBar" 0 :forward :kind :code))
            (= 6 (eikonal.editor.base::word-boundary-offset
                  "fooBar" 0 :forward))))
(check "subword：只影响 :CODE，散文不受影响"
       (= 6 (eikonal.editor.base::word-boundary-offset
             "fooBar" 0 :forward :kind :prose :subword t)))
(check "subword：下划线仍算标识符内部（不拆）"
       (= 7 (eikonal.editor.base::word-boundary-offset
             "foo_bar" 0 :forward :kind :code :subword t)))

(defclass fake-code-subword-mode () ())

(defmethod eikonal.editor.base:mode-word-boundary-subword-p
    ((mode fake-code-subword-mode))
  (declare (ignore mode))
  t)

(check "subword 是 mode 选项：mode 说要才开"
       (and (eikonal.editor.base:mode-word-boundary-subword-p
             (make-instance 'fake-code-subword-mode))
            (not (eikonal.editor.base:mode-word-boundary-subword-p nil))))

(let ((ok (report-audit :label "检查")))
  (format t "~&@@@ ===== 词边界检查数 = ~d，失败 = ~d =====~%"
          *checks* *failures*)
  (finish-output)
  (uiop:quit (if ok 0 1)))
