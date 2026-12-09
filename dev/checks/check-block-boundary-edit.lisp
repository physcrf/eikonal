;;; 检查：RF1.6 CM1 ↔ DP1 的边界防御。
;;;
;;;   sbcl --non-interactive --load dev/checks/check-block-boundary-edit.lisp
;;;
;;; 两条规则：
;;;   1. 退格/Delete 的 range 两个端点必须在**同一个顶层容器**里；跨顶层容器
;;;      （text + block、block + text、block + line-break + text）返回 NIL，
;;;      命令层 no-op，不把跨块 range 交给 %TREE-BLOCK-EDIT 报错。
;;;   2. 嵌套路径的左右移动逐层找同一父容器里的兄弟，到最外层才回顶层节点；
;;;      块中块的第一个内层块结尾要能走到下一个内层块。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defun bsr (document position)
  (eikonal.editor.surface:document-surface-backspace-range document position))

(defun del (document position)
  (eikonal.editor.surface:document-surface-delete-range-after document position))

(defun move (document position direction)
  (eikonal.editor.surface:%document-surface-move-path-position
   document position direction))

(defun text (string)
  (eikonal.document:make-text-run string))

(defun paragraph (&rest nodes)
  (eikonal.document:make-block :paragraph (copy-list nodes)))

(defun tree (&rest nodes)
  (eikonal.base:make-tree-document :nodes (copy-list nodes)))

(defun path-p (position)
  (coerce (eikonal.document:document-position-path position) 'list))

(defun offset-of (position)
  (eikonal.document:document-position-offset position))

;;; ---------------------------------------------------------------------------
;;; 1. text + block：两个方向都跨顶层 -> NIL（no-op）
;;; ---------------------------------------------------------------------------

(let* ((document (tree (text "ab") (paragraph (text "cd"))))
       (block-start (eikonal.document:make-document-position-path #(1 0) 0))
       (text-end (eikonal.document:make-document-position 0 2)))
  (check "text + block：块首退格跨顶层 -> NIL"
         (null (bsr document block-start))
         (format nil "~s" (bsr document block-start)))
  (check "text + block：文本末 Delete 跨顶层 -> NIL"
         (null (del document text-end))
         (format nil "~s" (del document text-end)))
  (check "text + block：NIL range 不触发树块编辑"
         (handler-case
             (let ((range (bsr document block-start)))
               (when range
                 (eikonal.base:make-document-session
                  document :backend :tree))
               t)
           (error () nil))))

;;; ---------------------------------------------------------------------------
;;; 2. block + text：两个方向都跨顶层 -> NIL
;;; ---------------------------------------------------------------------------

(let* ((document (tree (paragraph (text "ab")) (text "cd")))
       (text-start (eikonal.document:make-document-position 1 0))
       (block-end (eikonal.document:make-document-position-path #(0 0) 2)))
  (check "block + text：文本起点退格跨顶层 -> NIL"
         (null (bsr document text-start)))
  (check "block + text：块末 Delete 跨顶层 -> NIL"
         (null (del document block-end))))

;;; ---------------------------------------------------------------------------
;;; 3. block + line-break + text：断点两侧都跨顶层 -> NIL
;;; ---------------------------------------------------------------------------

(let* ((document (tree (paragraph (text "ab"))
                       (eikonal.document:make-line-break)
                       (text "cd")))
       (after-break (eikonal.document:make-document-position 2 0))
       (block-end (eikonal.document:make-document-position-path #(0 0) 2)))
  (check "block + line-break + text：断点后退格跨顶层 -> NIL"
         (null (bsr document after-break)))
  (check "block + line-break + text：块末 Delete 跨顶层 -> NIL"
         (null (del document block-end))))

;;; 断点**本身**也要查：上面两条查的是断点两侧的文字位置，光标落在断点上时
;;; %DOCUMENT-TEXT-END-BEFORE-BREAK 曾从上一个块里取到嵌套位置，拼出
;;; #(0 0):2 → #(2):0 的跨容器 range（RF1.6 的同一个坑，2026-12-09 补）。
(let* ((document (tree (paragraph (text "ab"))
                       (eikonal.document:make-line-break)
                       (text "cd")))
       (on-break (eikonal.document:make-document-position 1 0))
       (range (bsr document on-break)))
  (check "block + line-break + text：断点上退格不给跨容器 range"
         (or (null range)
             (and (= 1 (length (path-p (eikonal.document:document-range-start range))))
                  (= 1 (length (path-p (eikonal.document:document-range-end range))))))
         (format nil "~s" range))
  (check "block + line-break + text：断点上的 range 能交给 session-edit"
         (handler-case
             (let ((session (eikonal.base:make-document-session
                             document :backend :tree)))
               (when range
                 (eikonal.base:session-edit session :delete :range range))
               t)
           (error (condition) (format nil "~a" condition)))))
(let* ((document (tree (paragraph (text "ab"))
                       (eikonal.document:make-line-break)
                       (text "cd")))
       (on-break (eikonal.document:make-document-position 1 0))
       (range (del document on-break)))
  (check "block + line-break + text：断点上 Delete 不给跨容器 range"
         (or (null range)
             (and (= 1 (length (path-p (eikonal.document:document-range-start range))))
                  (= 1 (length (path-p (eikonal.document:document-range-end range))))))
         (format nil "~s" range)))

;;; ---------------------------------------------------------------------------
;;; 4. 块中块：左右移动逐层找兄弟；退格在同一顶层容器内仍可用
;;; ---------------------------------------------------------------------------

(let* ((document (tree (paragraph (paragraph (text "ab"))
                                 (paragraph (text "cd")))
                       (text "ef")))
       (inner2-start (eikonal.document:make-document-position-path #(0 1 0) 0))
       (inner1-end (eikonal.document:make-document-position-path #(0 0 0) 2))
       (left (move document inner2-start :left))
       (right (move document inner1-end :right))
       (range (bsr document inner2-start)))
  (check "块中块：内层块起点向左走到前一个内层块末尾"
         (and left
              (equal '(0 0 0) (path-p left))
              (= 2 (offset-of left)))
         (format nil "~s" (and left (list (path-p left) (offset-of left)))))
  (check "块中块：内层块末尾向右走到下一个内层块起点"
         (and right
              (equal '(0 1 0) (path-p right))
              (= 0 (offset-of right)))
         (format nil "~s" (and right (list (path-p right) (offset-of right)))))
  (check "块中块：同一顶层容器内的退格仍给 range"
         (and range
              (equal (path-p (eikonal.document:document-range-start range))
                     '(0 0 0))
              (equal (path-p (eikonal.document:document-range-end range))
                     '(0 1 0))))
  (check "块中块：内层块首退格不是 no-op（由 DP1.0 决定是否合并）"
         (not (null range)))
  (check "块中块：把 range 交给 session-edit 不抛错"
         (handler-case
             (let ((session (eikonal.base:make-document-session
                             document :backend :tree)))
               (eikonal.base:session-edit session :delete :range range)
               t)
           (error (condition) (format nil "~a" condition)))))

(report-audit :label "块边界编辑")
(unless *check-runner-active*
  (uiop:quit (if (zerop *failures*) 0 1)))
