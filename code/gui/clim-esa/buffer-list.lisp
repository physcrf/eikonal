;;; 标签清单（M-x list-tabs / C-x C-b）：一次性整页窗口，列出当前 frame 的全部标签
;;; （buffer 与 tree/builder 页面），RET 切过去，g 刷新，q 关闭。
;;;
;;; 和 `*Chats*` 一样是「临时窗口」：打开时把聊天列收起来，关掉还原布局并销毁这份
;;; 缓冲区；光标用方向键移，不靠鼠标。清单本身只读。
(cl:in-package #:eikonal.editor.base)

(eikonal.clim:define-command-table buffer-list-table
  :inherit-from (document-surface-table))

;; DEFINE-MODE 的 :COMMAND-TABLE 是符号求值后再引用；给它一个同名变量。
(defparameter buffer-list-table 'buffer-list-table)

(base:define-mode buffer-list-mode
    (:description "Tab list"
     :documentation
     "标签清单：RET 切到光标那条 · g 刷新 · q 关闭。只读，一次性整页窗口。"
     :lighter "Tabs"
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
  "拿 `*Tabs*` 缓冲区（没有就造一个）：只读、`buffer-list-mode`。"
  (or (find-buffer-list-buffer frame)
      (let ((buffer (base:make-text-buffer-from-string "")))
        (setf (eikonal.clim.esa.utils:name buffer)
              (unique-buffer-name frame "*Tabs*"))
        (set-buffer-mode buffer buffer-list-mode nil)
        (base:enable-minor-mode buffer base:read-only-mode)
        buffer)))

(defun buffer-list-entries (frame)
  "清单条目：`(行文本 . 标签)`，按 frame 标签表顺序；临时页不是标签。"
  ;; 清单自己显示成临时页，活动 session 已不是标签；当前标记退到标签历史第一项
  ;; （打开清单前的那张），不会把清单自己当当前页。
  (let ((current (or (frame-current-tab frame)
                     (first (frame-tab-history frame)))))
    (loop for tab in (frame-tabs frame)
          for index from 1
          collect (cons (format nil "~c ~2d  ~a  [~a]~@[  ~a~]~:[~;  (modified)~]"
                                (if (eq tab current) #\* #\Space)
                                index
                                (tab-title tab)
                                (tab-kind-label tab)
                                (tab-path-for-display tab)
                                (tab-modified-p tab))
                        tab))))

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
    (setf (base:buffer-local-value buffer :tab-list-entries)
          (mapcar #'cdr entries))
    (let ((point (edit:point buffer)))
      (edit:move-cursor-to-line point
                                (min row (max 0 (1- (length entries))))
                                0))
    buffer))

(defun buffer-list-entry-at-point (buffer)
  "光标那一行对应的标签；表头/空行给 NIL。"
  (let* ((line (max 0 (or (current-line-number buffer) 0)))
         (entries (base:buffer-local-value buffer :tab-list-entries)))
    (nth line entries)))

(defun buffer-list-show (&optional (frame eikonal.clim:*application-frame*))
  "打开标签清单；返回清单缓冲区，frame 不对给 NIL。"
  (unless (typep frame 'eikonal)
    (return-from buffer-list-show nil))
  (let ((buffer (ensure-buffer-list-buffer frame)))
    (buffer-list-render buffer frame)
    (open-temporary-window buffer frame)
    (display-message "标签清单：RET 切换 · g 刷新 · q 关闭")
    buffer))

;;; ---------------------------------------------------------------------------
;;; 命令与键位
;;; ---------------------------------------------------------------------------

(define-internal-command (com-buffer-list-open
                          :name "Open tab at point"
                          :command-table buffer-list-table)
    ()
  "RET：切到光标那条标签，并关掉清单窗口。"
  (let* ((frame eikonal.clim:*application-frame*)
         ;; 用主 surface 的页面，不用 CURRENT-BUFFER：后者跟焦点走，临时窗口刚开时
         ;; 焦点/动态实例未必已经落到清单上。
         (list-buffer (or (eikonal.editor.chat:editor-page-buffer frame) (current-buffer)))
         (target (and list-buffer (buffer-list-entry-at-point list-buffer))))
    (cond
      ((null target)
       (display-message "这一行不是标签。"))
      (t
       ;; SHOW-TAB 会先走临时页的关闭/还原路径，再把目标标签装回活动编辑窗格。
       (show-tab target frame :ensure-editor-visible t)
       (display-message "~a" (tab-title target))))))

(define-internal-command (com-buffer-list-refresh
                          :name "Refresh tab list"
                          :command-table buffer-list-table)
    ()
  "g：按当前 frame 重画清单。"
  (let ((buffer (or (eikonal.editor.chat:editor-page-buffer eikonal.clim:*application-frame*)
                    (current-buffer)))
        (frame eikonal.clim:*application-frame*))
    (when buffer
      (buffer-list-render buffer frame))))

(define-internal-command (com-buffer-list-quit
                          :name "Quit tab list"
                          :command-table buffer-list-table)
    ()
  "q：关掉清单窗口并销毁这份缓冲区。"
  (let ((buffer (or (eikonal.editor.chat:editor-page-buffer eikonal.clim:*application-frame*)
                    (current-buffer)))
        (frame eikonal.clim:*application-frame*))
    (when buffer
      (close-temporary-window buffer frame))))

(define-internal-command (com-list-tabs
                          :name "List tabs"
                          :command-table global-table)
    ()
  "打开标签清单（M-x list-tabs / C-x C-b）。"
  (unless (buffer-list-show)
    (display-message "现在没有可列的标签。")))

(define-user-command (list-tabs :from com-list-tabs
                                   :name "List tabs"
                                   :command-table global-table)
    ()
  "用户入口：列出当前 frame 的全部标签。")

;;; C-x C-b 是 Emacs 的老位置；C-x b 已经按名字切标签（buffers.lisp）。
(set-key 'list-tabs 'global-table '((#\x :control) (#\b :control)))

(bind-key 'buffer-list-table '(#\Return) 'com-buffer-list-open)
(bind-key 'buffer-list-table '(:return) 'com-buffer-list-open)
(bind-key 'buffer-list-table '(#\g) 'com-buffer-list-refresh)
(bind-key 'buffer-list-table '(#\q) 'com-buffer-list-quit)
;;; FM1-LEGACY: direct caret/point writes remain; see dev/cursor-writes.json.
