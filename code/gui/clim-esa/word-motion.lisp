;;; 词位移的命令入口：C-左/右、C-S-左/右、M-@ 与 M-d/M-BS 共用一套边界（WB1）。
;;;
;;; 判定在 BASE/WORD-BOUNDARY.LISP（`NEXT-WORD-BOUNDARY` + 默认 provider）；这里只做
;;; 两件事：把字符偏移换成各视图的位置（document / buffer），以及把命令绑到两张表。
;;;
;;; 为什么单独一个文件：DOCUMENT-SURFACE-MOTION.LISP 已顶到 LF1 的 25 个顶层定义上限
;;; （见 tools/check-file-size.py），词位移这一摊本来也是另一件事。
(cl:in-package #:eikonal.editor.surface)

;;; ---------------------------------------------------------------------------
;;; 位置适配器
;;; ---------------------------------------------------------------------------

(defun %tree-document-word-range (document caret direction kind subword)
  "EL1 P3：tree document 的词边界只看局部窗口，不再为每次按键拼整篇纯文本。

FLAT 起点附近取 WINDOW 个字符；边界落在窗口边缘且两侧还有文字就翻倍重试，直到整篇
（极端情况退化成原来的整篇判定）。边界判定仍只有 `WORD-BOUNDARY-OFFSET` 一套。
"
  (let* ((total (base:tree-document-text-length document))
         (flat (base:tree-document-flat-offset document caret)))
    (loop with window = (max 2048 (min total 4096))
          repeat 24
          do (let* ((start (max 0 (- flat window)))
                    (end (min total (+ flat window)))
                    (text (base:tree-document-text-range document start end))
                    (target (eikonal.editor.surface:document-surface-word-offset
                             text (- flat start) direction
                             :kind kind :subword subword))
                    (target-flat (+ start target)))
               (cond
                 ((= target-flat flat) (return nil))
                 ((and (or (and (= target 0) (> start 0))
                           (and (= target (length text)) (< end total)))
                       (< window total))
                  (setf window (min total (* window 2))))
                 (t
                  (let ((other (base:tree-document-position-from-flat
                                document target-flat)))
                    (return (if (eq direction :forward)
                                (doc:make-document-range caret other)
                                (doc:make-document-range other caret)))))))
          finally (return nil))))

(defun document-word-range (document caret direction &key (kind :prose) subword)
  "光标到下一个词边的范围（DIRECTION 是 :FORWARD / :BACKWARD）；没有位移给 NIL。

C-左/右、M-d/M-BS、M-@ 都从这里取范围，所以「移动」和「删词」不可能各算一套。
边界是 `NEXT-WORD-BOUNDARY` 的 provider：KIND 决定按散文/代码/路径/单元格算。
tree document 走局部窗口（EL1 P3）；buffer 文档仍用整篇纯文本。
"
  (when (typep document 'base:tree-document)
    (return-from document-word-range
      (%tree-document-word-range document caret direction kind subword)))
  (let* ((text (doc:document-plain-text document))
         (flat (eikonal.editor.surface:document-surface-flat-position document caret))
         (target (eikonal.editor.surface:document-surface-word-offset text flat direction
                                              :kind kind :subword subword)))
    (unless (= target flat)
      (let ((other (eikonal.editor.surface:document-surface-position-from-flat document target)))
        (if (eq direction :forward)
            (doc:make-document-range caret other)
            (doc:make-document-range other caret))))))

(defun %buffer-point-offset (buffer)
  "BUFFER 的 point 在整篇纯文本里的字符偏移（与 `BUFFER-TEXT` 的换行口径一致）。"
  (let ((point (edit:point buffer)))
    (loop for line below (edit:cursor-line-number point)
          sum (1+ (edit:buffer-line-width buffer line)) into offset
          finally (return (+ offset (edit:cursor-column point))))))

(defun %buffer-offset-position (buffer offset)
  "字符偏移 OFFSET 对应的 (values 行号 列号)；越界给末尾。"
  (let ((count (edit:buffer-line-count buffer))
        (rest (max 0 offset)))
    (loop for line below count
          for length = (edit:buffer-line-width buffer line)
          do (if (<= rest length)
                 (return (values line rest))
                 (decf rest (1+ length)))
          finally (return (values (max 0 (1- count)) rest)))))

(defun %buffer-word-target (buffer direction)
  "BUFFER 的点按默认 provider 走一步后的字符偏移。"
  (word-boundary-offset (base:buffer-text buffer)
                        (%buffer-point-offset buffer)
                        direction))

(defun %buffer-move-by-word (direction)
  "纯文本缓冲区（没有 document surface 的焦点）里的 C-左/右。"
  (let ((buffer (with-noted-errors () (current-buffer))))
    (when buffer
      (multiple-value-bind (line column)
          (%buffer-offset-position buffer (%buffer-word-target buffer direction))
        (edit:move-cursor-to-line (edit:point buffer) line column)
        (values line column)))))

(defun %buffer-mark-word ()
  "纯文本缓冲区里的 M-@：锚点放到当前点，点再走到词边（与 C-右 同一边界）。"
  (let* ((buffer (with-noted-errors () (current-buffer)))
         (site (and buffer (edit:site buffer)))
         (point (and buffer (edit:point buffer))))
    (when (and site point)
      (let ((mark (or (edit:mark site)
                      (setf (edit:mark site) (edit:clone-cursor point)))))
        (edit:move-cursor-to-line mark
                                  (edit:cursor-line-number point)
                                  (edit:cursor-column point))
        (setf (edit:mark-active-p site) t)
        (%buffer-move-by-word :forward)))))

(defun %word-motion-pane ()
  "当前按键该移动的 document surface；没有 surface 时（纯文本缓冲区）给 NIL。

走 `DOCUMENT-SURFACE-CURRENT-PANE`：和方向键/行首行尾/翻页用的是同一个答案 ——
先问焦点对象，再回落 frame 的 surface（T8d 之后已经没有 text-pane，回落不会落到
缓冲区上）。只有完全没有 frame/surface 时才走 buffer 适配器。
"
  (with-noted-errors () (eikonal.editor.surface:document-surface-current-pane)))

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
        (eikonal.editor.surface:document-surface-move-by-word pane direction)
        (%buffer-move-by-word direction))))

