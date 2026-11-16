;;; 复制、yank、append-next-kill 与系统剪贴板。
;;; 删除/kill 区间见 DELETE-TABLE.LISP。
(cl:in-package #:eikonal.editor.base)

;; YANK-SOURCE-FRAGMENT 定义在本文件末尾（系统剪贴板那一节）；C-Y 先用它。
(declaim (ftype (function () t) yank-source-fragment))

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
  (let ((fragment (yank-source-fragment)))
    (if (null fragment)
        (mini:display-message "Kill ring 和系统剪贴板都是空的")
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

(defvar *clipboard-text-provider* nil
  "测试/审计用：非 NIL 时从这里取「系统剪贴板文本」，不碰真窗口。

生产路径为 NIL，走 CLIM 的 REQUEST-SELECTION。C-y 与 C-M-y 都经过
REQUEST-CLIPBOARD-TEXT，所以审计只绑这个变量就能验「外部复制 → 编辑器粘贴」。")

(defun publish-clipboard-text (text)
  "把 TEXT 发布到窗口系统的 :CLIPBOARD，成功返回 TEXT，没窗口/失败给 NIL。

只有 CLIM 的 SDL2 后端把 :CLIPBOARD 映射到真剪贴板；没有窗口（审计、REPL）时
*APPLICATION-FRAME* 是 NIL，直接跳过。失败只记一行：剪贴板坏掉不该让 C-w/C-y
在编辑器里失败。"
  (let ((frame (and (boundp 'eikonal.clim:*application-frame*)
                    eikonal.clim:*application-frame*)))
    (when (and frame (typep frame 'eikonal))
      (when (with-noted-errors ("publish-clipboard-text")
              (clime:publish-selection (eikonal.clim:frame-top-level-sheet frame)
                                       :clipboard text 'string))
        text))))

(defun publish-kill-ring-text (text)
  "kill ring 变更钩子：把环顶 TEXT 发布到系统剪贴板。"
  (publish-clipboard-text text))

(base:add-hook 'base:kill-ring-changed-hook #'publish-kill-ring-text)

(defun request-clipboard-text (&key (timeout 1))
  "从窗口系统的 :CLIPBOARD 请求纯文本；没有窗口/没有文本时返回 NIL。

  只有 CLIM 的 SDL2 后端把 :CLIPBOARD 映射到真剪贴板；审计/REPL 里没有 frame，
  直接返回 NIL。请求失败只记一行：剪贴板坏掉不该把命令弄挂。"
  (if *clipboard-text-provider*
      (funcall *clipboard-text-provider*)
      (let ((frame (and (boundp 'eikonal.clim:*application-frame*)
                        eikonal.clim:*application-frame*)))
        (when (and frame (typep frame 'eikonal))
          (with-noted-errors ("request-clipboard-text")
            (multiple-value-bind (value format)
                (clime:request-selection (eikonal.clim:frame-top-level-sheet frame)
                                         :clipboard 'string :timeout timeout
                                         :errorp nil)
              (declare (ignore format))
              (when (stringp value) value)))))))

(defun yank-source-fragment ()
  "C-y 的片段来源：系统剪贴板里有「环顶没有」的新文本就先用它。

用户 2026-11-17：在别的程序里复制一段，回编辑器按 C-y 应该粘上它 —— 以前 C-y
只读 kill ring，系统剪贴板完全没接上。环顶与剪贴板相同（自己刚复制的）时仍走环，
保持 M-y 的语义。"
  (let ((text (request-clipboard-text)))
    (if (and text
             (plusp (length text))
             (not (equal text (base:kill-ring-current-text))))
        (base::kill-ring-fragment-of text)
        (base:kill-ring-current))))

(declaim (ftype (function (t) t) paste-text-at-caret))
(define-delete-command com-paste-clipboard ()
  "把系统剪贴板里的纯文本插到当前光标处（C-M-y）。

surface（tree / buffer）优先：以前只走 INSERT-CHARACTERS + CURRENT-BUFFER，
Markdown 文档里 current-buffer 是 NIL，命令静默什么都不做（用户 2026-11-17 报
「粘不进编辑器」）。"
  (let ((text (request-clipboard-text)))
    (cond
      ((or (null text) (zerop (length text)))
       (mini:display-message "系统剪贴板里没有文本"))
      ((paste-text-at-caret text)
       (mini:display-message "从系统剪贴板粘贴了 ~d 个字符" (length text)))
      (t
       (mini:display-message "光标不在可编辑的正文里")))))
