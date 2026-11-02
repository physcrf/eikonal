;;; 复制、yank、append-next-kill 与系统剪贴板。
;;; 删除/kill 区间见 DELETE-TABLE.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 复制与粘贴
;;; ---------------------------------------------------------------------------

(define-delete-command com-copy ()
  (let ((fragment (kill-fragment buffer edit:region :forward)))
    (edit:perform buffer 'edit:copy edit:region :forward)
    ;; COPY 每次新开一条 insertion-stack entry（见 TEXT-EDITING 的 COPYING.LISP），
    ;; 所以环顶就是这一次复制的正文，不会把上一次 M-w 连进来。
    (when fragment
      (base:kill-ring-push fragment))))
(bind-key 'delete-table '(#\w :meta) 'com-copy)

(defun yank-fragment (buffer fragment)
  "把 FRAGMENT 插到 BUFFER 的点上，记下范围给 YANK-POP；返回插入后的点。"
  (multiple-value-bind (start end) (base:insert-fragment buffer fragment)
    (base:kill-ring-note-yank buffer start end)
    (edit:point buffer)))

(defun delete-last-yank (buffer start end)
  "删掉 BUFFER 里 START..END 那一段（YANK-POP 换正文前），点回到 START。

走 DELETE-DOCUMENT-RANGE：装饰平移与只读检查由 document 层做，点会落在删除起点。
"
  (let ((site (edit:site buffer)))
    (unless (edit:mark site)
      (setf (edit:mark site) (edit:clone-cursor (edit:point buffer))))
    (setf (edit:mark-active-p site) t)
    (delete-document-range buffer (list (car start) (cdr start) (car end) (cdr end)))
    (base:kill-ring-clear-yank)))

(define-delete-command com-yank ()
  (base:kill-ring-reset-index)
  (let ((fragment (base:kill-ring-current)))
    (if (null fragment)
        (mini:display-message "Kill ring 是空的")
        (yank-fragment buffer fragment))))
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
           (let ((fragment (base:kill-ring-rotate)))
             (if (null fragment)
                 (mini:display-message "没有更早的 kill 了")
                 (progn
                   (delete-last-yank buffer start end)
                   (yank-fragment buffer fragment))))))))
(bind-key 'delete-table '(#\y :meta) 'com-yank-pop)

(define-delete-command com-append-next-kill ()
  (setf base:*kill-ring-append-next* t)
  (mini:display-message "下一次 kill 会接到环顶"))
;; Emacs 把它绑在 C-M-w；这里那个手势已经是 COM-CLOSE-BUFFER（见 BUFFER-SWITCH.LISP），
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

(defun request-clipboard-text ()
  "从窗口系统的 :CLIPBOARD 请求纯文本；没有窗口/没有文本时返回 NIL。

  只有 CLIM 的 SDL2 后端把 :CLIPBOARD 映射到真剪贴板；审计/REPL 里没有 frame，
  直接返回 NIL。请求失败只丢错误：剪贴板坏掉不该让命令把编辑器弄挂。"
  (let ((frame (and (boundp 'eikonal.clim:*application-frame*)
                    eikonal.clim:*application-frame*)))
    (when (and frame (typep frame 'eikonal))
      (ignore-errors
        (multiple-value-bind (value format)
            (clime:request-selection (eikonal.clim:frame-top-level-sheet frame)
                                     :clipboard 'string :timeout 1 :errorp nil)
          (declare (ignore format))
          (when (stringp value) value))))))

(define-delete-command com-paste-clipboard ()
  "把系统剪贴板里的纯文本插到点上（C-M-y）。"
  (let ((text (request-clipboard-text)))
    (if (null text)
        (mini:display-message "系统剪贴板里没有文本")
        (progn
          (insert-characters buffer (edit:point buffer) text)
          (mini:display-message "从系统剪贴板粘贴了 ~d 个字符" (length text))))))