;;; 删词（M-d / M-BS）要的是「按词移动」的区间端点。text.editing 的 WORD 单位
;;; 原先只对 Cluffer cursor 有方法（后端已删）；这里用同一套 WB1 边界给 document cursor 补上，
;;; 与 C-左/右 不可能各算一套。
(defmethod edit:move ((cursor base::document-cursor)
                     (unit edit:word)
                     (direction (eql :forward)))
  (let* ((buffer (edit:cursor-buffer cursor))
         (target (word-boundary-offset (base:buffer-text buffer)
                                       (%buffer-point-offset buffer)
                                       :forward)))
    (multiple-value-bind (line column) (%buffer-offset-position buffer target)
      (edit:move-cursor-to-line cursor line column))))

(defmethod edit:move ((cursor base::document-cursor)
                     (unit edit:word)
                     (direction (eql :backward)))
  (let* ((buffer (edit:cursor-buffer cursor))
         (target (word-boundary-offset (base:buffer-text buffer)
                                       (%buffer-point-offset buffer)
                                       :backward)))
    (multiple-value-bind (line column) (%buffer-offset-position buffer target)
      (edit:move-cursor-to-line cursor line column))))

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
      (unless (eikonal.editor.surface:document-surface-mark pane)
        (eikonal.editor.surface:document-surface-set-mark pane))
      (eikonal.editor.surface:document-surface-move-by-word pane direction))))

(define-internal-command (com-motion-mark-word
                          :name "Mark word"
                          :command-table document-surface-table)
    ()
  "M-@：锚点放当前光标，光标走到下一个词边 —— 与 C-右 同一个边界。"
  (let ((pane (%word-motion-pane)))
    (if pane
        (progn
          (eikonal.editor.surface:document-surface-set-mark pane)
          (eikonal.editor.surface:document-surface-move-by-word pane :forward))
        (%buffer-mark-word))))

(bind-key 'document-surface-table '(:left :control) 'com-motion-word-backward)
(bind-key 'document-surface-table '(:right :control) 'com-motion-word-forward)
;; Emacs 的 M-f / M-b 也走同一个词边界 kernel（CM1.4）；text-editing-table 继承
;; document-surface-table，所以编辑区与输入框自动都有。
(bind-key 'document-surface-table '(#\f :meta) 'com-motion-word-forward)
(bind-key 'document-surface-table '(#\b :meta) 'com-motion-word-backward)
(bind-key 'document-surface-table '(:left :control :shift) 'com-motion-word-extend :backward)
(bind-key 'document-surface-table '(:right :control :shift) 'com-motion-word-extend :forward)
(bind-key 'document-surface-table '(#\@ :meta) 'com-motion-mark-word)
;; motion-table 是纯文本缓冲区的表；绑同一个命令，不再指向 EDIT:WORD 的词单元
;; （`com-forward-word` / `com-backward-word` 保留给 M-x 与库内部路径，见 WB1 §3.7）。
(bind-key 'motion-table '(:left :control) 'com-motion-word-backward)
(bind-key 'motion-table '(:right :control) 'com-motion-word-forward)
(bind-key 'motion-table '(#\f :meta) 'com-motion-word-forward)
(bind-key 'motion-table '(#\b :meta) 'com-motion-word-backward)
(bind-key 'motion-table '(#\@ :meta) 'com-motion-mark-word)
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
