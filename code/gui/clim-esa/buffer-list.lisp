;;; 缓冲区清单（M-x list-buffers / C-x C-b）：一次性整页窗口，列出当前 frame 的
;;; 全部缓冲区，RET 切过去，g 刷新，q 关闭。
;;;
;;; 和 `*Chats*` 一样是「临时窗口」：打开时把聊天列收起来，关掉还原布局并销毁这份
;;; 缓冲区；光标用方向键移，不靠鼠标。清单本身只读。
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-command-table buffer-list-table
  :inherit-from (document-surface-table))

;; DEFINE-MODE 的 :COMMAND-TABLE 是符号求值后再引用；给它一个同名变量。
(defparameter buffer-list-table 'buffer-list-table)

(base:define-mode buffer-list-mode
    (:description "Buffer list"
     :documentation
     "缓冲区清单：RET 切到光标那条 · g 刷新 · q 关闭。只读，一次性整页窗口。"
     :lighter "Buffers"
     :priority 10
     :command-table buffer-list-table)
  nil)

(defun buffer-list-buffer-p (buffer)
  (eq (with-noted-errors () (base:buffer-mode buffer)) buffer-list-mode))

(defun find-buffer-list-buffer (&optional (frame eikonal.clim:*application-frame*))
  (and frame
       (typep frame 'eikonal)
       (find-if #'buffer-list-buffer-p (eikonal.clim.esa.frame:buffers frame))))

(defun ensure-buffer-list-buffer (&optional (frame eikonal.clim:*application-frame*))
  "拿 `*Buffers*` 缓冲区（没有就造一个）：只读、`buffer-list-mode`。"
  (or (find-buffer-list-buffer frame)
      (let ((buffer (base:make-text-buffer-from-string "")))
        (setf (eikonal.clim.esa.utils:name buffer)
              (unique-buffer-name frame "*Buffers*"))
        (set-buffer-mode buffer buffer-list-mode nil)
        (base:enable-minor-mode buffer base:read-only-mode)
        buffer)))

(defun buffer-list-entries (frame)
  "清单条目：`(行文本 . 缓冲区)`；排除聊天输入框和清单自己。"
  (let ((current (with-noted-errors () (eikonal.editor.chat:editor-page-buffer frame))))
    (loop for buffer in (eikonal.clim.esa.frame:buffers frame)
          for name = (with-noted-errors () (eikonal.clim.esa.utils:name buffer))
          for path = (with-noted-errors () (buffer-filepath buffer))
          for modified = (with-noted-errors () (base:buffer-modified-p buffer))
          unless (or (eq buffer (frame-chat-input-buffer frame))
                     (buffer-list-buffer-p buffer))
            collect (cons (format nil "~c ~a~@[  ~a~]~:[~;  (modified)~]"
                                  (if (eq buffer current) #\* #\Space)
                                  (or name "(unnamed)")
                                  (and path (namestring path))
                                  modified)
                          buffer))))

(defun buffer-list-render (buffer frame)
  "按当前 frame 重画 BUFFER；光标尽量留在原来的行。"
  (let* ((row (max 0 (or (current-line-number buffer) 0)))
         (entries (buffer-list-entries frame))
         (text (with-output-to-string (out)
                 (dolist (entry entries)
                   (write-string (car entry) out)
                   (terpri out)))))
    (let ((base:*allow-read-only-edit* t))
      (eikonal.editor.chat:replace-buffer-text buffer text :record-undo-p nil))
    (setf (base:buffer-local-value buffer :buffer-list-entries)
          (mapcar #'cdr entries))
    (let ((point (edit:point buffer)))
      (edit:move-cursor-to-line point
                                (min row (max 0 (1- (length entries))))
                                0))
    buffer))

(defun buffer-list-entry-at-point (buffer)
  "光标那一行对应的缓冲区；表头/空行给 NIL。"
  (let* ((line (max 0 (or (current-line-number buffer) 0)))
         (entries (base:buffer-local-value buffer :buffer-list-entries)))
    (nth line entries)))

(defun buffer-list-show (&optional (frame eikonal.clim:*application-frame*))
  "打开缓冲区清单；返回清单缓冲区，frame 不对给 NIL。"
  (unless (typep frame 'eikonal)
    (return-from buffer-list-show nil))
  (let ((buffer (ensure-buffer-list-buffer frame)))
    (buffer-list-render buffer frame)
    (open-temporary-window buffer frame)
    (display-message "缓冲区清单：RET 切换 · g 刷新 · q 关闭")
    buffer))

;;; ---------------------------------------------------------------------------
;;; 命令与键位
;;; ---------------------------------------------------------------------------

(define-internal-command (com-buffer-list-open
                          :name "Open buffer at point"
                          :command-table buffer-list-table)
    ()
  "RET：切到光标那条缓冲区，并关掉清单窗口。"
  (let* ((frame eikonal.clim:*application-frame*)
         ;; 用主 surface 的页面，不用 CURRENT-BUFFER：后者跟焦点走，临时窗口刚开时
         ;; 焦点/动态实例未必已经落到清单上。
         (list-buffer (or (eikonal.editor.chat:editor-page-buffer frame) (current-buffer)))
         (target (and list-buffer (buffer-list-entry-at-point list-buffer))))
    (cond
      ((null target)
       (display-message "这一行不是缓冲区。"))
      (t
       (close-temporary-window list-buffer frame)
       (show-buffer target frame)
       (display-message "~a" (eikonal.clim.esa.utils:name target))))))

(define-internal-command (com-buffer-list-refresh
                          :name "Refresh buffer list"
                          :command-table buffer-list-table)
    ()
  "g：按当前 frame 重画清单。"
  (let ((buffer (or (eikonal.editor.chat:editor-page-buffer eikonal.clim:*application-frame*)
                    (current-buffer)))
        (frame eikonal.clim:*application-frame*))
    (when buffer
      (buffer-list-render buffer frame))))

(define-internal-command (com-buffer-list-quit
                          :name "Quit buffer list"
                          :command-table buffer-list-table)
    ()
  "q：关掉清单窗口并销毁这份缓冲区。"
  (let ((buffer (or (eikonal.editor.chat:editor-page-buffer eikonal.clim:*application-frame*)
                    (current-buffer)))
        (frame eikonal.clim:*application-frame*))
    (when buffer
      (close-temporary-window buffer frame))))

(define-internal-command (com-list-buffers
                          :name "List all buffers"
                          :command-table global-table)
    ()
  "打开缓冲区清单（M-x list-buffers / C-x C-b）。"
  (unless (buffer-list-show)
    (display-message "现在没有可列的缓冲区。")))

(define-user-command (list-buffers :from com-list-buffers
                                   :name "List all buffers"
                                   :command-table global-table)
    ()
  "用户入口：列出当前 frame 的全部缓冲区。")

;;; C-x C-b 是 Emacs 的老位置；C-x b 已经是按名字切缓冲区（buffers.lisp）。
(set-key 'list-buffers 'global-table '((#\x :control) (#\b :control)))

(bind-key 'buffer-list-table '(#\Return) 'com-buffer-list-open)
(bind-key 'buffer-list-table '(:return) 'com-buffer-list-open)
(bind-key 'buffer-list-table '(#\g) 'com-buffer-list-refresh)
(bind-key 'buffer-list-table '(#\q) 'com-buffer-list-quit)
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
