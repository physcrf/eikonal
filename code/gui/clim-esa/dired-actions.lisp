;;; 标记、删除/复制/改名/建目录与 dired 用户入口。
;;; session/导航/排序见 DIRED.LISP。
(cl:in-package #:eikonal.editor.base)

(defun dired-set-mark-at-point (frame mark &key (move t))
  "给当前条目打 MARK（NIL 表示清除），可选移到下一条。"
  (let* ((dired (dired-current))
         (entry (dired-current-entry)))
    (when (and dired entry)
      (let ((marks (dired-document-marks dired))
            (name (dired-entry-name entry)))
        (if mark
            (setf (gethash name marks) mark)
            (remhash name marks))
        (dired-rebuild frame)
        (when move
          (dired-move-to-entry frame 1))))))

(defun dired-clear-marks (frame)
  (let ((dired (dired-current)))
    (when dired
      (clrhash (dired-document-marks dired))
      (dired-rebuild frame))))

(defun dired-invert-marks (frame)
  "反转 `*`；`D` 旗标不动。"
  (let ((dired (dired-current)))
    (when dired
      (let ((marks (dired-document-marks dired)))
        (loop for entry across (dired-document-entries dired)
              for name = (dired-entry-name entry)
              for mark = (gethash name marks)
              do (cond ((eql mark #\*) (remhash name marks))
                       ((null mark) (setf (gethash name marks) #\*))
                       (t nil)))
        (dired-rebuild frame)))))

(define-internal-command (com-dired-mark
                          :name "Mark dired entry"
                          :command-table dired-table)
    ()
  (dired-set-mark-at-point eikonal.clim:*application-frame* #\*))

(define-internal-command (com-dired-unmark
                          :name "Unmark dired entry"
                          :command-table dired-table)
    ()
  (dired-set-mark-at-point eikonal.clim:*application-frame* nil))

(define-internal-command (com-dired-unmark-all
                          :name "Unmark all dired entries"
                          :command-table dired-table)
    ()
  (dired-clear-marks eikonal.clim:*application-frame*))

(define-internal-command (com-dired-invert-marks
                          :name "Invert dired marks"
                          :command-table dired-table)
    ()
  (dired-invert-marks eikonal.clim:*application-frame*))

(define-internal-command (com-dired-flag-delete
                          :name "Flag dired entry for deletion"
                          :command-table dired-table)
    ()
  (dired-set-mark-at-point eikonal.clim:*application-frame* #\D))

(defun dired-yes-p (answer)
  (and answer
       (member (string-downcase (string-trim " " answer)) '("y" "yes")
               :test #'string=)
       t))

(defun dired-path-completions (default)
  "Completion strings for a path prompt whose current value is DEFAULT.

Lists the entries of DEFAULT's directory as full namestrings (directories keep
their trailing slash), so TAB in DIRED-COPY/RENAME/MKDIR/DIRED shows siblings.
NIL when the directory cannot be resolved.
"
  ; swallow-ok: dired path completions 的路径解析回落
  (let* ((path (ignore-errors (uiop:parse-native-namestring default)))
         (dir (and path (uiop:pathname-directory-pathname path))))
    (when (and dir (uiop:directory-exists-p dir))
      (sort (mapcar #'namestring
                    (append (uiop:subdirectories dir)
                            (uiop:directory-files dir)))
            #'string<))))

(defun dired-confirm (frame prompt &key (default "no"))
  "Ask a yes/no PROMPT through CLIM input editing (completions yes/no).

Empty Return yields DEFAULT; Escape cancels with NIL.  Invalid text is treated
as no by DIRED-YES-P.  This replaces the ad-hoc %CHAT-CALL line reader for
dired confirmations (CG1.2)."
  (%chat-call "READ-MINIBUFFER-LINE"
              (eikonal.clim:frame-standard-input frame)
              prompt
              :completions '("yes" "no")
              :default default))

(defun dired-run-deletions (frame)
  "删除所有 `D` 旗标：删前确认，结果汇总到迷你缓冲。"
  (let* ((dired (dired-current))
         (paths (and dired (dired-marked-paths dired #\D))))
    (cond
      ((null paths)
       (eikonal.clim.esa.minibuffer:display-message
        "没有待删除的条目（先按 d）。"))
      (t
       (let ((answer (dired-confirm
                      frame
                      (format nil "删除 ~d 项？(yes/no) " (length paths)))))
         (if (not (dired-yes-p answer))
             (eikonal.clim.esa.minibuffer:display-message "取消。")
             (multiple-value-bind (deleted errors)
                 (dired-execute-deletions paths)
               (dired-rebuild frame)
               (if errors
                   (eikonal.clim.esa.minibuffer:display-message
                    "删除 ~d 项，~d 项失败。" deleted (length errors))
                   (eikonal.clim.esa.minibuffer:display-message
                    "删除了 ~d 项。" deleted)))))))))

(define-internal-command (com-dired-execute
                          :name "Execute dired deletions"
                          :command-table dired-table)
    ()
  (dired-run-deletions eikonal.clim:*application-frame*))

(defun dired-action-paths (dired)
  "要立即操作的路径：`*` 标记的；没有标记就是光标处条目。"
  (or (dired-marked-paths dired #\*)
      (let ((entry (dired-current-entry)))
        (and entry (list (dired-entry-path entry))))))

(defun dired-finish-action (frame label done errors)
  "操作后重列并汇总。"
  (dired-rebuild frame)
  (if errors
      (eikonal.clim.esa.minibuffer:display-message
       "~a ~d 项，~d 项失败：~a" label done (length errors)
       (handler-case (princ-to-string (cdar errors))
         (error () "未知错误")))
      (eikonal.clim.esa.minibuffer:display-message "~a ~d 项。" label done)))

(define-internal-command (com-dired-delete-now
                          :name "Delete marked dired entries now"
                          :command-table dired-table)
    ()
  "立即删除 `*` 标记（没有就当前条目），删前确认。"
  (let* ((frame eikonal.clim:*application-frame*)
         (dired (dired-current))
         (paths (and dired (dired-action-paths dired))))
    (cond
      ((null paths)
       (eikonal.clim.esa.minibuffer:display-message "光标处没有条目。"))
      ((not (dired-yes-p
             (dired-confirm
              frame
              (format nil "删除 ~d 项？(yes/no) " (length paths)))))
       (eikonal.clim.esa.minibuffer:display-message "取消。"))
      (t
       (multiple-value-bind (deleted errors)
           (dired-execute-deletions paths)
         (dired-finish-action frame "删除" deleted errors))))))

(define-internal-command (com-dired-copy
                          :name "Copy marked dired entries"
                          :command-table dired-table)
    ()
  "复制 `*` 标记（没有就当前条目）到目标目录，目标已存在会报错。"
  (let* ((frame eikonal.clim:*application-frame*)
         (dired (dired-current))
         (paths (and dired (dired-action-paths dired))))
    (when (and paths (plusp (length paths)))
      (let ((target (%chat-call "READ-MINIBUFFER-LINE"
                     (eikonal.clim:frame-standard-input frame)
                     "Copy to directory: "
                     :default (namestring (dired-document-directory dired))
                     :completions (dired-path-completions
                                   (namestring (dired-document-directory dired))))))
        (when (and target (plusp (length target)))
          (multiple-value-bind (copied errors)
              (dired-copy-files paths (uiop:ensure-directory-pathname
                                       (uiop:parse-native-namestring target)))
            (dired-finish-action frame "复制" copied errors)))))))

(define-internal-command (com-dired-rename
                          :name "Rename marked dired entries"
                          :command-table dired-table)
    ()
  "改名/移动 `*` 标记（没有就当前条目）。多选时目标必须是目录。"
  (let* ((frame eikonal.clim:*application-frame*)
         (dired (dired-current))
         (paths (and dired (dired-action-paths dired))))
    (when (and paths (plusp (length paths)))
      (let* ((many-p (> (length paths) 1))
             (default (if many-p
                          (namestring (dired-document-directory dired))
                          (namestring (first paths))))
             (input (%chat-call "READ-MINIBUFFER-LINE"
                     (eikonal.clim:frame-standard-input frame)
                     (if many-p "Move to directory: " "New name: ")
                     :default default
                     :completions (dired-path-completions default))))
        (when (and input (plusp (length input)))
          (let ((target (uiop:parse-native-namestring input)))
            (when (and many-p (not (uiop:directory-pathname-p target)))
              (eikonal.clim.esa.minibuffer:display-message
               "多选时目标必须是目录：~a" input)
              (return-from com-dired-rename nil))
            (multiple-value-bind (renamed errors)
                (dired-rename-files paths target)
              (dired-finish-action frame "改名" renamed errors))))))))

(define-internal-command (com-dired-mkdir
                          :name "Create directory in dired"
                          :command-table dired-table)
    ()
  "在当前目录下建一个目录。"
  (let* ((frame eikonal.clim:*application-frame*)
         (dired (dired-current)))
    (when dired
      (let ((name (%chat-call "READ-MINIBUFFER-LINE"
                   (eikonal.clim:frame-standard-input frame)
                   "Create directory: "
                   :default (namestring (dired-document-directory dired))
                   :completions (dired-path-completions
                                 (namestring (dired-document-directory dired))))))
        (when (and name (plusp (length name)))
          (handler-case
              (progn
                (ensure-directories-exist
                 (merge-pathnames (uiop:ensure-directory-pathname
                                   (uiop:parse-native-namestring name))
                                  (dired-document-directory dired)))
                (dired-rebuild frame)
                (eikonal.clim.esa.minibuffer:display-message "建好了：~a" name))
            (error (condition)
              (eikonal.clim.esa.minibuffer:display-message
               "建目录失败：~a" condition))))))))

(bind-key 'dired-table '(#\m) 'com-dired-mark)
(bind-key 'dired-table '(#\u) 'com-dired-unmark)
(bind-key 'dired-table '(#\U) 'com-dired-unmark-all)
(bind-key 'dired-table '(#\t) 'com-dired-invert-marks)
(bind-key 'dired-table '(#\d) 'com-dired-flag-delete)
(bind-key 'dired-table '(#\x) 'com-dired-execute)
(bind-key 'dired-table '(#\D) 'com-dired-delete-now)
(bind-key 'dired-table '(#\C) 'com-dired-copy)
(bind-key 'dired-table '(#\R) 'com-dired-rename)
(bind-key 'dired-table '(#\+) 'com-dired-mkdir)

(defun dired-jump-target (path)
  "DIRED-JUMP 的目标：文件给 (values 父目录 文件名)，目录给 (values 目录 nil)。"
  (cond
    ((null path) (values nil nil))
    ((uiop:directory-pathname-p path) (values path nil))
    (t (values (uiop:pathname-directory-pathname path)
               (file-namestring path)))))

(define-user-command (dired-jump
                      :name "Jump to dired"
                      :command-table global-table)
    ()
  "dired 里跳到父目录并落在当前目录；文件缓冲区里跳到父目录并落在该文件。"
  (let ((dired (dired-current))
        (frame eikonal.clim:*application-frame*))
    (if dired
        (let* ((directory (dired-document-directory dired))
               (parent (uiop:pathname-parent-directory-pathname directory)))
          (if (dired-page-p frame)
              (open-dired-page parent :caret-on (dired-name-of-directory directory))
              (open-dired parent :caret-on (dired-name-of-directory directory))))
        (let* ((buffer (current-buffer))
               (path (and buffer (with-noted-errors () (buffer-filepath buffer)))))
          (multiple-value-bind (directory caret-on) (dired-jump-target path)
            (cond
              ((null directory)
               (eikonal.clim.esa.minibuffer:display-message
                "当前缓冲区没有文件路径。"))
              ((typep frame 'eikonal)
               (open-dired-page directory :caret-on caret-on))
              (t (open-dired directory :caret-on caret-on))))))))

(define-user-command (dired
                      :name "Open a directory in dired"
                      :command-table global-table)
    ()
  "问一个目录，用 dired 打开。"
  (let* ((frame eikonal.clim:*application-frame*)
         (default (namestring (uiop:getcwd)))
         (input (%chat-call "READ-MINIBUFFER-LINE"
                 (eikonal.clim:frame-standard-input frame)
                 "Directory: "
                 :default default
                 :completions (dired-path-completions default))))
    (when (and input (plusp (length input)))
      (let ((directory (uiop:ensure-directory-pathname
                        (uiop:parse-native-namestring input))))
        (if (uiop:directory-exists-p directory)
            (if (typep frame 'eikonal)
                (open-dired-page directory)
                (open-dired directory))
            (eikonal.clim.esa.minibuffer:display-message "没有这个目录：~a"
                                                         input))))))

(bind-key 'global-table '((#\x :control) (#\d)) 'dired)
(bind-key 'global-table '((#\x :control) (#\d :control)) 'dired)
(bind-key 'global-table '((#\x :control) (#\j)) 'dired-jump)
