;;; delete-table 命令表：按 item/word/line/region 等单位删除、剪切、复制与粘贴
;;; （com-delete 系、com-kill-line、com-copy、com-yank 等），并把一次删除描述的
;;; 位置交给 base 的装饰调整函数。
;;;
;;; 剪切与复制进的是 BASE 里那个**全局** kill ring（见 CODE/BASE/KILL-RING.LISP），
;;; 不是每个缓冲区自己的 insertion-stack。C-y 从环顶粘，M-y 往回翻；系统剪贴板由
;;; 环的变化钩子同步（见文件末尾的 PUBLISH-KILL-RING-TEXT）。
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-command-table delete-table)

(defmacro define-delete-command (name (&rest extra-parameters) &body body)
  `(define-buffer-command (,name delete-table) ,extra-parameters
     ,@body))

;;; 一次 item 删除**将要**删掉什么，事后好把 decorations 挪过去：行内一个 item，
;;; 或者两行之间的换行（行尾删除、下一行行首删除都是这一种）。
;;;
;;;   (:items LINE COLUMN COUNT)
;;;   (:newline JOINED-LINE LINE-LENGTH)   ; JOINED-LINE 后面那个换行
;;;
;;; 词、句、区域这些一次删多个 item 的单位给 NIL，先不动。
(defun decorated-deletion (buffer unit direction)
  (when (eq unit 'edit:item)
    (let* ((cursor (edit:point buffer))
           (line-number (eikonal.cluffer:line-number cursor))
           (column-number (eikonal.cluffer:cursor-position cursor))
           (line (eikonal.cluffer:find-line buffer line-number))
           (item-count (eikonal.cluffer:item-count line))
           (line-count (eikonal.cluffer:line-count buffer)))
      (case direction
        (:forward (cond ((< column-number item-count)
                         (list :items line-number column-number 1))
                        ((< line-number (1- line-count))
                         (list :newline line-number item-count))))
        (:backward (cond ((plusp column-number)
                          (list :items line-number (1- column-number) 1))
                         ((plusp line-number)
                          (list :newline (1- line-number)
                                (eikonal.cluffer:item-count
                                 (eikonal.cluffer:find-line buffer (1- line-number)))))))))))

;;; ---------------------------------------------------------------------------
;;; Kill ring 接线
;;; ---------------------------------------------------------------------------

(defun site-insertion-text (buffer)
  "BUFFER 的 insertion-stack 顶那一条正文；空栈给 NIL。

  TEXT.EDITING 把每次删除/复制都记在这条栈上（那是它自己的行为，库的测试也依赖）。
  kill ring 只取这次命令**新加进去**的那一段：比较命令前后的栈顶，方向 :FORWARD 时
  新正文在后、:BACKWARD 时在前。"
  (let* ((site  (edit:site buffer))
         (entry (edit:top-entry (edit:insertion-stack site))))
    (and entry (edit:insertion entry))))

(defun newly-inserted-text (before after direction)
  "从命令前后的 insertion-stack 正文里取出这次新删下来的那一段。"
  (cond ((null after) "")
        ((null before) after)
        ((eq direction :forward)
         (if (and (>= (length after) (length before))
                  (string= before after :end2 (length before)))
             (subseq after (length before))
             after))
        (t
         (if (and (>= (length after) (length before))
                  (string= before after :start2 (- (length after) (length before))))
             (subseq after 0 (- (length after) (length before)))
             after))))

(defparameter +kill-commands+
  '(com-kill-region
    com-kill-line
    com-delete-word com-erase-word
    com-delete-sentence com-erase-sentence
    com-delete-paragraph com-erase-paragraph
    com-delete-expression-forward com-delete-expression-backward)
  "删下来的正文要进 kill ring 的命令。

  连续两条这样的命令接到环顶同一条上（Emacs 的 C-k C-k）。其余删除（C-d、Backspace、
  M-^、删尾随空白……）只走 text.editing 的 insertion-stack，不进 kill ring。")

(defun kill-command-p (command)
  "COMMAND（符号或 CLIM 的命令形式）是不是一条 kill 命令。"
  (and command
       (member (if (consp command) (first command) command)
               +kill-commands+ :test #'eq)
       t))

(define-delete-command com-delete (&key (unit 'unit) (direction 'direction) (kill nil))
  ;; CLIM 的命令定义把没传的关键字参数绑成 *UNSUPPLIED-ARGUMENT-MARKER*，不是
  ;; lambda list 里写的 NIL；所以这里只能认显式传进来的 T。
  (let* ((killp            (eq kill t))
         (kill-text-before (and killp (site-insertion-text buffer)))
         (deletion         (decorated-deletion buffer unit direction)))
    (edit:perform buffer 'edit:delete unit direction)
    ;; 正文已经删掉，decorations 跟着剩下的部分挪。
    (when deletion
      (ecase (first deletion)
        (:items (apply #'base:adjust-decorations-for-deletion buffer
                       (rest deletion)))
        (:newline (apply #'base:adjust-decorations-for-line-join buffer
                         (rest deletion)))))
    (when killp
      (let ((text (newly-inserted-text kill-text-before
                                       (site-insertion-text buffer)
                                       direction)))
        (when (and text (plusp (length text)))
          (base:kill-ring-push
           text
           ;; 连续 kill 接上；C-M-w（APPEND-NEXT-KILL）让不连续的那一次也接上。
           :append  (or base:*kill-ring-append-next*
                        (kill-command-p base:*last-command*))
           ;; 向后 kill 的正文放在上一条前面。
           :prepend (eq direction :backward)))
        ;; 旗子由下一条 kill 命令吃掉，不管那条命令有没有真的删掉东西。
        (setf base:*kill-ring-append-next* nil)))))

(define-command-specializations (delete-table com-delete)
  (com-kill-region      (:unit edit:region-or-item :direction :forward  :kill t)  (#\w :control))
  ;; 缓冲区结构单位
  (com-delete-item      (:unit edit:item           :direction :forward)  (#\d :control))
  (com-erase-item       (:unit edit:item           :direction :backward) #\Backspace)
  (com-kill-line        (:unit edit:semi-line      :direction :forward  :kill t)  (#\k :control))
  ;; TODO Emacs 的行反向删除是 C-0 C-k
  (com-erase-buffer     (:unit edit:buffer         :direction :forward))
  ;; 散文单位
  (com-delete-word      (:unit edit:word           :direction :forward  :kill t)  (#\d :meta))
  (com-erase-word       (:unit edit:word           :direction :backward :kill t)  (#\Backspace :meta))
  (com-delete-sentence  (:unit edit:sentence       :direction :forward  :kill t))
  (com-erase-sentence   (:unit edit:sentence       :direction :backward :kill t))
  (com-delete-paragraph (:unit edit:paragraph      :direction :forward  :kill t))
  (com-erase-paragraph  (:unit edit:paragraph      :direction :backward :kill t))
  ;; 表达式
  (com-delete-expression-forward  (:unit edit.exp:expression :direction :forward  :kill t)  (#\k :control :meta))
  (com-delete-expression-backward (:unit edit.exp:expression :direction :backward :kill t)
                                  (#\Backspace :control :meta)))

(define-delete-command com-delete-indentation ()
  (edit:perform buffer 'edit:delete-indentation))
(bind-key 'delete-table '(#\^ :meta) 'com-delete-indentation)

(define-delete-command com-delete-trailing-spaces ()
  (edit:perform buffer 'edit:delete-trailing-whitespace))

(define-delete-command com-fixup-whitespace ()
  (edit:perform buffer 'edit:fixup-whitespace))

;;; ---------------------------------------------------------------------------
;;; 复制与粘贴
;;; ---------------------------------------------------------------------------

(define-delete-command com-copy ()
  (edit:perform buffer 'edit:copy edit:region :forward)
  ;; COPY 每次新开一条 insertion-stack entry（见 TEXT-EDITING 的 COPYING.LISP），
  ;; 所以环顶就是这一次复制的正文，不会把上一次 M-w 连进来。
  (let ((text (site-insertion-text buffer)))
    (when (and text (plusp (length text)))
      (base:kill-ring-push text))))
(bind-key 'delete-table '(#\w :meta) 'com-copy)

(defun insert-killed-text (buffer text)
  "把 TEXT 插在 BUFFER 的点上，并记下范围给 YANK-POP；返回插入后的点。"
  (let* ((point  (edit:point buffer))
         (line   (eikonal.cluffer:line-number point))
         (column (eikonal.cluffer:cursor-position point)))
    (edit:insert-items point text)
    (base:adjust-decorations-for-string-insertion buffer line column text)
    (base:kill-ring-note-yank
     buffer
     (list line column)
     (list (eikonal.cluffer:line-number point)
           (eikonal.cluffer:cursor-position point)))
    point))

(defun delete-last-yank (buffer start end)
  "删掉 BUFFER 里 START..END 那一段（YANK-POP 换正文前），点回到 START。"
  (let* ((site  (edit:site buffer))
         (point (edit:point buffer))
         (mark  (edit:mark site)))
    (unless mark
      (setf mark (edit:clone-cursor point)
            (edit:mark site) mark))
    (edit:move-cursor-to-line point (car start) (cdr start))
    (edit:move-cursor-to-line mark (car end) (cdr end))
    (setf (edit:mark-active-p site) t)
    (edit:perform buffer 'edit:delete edit:region :forward)
    ;; DELETE 会把点留在区间末尾（它从起点一路删到终点），换正文之前挪回起点。
    (edit:move-cursor-to-line point (car start) (cdr start))
    (base:adjust-decorations-for-region-deletion
     buffer (car start) (cdr start) (car end) (cdr end))
    (base:kill-ring-clear-yank)))

(define-delete-command com-yank ()
  (base:kill-ring-reset-index)
  (let ((text (base:kill-ring-current)))
    (if (null text)
        (mini:display-message "Kill ring 是空的")
        (insert-killed-text buffer text))))
(bind-key 'delete-table '(#\y :control) 'com-yank)

(define-delete-command com-yank-pop ()
  (let ((start   base:*kill-ring-yank-start*)
        (end     base:*kill-ring-yank-end*)
        (buffer* base:*kill-ring-yank-buffer*))
    (cond ((or (not (eq buffer* buffer))
               (null start) (null end)
               (not (member base:*last-command* '(com-yank com-yank-pop))))
           (mini:display-message "上一条命令不是 yank"))
          (t
           (let ((text (base:kill-ring-rotate)))
             (if (null text)
                 (mini:display-message "没有更早的 kill 了")
                 (progn
                   (delete-last-yank buffer start end)
                   (insert-killed-text buffer text))))))))
(bind-key 'delete-table '(#\y :meta) 'com-yank-pop)

(define-delete-command com-append-next-kill ()
  (setf base:*kill-ring-append-next* t)
  (mini:display-message "下一次 kill 会接到环顶"))
;; Emacs 把它绑在 C-M-w；这里那个手势已经是 COM-CLOSE-BUFFER（见 TAB-BAR.LISP），
;; 所以只留 M-x 能选到，不抢用户现有的键。

;;; ---------------------------------------------------------------------------
;;; 系统剪贴板
;;; ---------------------------------------------------------------------------

(defun publish-kill-ring-text (text)
  "把环顶 TEXT 发布到窗口系统的 :CLIPBOARD。

  只有 CLIM 的 SDL2 后端把 :CLIPBOARD 映射到真剪贴板；没有窗口（审计、REPL）时
  *APPLICATION-FRAME* 是 NIL，直接跳过。发布失败只丢错误：剪贴板坏掉不该让 C-w
  或 C-y 在编辑器里失败。"
  (let ((frame (and (boundp 'eikonal.clim:*application-frame*)
                    eikonal.clim:*application-frame*)))
    (when (and frame (typep frame 'eikonal))
      (ignore-errors
        (clime:publish-selection (eikonal.clim:frame-top-level-sheet frame)
                                 :clipboard text 'string)))))

(base:add-hook 'base:kill-ring-changed-hook #'publish-kill-ring-text)
