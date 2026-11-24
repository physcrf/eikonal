;;; 包列表的只读 document session 与命令表。
;;; 文本菜单见 PACKAGES-MENU.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 包列表的只读 document session（Phase G）
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-command-table package-document-table
  :inherit-from (document-surface-table global-table))

(defvar *package-menu-document-window* nil
  "最近打开的只读包列表 surface；还活着就复用。")

(defun package-menu-document-current-buffer (&optional
                                             (frame eikonal.clim:*application-frame*))
  (let ((session (and (typep frame 'document-editor)
                      (document-editor-session frame))))
    (let ((document (and session (eikonal.base:session-document session))))
      (and (typep document 'eikonal.base:buffer) document))))

(defun package-menu-document-current-name (&optional
                                           (frame eikonal.clim:*application-frame*))
  "读 surface 光标所在行对应的包名（第一行是表头，给 NIL）。"
  (let* ((buffer (package-menu-document-current-buffer frame))
         (session (and buffer (document-editor-session frame)))
         (pane (and session (document-surface-pane-of-frame frame))))
    (when (and buffer session pane)
      (let ((caret (document-surface-caret pane)))
        (multiple-value-bind (line column)
            (eikonal.base:document-position-line-column buffer caret)
          (declare (ignore column))
          (let ((index (1- line))
                (names (package-menu-names buffer)))
            (and (>= index 0) (< index (length names))
                 (nth index names))))))))

(defun package-menu-document-refresh (&optional
                                      (frame eikonal.clim:*application-frame*))
  (let ((buffer (package-menu-document-current-buffer frame)))
    (when (and buffer (document-surface-pane-of-frame frame))
      (document-surface-refresh frame)))
  frame)

(defun package-menu-document-mark (mark
                                   &optional (frame eikonal.clim:*application-frame*))
  (let* ((buffer (package-menu-document-current-buffer frame))
         (name (package-menu-document-current-name frame)))
    (unless name
      (package-menu-message "这一行不是包")
      (return-from package-menu-document-mark nil))
    (setf (gethash name (package-menu-marks buffer)) mark)
    (package-menu-render buffer)
    (package-menu-document-refresh frame)
    (package-menu-message "~a 标记为 ~a"
                          name (string-downcase (string mark)))
    name))

(defun package-menu-document-all-upgrades (&optional
                                           (frame eikonal.clim:*application-frame*))
  (let ((buffer (package-menu-document-current-buffer frame)))
    (when buffer
      (package-menu-mark-all-upgrades buffer)
      (package-menu-document-refresh frame))))

(defun package-menu-document-unmark (&optional
                                     (frame eikonal.clim:*application-frame*))
  (let* ((buffer (package-menu-document-current-buffer frame))
         (name (package-menu-document-current-name frame)))
    (when name
      (remhash name (package-menu-marks buffer))
      (package-menu-render buffer)
      (package-menu-document-refresh frame)
      (package-menu-message "已取消 ~a 的标记" name))))

(defun package-menu-document-execute (&optional
                                      (frame eikonal.clim:*application-frame*))
  (let ((buffer (package-menu-document-current-buffer frame)))
    (when buffer
      (package-menu-execute-current buffer)
      (package-menu-document-refresh frame))))

(defun package-menu-document-refresh-contents
    (&optional (frame eikonal.clim:*application-frame*))
  (let ((buffer (package-menu-document-current-buffer frame)))
    (when buffer
      (package-menu-refresh-current buffer)
      (package-menu-document-refresh frame))))

(defun package-menu-document-describe
    (&optional (frame eikonal.clim:*application-frame*))
  (let* ((buffer (package-menu-document-current-buffer frame))
         (name (package-menu-document-current-name frame)))
    (if name
        (describe-package-window name)
        (package-menu-message "这一行不是包"))))

(defun package-menu-document-quit
    (&optional (frame eikonal.clim:*application-frame*))
  (when (typep frame 'document-editor)
    (with-noted-errors () (eikonal.clim:frame-exit frame))))

(defun package-menu-show-document (&optional
                                   (frame eikonal.clim:*application-frame*))
  "把包列表开成只读 document session；行级标记仍作用于同一个 *Packages* 缓冲区。"
  (let ((window *package-menu-document-window*))
    (if (and window
             (member (eikonal.clim:frame-state window) '(:enabled :shrunk)))
        (progn
          (with-noted-errors () (eikonal.clim:raise-frame window))
          (package-menu-document-refresh window)
          window)
        (let* ((buffer (ensure-package-menu-buffer frame))
               (new (progn
                      (package-menu-render buffer)
                      (open-read-only-document-session
                       buffer :title "*Packages*"
                              :command-table 'package-document-table))))
          (setf *package-menu-document-window* new)
          (package-menu-message
           "包列表：i 安装 · d 删除 · U 全部升级 · u 取消标记 · x 执行 · g 刷新 · RET 描述 · q 退出")
          new))))

(defun package-menu-show (&optional (frame eikonal.clim:*application-frame*))
  "默认包菜单：只读 document session（Phase G）；行视图用 PACKAGE-MENU-SHOW-LINE。"
  (package-menu-show-document frame))

(eikonal.editor.base:define-internal-command
    (com-package-document-install
     :name "Package document install"
     :command-table package-document-table)
    ()
  (package-menu-document-mark :install))

(eikonal.editor.base:define-internal-command
    (com-package-document-delete
     :name "Package document delete"
     :command-table package-document-table)
    ()
  (package-menu-document-mark :delete))

(eikonal.editor.base:define-internal-command
    (com-package-document-mark-upgrades
     :name "Package document mark upgrades"
     :command-table package-document-table)
    ()
  (package-menu-document-all-upgrades))

(eikonal.editor.base:define-internal-command
    (com-package-document-unmark
     :name "Package document unmark"
     :command-table package-document-table)
    ()
  (package-menu-document-unmark))

(eikonal.editor.base:define-internal-command
    (com-package-document-execute
     :name "Package document execute"
     :command-table package-document-table)
    ()
  (package-menu-document-execute))

(eikonal.editor.base:define-internal-command
    (com-package-document-refresh
     :name "Package document refresh"
     :command-table package-document-table)
    ()
  (package-menu-document-refresh-contents))

(eikonal.editor.base:define-internal-command
    (com-package-document-describe
     :name "Package document describe"
     :command-table package-document-table)
    ()
  (package-menu-document-describe))

(eikonal.editor.base:define-internal-command
    (com-package-document-quit
     :name "Package document quit"
     :command-table package-document-table)
    ()
  (package-menu-document-quit))

(bind-key 'package-document-table '(#\i) 'com-package-document-install)
(bind-key 'package-document-table '(#\d) 'com-package-document-delete)
(bind-key 'package-document-table '(#\U) 'com-package-document-mark-upgrades)
(bind-key 'package-document-table '(#\u) 'com-package-document-unmark)
(bind-key 'package-document-table '(#\x) 'com-package-document-execute)
(bind-key 'package-document-table '(#\g) 'com-package-document-refresh)
(bind-key 'package-document-table '(#\Return) 'com-package-document-describe)
(bind-key 'package-document-table '(#\q) 'com-package-document-quit)

