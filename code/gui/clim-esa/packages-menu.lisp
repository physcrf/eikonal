;;; 包菜单：可标记的批量操作与渲染辅助。
;;; 高层命令见 PACKAGES.LISP，菜单命令见 PACKAGES-MENU-COMMANDS.LISP。
(cl:in-package #:eikonal.editor.base)

;;; ---------------------------------------------------------------------------
;;; 包菜单：可标记的批量操作（M-x list-packages）
;;; ---------------------------------------------------------------------------
;;;
;;; document 列表只能看；批量升级/删除需要“当前行 + 标记”。这里用普通文本缓冲区
;;; + package-menu-mode：i 标记安装、d 标记删除、U 标记全部可升级、u 取消当前标记、
;;; x 执行、g 刷新、RET 描述、q 退出。标记只存在缓冲区本地，不写盘。

(defvar *package-menu-message-function* #'mini:display-message
  "包菜单的提示出口；审计可以绑一个收集器，不依赖 frame。")

(defun package-menu-message (control &rest arguments)
  (apply *package-menu-message-function* control arguments))

(eikonal.clim:define-command-table package-menu-table
  :inherit-from (global-table))

;; DEFINE-COMMAND 的 :COMMAND-TABLE 参数是符号求值后再被引用；给命令表一个同名变量。
(defparameter package-menu-table 'package-menu-table)

(base:define-mode package-menu-mode
    (:description "Package menu"
     :lighter "Packages"
     :priority 10
     :command-table package-menu-table)
  nil)

(defun package-menu-buffer-p (buffer)
  (eq (ignore-errors (base:buffer-mode buffer)) package-menu-mode))

(defun find-package-menu-buffer (&optional (frame eikonal.clim:*application-frame*))
  (and frame
       (typep frame 'eikonal)
       (find-if #'package-menu-buffer-p (frame:buffers frame))))

(defun package-menu-marks (buffer)
  (or (base:buffer-local-value buffer :package-menu-marks)
      (setf (base:buffer-local-value buffer :package-menu-marks)
            (make-hash-table :test #'equalp))))

(defun package-menu-names (buffer)
  (base:buffer-local-value buffer :package-menu-names '()))

(defun package-menu-mark-label (mark)
  (case mark
    (:install "i")
    (:delete "d")
    (:upgrade "U")
    (otherwise " ")))

(defun package-menu-lines (buffer)
  "返回 (LINES . NAMES)；LINES 第一行是表头，NAMES 与后续行一一对应。"
  (let* ((summaries (package-manager-call "PACKAGE-SUMMARY-LINES"))
         (names (package-manager-call "PACKAGE-NAMES"))
         (marks (package-menu-marks buffer))
         (header (or (first summaries) "Name"))
         (lines (list (format nil "  ~a" header))))
    (loop for name in names
          for summary in (rest summaries)
          do (push (format nil "~a ~a"
                           (package-menu-mark-label (gethash name marks))
                           summary)
                   lines))
    (cons (nreverse lines) names)))

(defun package-status-face (status)
  "包状态 → 主题 face；包列表只经 rich-text 解析颜色。"
  (cond ((string= status "newer") :warning)
        ((string= status "installed") :success)
        ((string= status "builtin") :shadow)
        ((string= status "available") :link)
        (t :error)))

(defun package-menu-render (buffer)
  "按当前归档/安装状态和标记重画 BUFFER；保留光标所在行。"
  (let* ((line (max 0 (min (1- (max 1 (length (package-menu-names buffer))))
                           (1- (max 1 (current-line-number buffer))))))
         (pair (package-menu-lines buffer))
         (lines (car pair))
         (names (cdr pair))
         (text (with-output-to-string (out)
                 (dolist (item lines)
                   (write-string item out)
                   (terpri out)))))
    (base:with-undo-suppressed
      (let ((base:*allow-read-only-edit* t)
            (cursor (edit:point buffer)))
        (erase-buffer-document buffer)
        (base:clear-decorations buffer)
        (insert-characters buffer cursor text)
        (edit:move-cursor-to-line cursor (min line (max 0 (1- (length lines)))) 0)
        ;; 内容样式走 rich-text 的 content face：表头加粗，状态列按状态着色；
        ;; 不在这里另造 :ink/:text-style 表。
        (loop for item in lines
              for index from 0
              do (if (zerop index)
                     (when (plusp (length item))
                       (base:add-decoration
                        buffer index 0 index (length item)
                        (list :text-style
                              (eikonal.rich-text:content-face-text-style
                               :strong))))
                     (let* ((name (nth (1- index) names))
                            (status (and name
                                         (ignore-errors
                                           (package-manager-call
                                            "PACKAGE-STATUS-STRING" name))))
                            (start (and status (search status item))))
                       (when start
                         (base:add-decoration
                          buffer index start index (+ start (length status))
                          (list :ink
                                (eikonal.rich-text:content-face-ink
                                 (package-status-face status)
                                 eikonal.clim:+black+)))))))
        (eikonal.document:document-clear-undo-history buffer)
        (base:note-buffer-saved buffer)))
    (setf (base:buffer-local-value buffer :package-menu-names) names)
    buffer))

(defun ensure-package-menu-buffer (&optional (frame eikonal.clim:*application-frame*))
  (or (find-package-menu-buffer frame)
      (let ((buffer (base:make-text-buffer-from-string "")))
        (setf (utils:name buffer) (unique-buffer-name frame "*Packages*"))
        (set-buffer-mode buffer package-menu-mode nil)
        (base:enable-minor-mode buffer base:read-only-mode)
        buffer)))

(defun package-menu-show-line (&optional (frame eikonal.clim:*application-frame*))
  "旧的包菜单行视图；保留作 fallback。"
  (let ((buffer (ensure-package-menu-buffer frame)))
    (package-menu-render buffer)
    (show-buffer buffer frame)
    (package-menu-message
     "包菜单（行视图）：i 安装 · d 删除 · U 全部升级 · u 取消标记 · x 执行 · g 刷新 · RET 描述 · q 退出")
    buffer))

(defun package-menu-current-name (&optional (buffer (current-buffer)))
  (let* ((line (current-line-number buffer))
         (names (package-menu-names buffer))
         (index (and line (1- line))))
    (and index (>= index 0) (< index (length names))
         (nth index names))))

(defun package-menu-mark (mark &optional (buffer (current-buffer)))
  (let ((name (package-menu-current-name buffer)))
    (unless name
      (package-menu-message "这一行不是包")
      (return-from package-menu-mark nil))
    (setf (gethash name (package-menu-marks buffer)) mark)
    (package-menu-render buffer)
    (package-menu-message "~a 标记为 ~a"
                          name (string-downcase (string mark)))
    name))

(defun package-menu-unmark-current (&optional (buffer (current-buffer)))
  (let ((name (package-menu-current-name buffer)))
    (when name
      (remhash name (package-menu-marks buffer))
      (package-menu-render buffer)
      (package-menu-message "已取消 ~a 的标记" name))
    name))

(defun package-menu-mark-all-upgrades (&optional (buffer (current-buffer)))
  (let ((marks (package-menu-marks buffer))
        (count 0))
    (dolist (name (package-menu-names buffer))
      (let* ((package (find-package "EIKONAL.PACKAGE"))
             (symbol (and package (find-symbol "PACKAGE-STATUS-STRING" package))))
        (when (and symbol
                   (string= "newer" (funcall symbol name)))
          (setf (gethash name marks) :upgrade)
          (incf count))))
    (package-menu-render buffer)
    (package-menu-message "标记了 ~d 个可升级包" count)
    count))

(defun package-menu-refresh-current (&optional (buffer (current-buffer)))
  (package-manager-call "PACKAGE-REFRESH-CONTENTS")
  (package-menu-render buffer)
  (package-menu-message "包归档已刷新")
  buffer)

(defun package-menu-execute-current (&optional (buffer (current-buffer)))
  "执行 BUFFER 里的标记：先安装/升级，再删除；逐条报告错误并继续。"
  (let ((marks (package-menu-marks buffer))
        (done 0)
        (failed 0)
        (errors '()))
    (flet ((run (name mark)
             (handler-case
                 (progn
                   (case mark
                     (:install (package-manager-call "PACKAGE-INSTALL" name))
                     (:upgrade (package-manager-call "PACKAGE-UPGRADE" name))
                     (:delete (package-manager-call "PACKAGE-DELETE" name)))
                   (incf done))
               (error (condition)
                 (incf failed)
                 (push (format nil "~a: ~a" name condition) errors)))))
      ;; 安装/升级在前，删除在后，避免先删掉本次依赖。
      (dolist (mark '(:install :upgrade :delete))
        (dolist (name (sort (loop for name being the hash-keys of marks
                                  when (eq (gethash name marks) mark)
                                    collect name)
                            #'string-lessp))
          (run name mark))))
    (clrhash marks)
    (package-manager-call "PACKAGE-REFRESH-CONTENTS")
    (package-menu-render buffer)
    (if errors
        (package-menu-message "执行完成：成功 ~d，失败 ~d；~{~a~^; ~}"
                              done failed (subseq errors 0 (min 3 (length errors))))
        (package-menu-message "执行完成：成功 ~d 个" done))
    (values done failed)))

(defun package-menu-describe-current (&optional (buffer (current-buffer)))
  (let ((name (package-menu-current-name buffer)))
    (if name
        (describe-package-window name)
        (package-menu-message "这一行不是包"))))

(defun package-menu-quit-current (&optional (buffer (current-buffer)))
  (close-buffer buffer)
  (package-menu-message "包菜单已关闭"))

