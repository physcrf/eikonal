;;; 词位移的命令入口：C-左/右、C-S-左/右、M-@ 与 M-d/M-BS 共用一套边界（WB1）。
;;;
;;; 判定在 BASE/WORD-BOUNDARY.LISP（`NEXT-WORD-BOUNDARY` + 默认 provider）；这里只做
;;; 两件事：把字符偏移换成各视图的位置（document / buffer），以及把命令绑到两张表。
;;;
;;; 为什么单独一个文件：DOCUMENT-SURFACE-MOTION.LISP 已顶到 LF1 的 25 个顶层定义上限
;;; （见 tools/check-file-size.py），词位移这一摊本来也是另一件事。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 位置适配器
;;; ---------------------------------------------------------------------------

(defun document-word-range (document caret direction &key (kind :prose) subword)
  "光标到下一个词边的范围（DIRECTION 是 :FORWARD / :BACKWARD）；没有位移给 NIL。

C-左/右、M-d/M-BS、M-@ 都从这里取范围，所以「移动」和「删词」不可能各算一套。
边界是 `NEXT-WORD-BOUNDARY` 的 provider：KIND 决定按散文/代码/路径/单元格算。
"
  (let* ((text (eikonal.document:document-plain-text document))
         (flat (document-surface-flat-position document caret))
         (target (document-surface-word-offset text flat direction
                                              :kind kind :subword subword)))
    (unless (= target flat)
      (let ((other (document-surface-position-from-flat document target)))
        (if (eq direction :forward)
            (eikonal.document:make-document-range caret other)
            (eikonal.document:make-document-range other caret))))))

(defun %buffer-point-offset (buffer)
  "BUFFER 的 point 在整篇纯文本里的字符偏移（与 `BUFFER-TEXT` 的换行口径一致）。"
  (let* ((point (edit:point buffer))
         (text (eikonal.cluffer:buffer point)))
    (loop for line below (eikonal.cluffer:line-number point)
          sum (1+ (eikonal.cluffer:item-count
                   (eikonal.cluffer:find-line text line)))
            into offset
          finally (return (+ offset (eikonal.cluffer:cursor-position point))))))

(defun %buffer-offset-position (buffer offset)
  "字符偏移 OFFSET 对应的 (values 行号 列号)；越界给末尾。"
  (let* ((point (edit:point buffer))
         (text (eikonal.cluffer:buffer point))
         (count (eikonal.cluffer:line-count text))
         (rest (max 0 offset)))
    (loop for line below count
          for length = (eikonal.cluffer:item-count
                        (eikonal.cluffer:find-line text line))
          do (if (<= rest length)
                 (return (values line rest))
                 (decf rest (1+ length)))
          finally (return (values (max 0 (1- count)) rest)))))

(defun %buffer-word-target (buffer direction)
  "BUFFER 的点按默认 provider 走一步后的字符偏移。"
  (word-boundary-offset (eikonal.base:buffer-text buffer)
                        (%buffer-point-offset buffer)
                        direction))

(defun %buffer-move-by-word (direction)
  "纯文本缓冲区（没有 document surface 的焦点）里的 C-左/右。"
  (let ((buffer (ignore-errors (current-buffer))))
    (when buffer
      (multiple-value-bind (line column)
          (%buffer-offset-position buffer (%buffer-word-target buffer direction))
        (edit:move-cursor-to-line (edit:point buffer) line column)
        (values line column)))))

(defun %buffer-mark-word ()
  "纯文本缓冲区里的 M-@：锚点放到当前点，点再走到词边（与 C-右 同一边界）。"
  (let* ((buffer (ignore-errors (current-buffer)))
         (site (and buffer (edit:site buffer)))
         (point (and buffer (edit:point buffer))))
    (when (and site point)
      (let ((mark (or (edit:mark site)
                      (setf (edit:mark site) (edit:clone-cursor point)))))
        (edit:move-cursor-to-line mark
                                  (eikonal.cluffer:line-number point)
                                  (eikonal.cluffer:cursor-position point))
        (setf (edit:mark-active-p site) t)
        (%buffer-move-by-word :forward)))))

(defun %word-motion-pane ()
  "当前按键该移动的 document surface；没有 surface 时（纯文本缓冲区）给 NIL。

走 `DOCUMENT-SURFACE-CURRENT-PANE`：和方向键/行首行尾/翻页用的是同一个答案 ——
先问焦点对象，再回落 frame 的 surface（T8d 之后已经没有 text-pane，回落不会落到
缓冲区上）。只有完全没有 frame/surface 时才走 buffer 适配器。
"
  (ignore-errors (document-surface-current-pane)))

;;; ---------------------------------------------------------------------------
;;; 命令
;;; ---------------------------------------------------------------------------

(define-internal-command (com-motion-word
                          :name "Move by word"
                          :command-table document-surface-table)
    (&key (direction 'direction))
  "C-左/右：document surface 与纯文本缓冲区走同一个 `NEXT-WORD-BOUNDARY`。"
  (let ((pane (%word-motion-pane)))
    (if pane
        (document-surface-move-by-word pane direction)
        (%buffer-move-by-word direction))))

(define-command-specializations (document-surface-table com-motion-word)
  (com-motion-word-forward (:direction :forward))
  (com-motion-word-backward (:direction :backward)))

(define-internal-command (com-motion-word-extend
                          :name "Extend selection by word"
                          :command-table document-surface-table)
    ((direction 'direction))
  "C-S-左/右：同一套词边界，只扩选区（Emacs 的 `forward-word` 扩选）。"
  (let ((pane (%word-motion-pane)))
    (when pane
      (unless (document-surface-mark pane)
        (document-surface-set-mark pane))
      (document-surface-move-by-word pane direction))))

(define-internal-command (com-motion-mark-word
                          :name "Mark word"
                          :command-table document-surface-table)
    ()
  "M-@：锚点放当前光标，光标走到下一个词边 —— 与 C-右 同一个边界。"
  (let ((pane (%word-motion-pane)))
    (if pane
        (progn
          (document-surface-set-mark pane)
          (document-surface-move-by-word pane :forward))
        (%buffer-mark-word))))

(bind-key 'document-surface-table '(:left :control) 'com-motion-word-backward)
(bind-key 'document-surface-table '(:right :control) 'com-motion-word-forward)
(bind-key 'document-surface-table '(:left :control :shift) 'com-motion-word-extend :backward)
(bind-key 'document-surface-table '(:right :control :shift) 'com-motion-word-extend :forward)
(bind-key 'document-surface-table '(#\@ :meta) 'com-motion-mark-word)
;; motion-table 是纯文本缓冲区的表；绑同一个命令，不再指向 EDIT:WORD 的词单元
;; （`com-forward-word` / `com-backward-word` 保留给 M-x 与库内部路径，见 WB1 §3.7）。
(bind-key 'motion-table '(:left :control) 'com-motion-word-backward)
(bind-key 'motion-table '(:right :control) 'com-motion-word-forward)
(bind-key 'motion-table '(#\@ :meta) 'com-motion-mark-word)
