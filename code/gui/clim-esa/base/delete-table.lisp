;;; 2026-11-02 LF1：本文件保留 kill 区间/删除命令与空白整理；
;;; 复制/粘贴/剪贴板见 DELETE-TABLE-KILL.LISP。
;;; delete-table 命令表：按 item/word/line/region 等单位删除、剪切、复制与粘贴
;;; （com-delete 系、com-kill-line、com-copy、com-yank 等），并把一次删除描述的
;;; 位置交给 base 的装饰调整函数。
;;;
;;; 剪切与复制进的是 BASE 里那个**全局** kill ring（见 CODE/BASE/KILL-RING.LISP），
;;; 不是每个缓冲区自己的 insertion-stack。环里存 document-fragment（节点 + 注解），
;;; 所以公式、图片、富文本能跨缓冲区粘贴；纯文本只是给系统剪贴板用的投影。
;;; C-y 从环顶粘，M-y 往回翻；真正插入走 BASE:INSERT-FRAGMENT。
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-command-table delete-table)

(defmacro define-delete-command (name (&rest extra-parameters) &body body)
  `(define-buffer-command (,name delete-table) ,extra-parameters
     ,@body))

;;; ---------------------------------------------------------------------------
;;; 一次 kill 覆盖哪个区间
;;; ---------------------------------------------------------------------------

(defun move-endpoint-or-nil (cursor unit direction)
  "把 CURSOR 按 UNIT/DIRECTION 挪过去并返回它；没有可挪的范围时给 NIL。

  捕的是两类预期失败：缓冲区边界的 BEGINNING/END-OF-BUFFER，以及表达式单位的
  「这里没有表达式」—— 那些命令需要一个本树已经删掉的语言分析器，后面的 DELETE
  会报同样的错。"
  (handler-case
      (progn (edit:move cursor unit direction) cursor)
    (eikonal.cluffer:end-of-buffer () nil)
    (eikonal.cluffer:beginning-of-buffer () nil)
    (edit.exp:no-expression-after-cursor-error () nil)
    (edit.exp:no-expression-before-cursor-error () nil)))

(defun deletion-endpoints (buffer unit direction)
  "一次 delete 从哪到哪（两个 cursor），没有可删的就给 NIL。

  区域单位用 point 与 mark；其余单位用 MOVE 报出来的词法范围 —— prose 单位的
  DELETE 内部就是先 MOVE 再删，所以两者是同一个范围。SEMI-LINE 在行首/行尾是个
  例外：MOVE 停在原地，DELETE 会跨过换行（等价于挪一个 ITEM）。REGION 而没有活动
  mark 时给 NIL，让 PERFORM 照旧报 MARK-NOT-ACTIVE。"
  (let ((point (edit:point buffer))
        (site (edit:site buffer)))
    (cond
      ((and (typep unit 'edit:region-unit)
            (edit:mark site)
            (edit:mark-active-p site))
       (let ((mark (edit:mark site)))
         (if (eikonal.cluffer:cursor< mark point)
             (values mark point)
             (values point mark))))
      ((typep unit 'edit:region-or)
       (deletion-endpoints buffer (edit:fallback unit) direction))
      ((typep unit 'edit:region)
       (values nil nil))
      (t
       (let ((end (move-endpoint-or-nil (edit:clone-cursor point)
                                        unit direction)))
         (when (and end (eikonal.cluffer:cursor= end point))
           ;; SEMI-LINE 在行尾/行首删的是换行，MOVE 不跨它；挪一个 ITEM 就是同一个
           ;; JOIN。挪不动（缓冲区边界）就当作没有可删的。
           (setf end (move-endpoint-or-nil end edit:item direction)))
         (cond ((null end) (values nil nil))
               ((eikonal.cluffer:cursor= end point) (values nil nil))
               ((eq direction :backward) (values end point))
               (t (values point end))))))))

(defun deletion-range (buffer unit direction)
  "一次 delete 会去掉的 (起行 起列 止行 止列)；没有可删的就给 NIL。"
  (multiple-value-bind (start end) (deletion-endpoints buffer unit direction)
    (when (and start end (not (eikonal.cluffer:cursor= start end)))
      (list (eikonal.cluffer:line-number start)
            (eikonal.cluffer:cursor-position start)
            (eikonal.cluffer:line-number end)
            (eikonal.cluffer:cursor-position end)))))

(defun kill-ring-origin-for-buffer (buffer range)
  "RANGE（(起行 起列 止行 止列)）在 BUFFER 里的来源记录。

名字/模式/路径是 kill 当时的快照；START/END 是 document 位置，回到原处时优先用
行/列快照（缓冲区后来改过也能给出当时的行号）。"
  (destructuring-bind (start-line start-column end-line end-column) range
    (base:make-kill-ring-origin
     :buffer buffer
     :name (ignore-errors (utils:name buffer))
     :path (ignore-errors (buf:filepath buffer))
     :mode (let ((mode (base:buffer-mode buffer)))
             (if mode (base:mode-name mode) "fundamental"))
     :start (ignore-errors
             (base:buffer-document-position buffer start-line start-column))
     :end (ignore-errors
           (base:buffer-document-position buffer end-line end-column))
     :start-line start-line
     :start-column start-column
     :end-line end-line
     :end-column end-column)))

(defun kill-fragment (buffer unit direction)
  "这次 kill 会删掉的那段，作为 document-fragment（节点 + 注解 + 纯文本投影 + 来源）。

  必须在 DELETE 之前取：删除之后正文与装饰都已经动过，那段区间不再存在。来源让
  kill-ring 查看器能跳回这块缓冲区、这个模式和这个位置。"
  (let ((range (deletion-range buffer unit direction)))
    (when range
      (destructuring-bind (start-line start-column end-line end-column) range
        (base:buffer-fragment
         buffer start-line start-column end-line end-column
         :origin (kill-ring-origin-for-buffer buffer range))))))

(defun delete-document-range (buffer range)
  "删掉 RANGE（(起行 起列 止行 止列)），走 document 写路径。

  走 DOCUMENT-DELETE 而不是 EDIT:PERFORM：删除是 document 层的一次节点编辑，
  装饰平移由那一层统一做（跨 item 的单位也照做，不再像旧路径那样只处理单 item）。
  删完把点放回删除起点 —— 向后删除时旧路径也是这么做的。"
  (destructuring-bind (start-line start-column end-line end-column) range
    (let ((after
            (eikonal.document:document-delete
             buffer
             (eikonal.document:make-document-range
              (base:buffer-document-position buffer start-line start-column)
              (base:buffer-document-position buffer end-line end-column)))))
      (multiple-value-bind (line column)
          (base:document-position-buffer-location buffer after)
        (edit:move-cursor-to-line (edit:point buffer) line column)))))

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
  (base:check-buffer-writable buffer)
  (let* ((killp    (eq kill t))
         (object   (and (not killp)
                        (typep unit 'edit:item)
                        (item-at-point buffer))))
    ;; A focused object (a formula's structural editor) owns Backspace/Delete
    ;; while its item is at point; consuming the key even when it does nothing
    ;; keeps Backspace on a formula's root from deleting the whole formula.
    (when (and object (inline-object-delete object direction))
      (when eikonal.clim:*application-frame*
        (refresh-current-pane eikonal.clim:*application-frame*))
      (return-from com-delete (values)))
    (let* (;; 片段要在删除之前取：它带着节点（公式/图片/富文本）与注解。
         (fragment (and killp (kill-fragment buffer unit direction)))
         (range    (deletion-range buffer unit direction)))
    ;; T7：所有 DELETE 都走 document 区间；表达式单位没有节点区间时不做直写，
    ;; 避免命令层再出现第二条 Cluffer 写路径。
    (when range
      (delete-document-range buffer range))
    (when killp
      (when fragment
        (base:kill-ring-push
         fragment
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

(defun whitespace-item-p (item)
  (member item '(#\Space #\Tab) :test #'eql))
(defun delete-trailing-whitespace-document (buffer)
  "Remove spaces/tabs at the end of every line through DOCUMENT-DELETE."
  (let ((buffer buffer))
    (loop for line-number from (1- (eikonal.cluffer:line-count buffer)) downto 0
          do (let* ((line (eikonal.cluffer:find-line buffer line-number))
                    (length (eikonal.cluffer:item-count line))
                    (start length))
               (loop while (and (plusp start)
                                (whitespace-item-p
                                 (eikonal.cluffer:item-at-position line (1- start))))
                     do (decf start))
               (when (< start length)
                 (eikonal.document:document-delete
                  buffer
                  (eikonal.document:make-document-range
                   (base:buffer-document-position buffer line-number start)
                   (base:buffer-document-position buffer line-number length))))))))

(defun fixup-whitespace-document (buffer)
  "Collapse the whitespace around point to one space (unless at line start)."
  (let* ((point (edit:point buffer))
         (line-number (eikonal.cluffer:line-number point))
         (column (eikonal.cluffer:cursor-position point))
         (line (eikonal.cluffer:find-line buffer line-number))
         (length (eikonal.cluffer:item-count line))
         (left column)
         (right column))
    (loop while (and (plusp left)
                     (whitespace-item-p
                      (eikonal.cluffer:item-at-position line (1- left))))
          do (decf left))
    (loop while (and (< right length)
                     (whitespace-item-p
                      (eikonal.cluffer:item-at-position line right)))
          do (incf right))
    (when (< left right)
      (eikonal.document:document-delete
       buffer
       (eikonal.document:make-document-range
        (base:buffer-document-position buffer line-number left)
        (base:buffer-document-position buffer line-number right))))
    (if (plusp left)
        (progn
          (eikonal.document:document-insert
           buffer
           (base:buffer-document-position buffer line-number left)
           (list (eikonal.document:make-text-run " ")))
          (edit:move-cursor-to-line point line-number left))
        (edit:move-cursor-to-line point line-number 0))))

(defun delete-indentation-document (buffer)
  "Join the current line to the previous one, collapsing the join whitespace."
  (let* ((point (edit:point buffer))
         (line-number (eikonal.cluffer:line-number point))
         (column (eikonal.cluffer:cursor-position point)))
    (if (zerop line-number)
        ;; First line: only leading whitespace can go.
        (let* ((line (eikonal.cluffer:find-line buffer 0))
               (length (eikonal.cluffer:item-count line))
               (right 0))
          (loop while (and (< right length)
                           (whitespace-item-p
                            (eikonal.cluffer:item-at-position line right)))
                do (incf right))
          (when (plusp right)
            (eikonal.document:document-delete
             buffer
             (eikonal.document:make-document-range
              (eikonal.document:make-document-position 0 0)
              (base:buffer-document-position buffer 0 right))))
          (edit:move-cursor-to-line point 0 0))
        (let* ((previous-number (1- line-number))
               (previous (eikonal.cluffer:find-line buffer previous-number))
               (previous-length (eikonal.cluffer:item-count previous))
               (current (eikonal.cluffer:find-line buffer line-number))
               (current-length (eikonal.cluffer:item-count current))
               (left previous-length)
               (right 0))
          (loop while (and (plusp left)
                           (whitespace-item-p
                            (eikonal.cluffer:item-at-position previous (1- left))))
                do (decf left))
          (loop while (and (< right current-length)
                           (whitespace-item-p
                            (eikonal.cluffer:item-at-position current right)))
                do (incf right))
          (eikonal.document:document-delete
           buffer
           (eikonal.document:make-document-range
            (base:buffer-document-position buffer previous-number left)
            (base:buffer-document-position buffer line-number right)))
          ;; 合并后如果两侧都还有内容，补一个空格；点在空格前。
          (when (and (plusp left) (< right current-length))
            (eikonal.document:document-insert
             buffer
             (base:buffer-document-position buffer previous-number left)
             (list (eikonal.document:make-text-run " "))))
          (edit:move-cursor-to-line point previous-number left)))))

(define-delete-command com-delete-indentation ()
  (delete-indentation-document buffer))
(bind-key 'delete-table '(#\^ :meta) 'com-delete-indentation)

(define-delete-command com-delete-trailing-spaces ()
  (delete-trailing-whitespace-document buffer))

(define-delete-command com-fixup-whitespace ()
  (fixup-whitespace-document buffer))

