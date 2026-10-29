;;; dired 的界面层：只读 document session + 命令表 + frame。
;;;
;;; 显示用 document surface（不是 fundamental view）：光标移动、滚动、选区、
;;; 搜索直接复用 surface；这里只加目录命令与"节点 → 条目"的映射。
(cl:in-package #:eikonal.editor.base)

(defvar *dired-by-document* (make-hash-table :test #'eq :weakness :key)
  "document -> DIRED-DOCUMENT；命令靠它从当前 session 找条目表。")

(defun dired-of-document (document)
  (and document (gethash document *dired-by-document*)))

(defun dired-current ()
  "当前 session 的 DIRED-DOCUMENT；不在 dired 里给 NIL。"
  (let* ((session (current-document-session))
         (document (and session (base:session-document session))))
    (dired-of-document document)))

(defun dired-current-session ()
  (current-document-session))

(defun dired-current-entry ()
  "光标所在节点对应的条目；标题/空行给 NIL。"
  (let* ((dired (dired-current))
         (session (dired-current-session))
         (state (and session (base:session-view-state session)))
         (caret (and state (base:view-state-caret state))))
    (and dired caret
         (dired-entry-at-node dired
                              (eikonal.document:document-position-index caret)))))

(base:define-mode dired-mode
    (:description "Dired" :lighter "Dired")
  nil)

(defmethod base:mode-document-capabilities ((mode dired-mode))
  (declare (ignore mode))
  '(:document.read-only :selection :copy))

(defun dired-session (document)
  (base:make-document-session document :mode dired-mode :backend :tree
                                        :read-only t))

(defun %dired-refresh-frame-pane (frame)
  (let ((pane (and frame (document-surface-pane-of-frame frame))))
    (when pane
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))

(defun dired-goto-name (frame dired name)
  "把光标放到名字为 NAME 的条目；找不到不动。"
  (let* ((session (and frame (document-editor-session frame)))
         (state (and session (base:session-view-state session)))
         (node (and name (dired-entry-node-index dired name))))
    (when (and state node (< node (eikonal.document:document-node-count
                                   (base:session-document session))))
      (setf (base:view-state-caret state)
            (eikonal.document:make-document-position node 0)
            (base:view-state-selection state) nil)
      (%dired-refresh-frame-pane frame))))

(defun open-dired (directory &key (sort-key :name) reverse (details-p t)
                              (show-hidden-p t) caret-on)
  "在独立 frame 里打开 DIRECTORY 的 dired 列表。"
  (let* ((root (uiop:ensure-directory-pathname directory))
         (dired (dired-build-document root
                                      :sort-key sort-key
                                      :reverse reverse
                                      :details-p details-p
                                      :show-hidden-p show-hidden-p))
         (document (dired-document-document dired))
         (session (dired-session document)))
    (setf (gethash document *dired-by-document*) dired)
    (let ((frame (open-document-session
                  session
                  :title (format nil "Dired ~a" (namestring root))
                  :command-table 'dired-table)))
      (when caret-on
        (dired-goto-name frame dired caret-on))
      frame)))

(defun dired-rebuild (frame &key sort-key (reverse :keep) (details-p :keep)
                                (show-hidden-p :keep) caret-name)
  "按（新的）显示状态重列当前目录，保留光标所在条目。
未给的开关沿用当前 DIRED-DOCUMENT 的状态。"
  (let* ((dired (dired-current)))
    (when dired
      (let* ((directory (dired-document-directory dired))
             (name (or caret-name
                       (let ((entry (dired-current-entry)))
                         (and entry (dired-entry-name entry)))))
             (fresh (dired-build-document
                     directory
                     :sort-key (or sort-key (dired-document-sort-key dired))
                     :reverse (if (eq reverse :keep)
                                  (dired-document-reverse dired)
                                  reverse)
                     :details-p (if (eq details-p :keep)
                                    (dired-document-details-p dired)
                                    details-p)
                     :show-hidden-p (if (eq show-hidden-p :keep)
                                        (dired-document-show-hidden-p dired)
                                        show-hidden-p)
                     :marks (dired-document-marks dired)))
             (new-document (dired-document-document fresh)))
        (setf (gethash new-document *dired-by-document*) fresh)
        (remhash (dired-document-document dired) *dired-by-document*)
        (refresh-read-only-document-session frame new-document)
        (when frame
          (setf (eikonal.clim:frame-pretty-name frame)
                (format nil "Dired ~a" (namestring directory))))
        (dired-goto-name frame fresh name)
        fresh))))

(defun dired-refresh (frame)
  "重列当前目录（沿用显示状态与光标所在条目）。"
  (dired-rebuild frame))

(defun dired-move-to-entry (frame delta)
  "把光标移到当前条目往上/下 DELTA 条（越界夹住）。"
  (let* ((dired (dired-current))
         (session (dired-current-session))
         (state (and session (base:session-view-state session))))
    (when (and dired state)
      (let* ((entries (dired-document-entries dired))
             (count (length entries))
             (header (dired-document-header-lines dired))
             (caret (base:view-state-caret state))
             (index (eikonal.document:document-position-index caret))
             (current (if (>= index header)
                          (floor (- index header) 2)
                          -1))
             (next (if (minusp current)
                       0
                       (max 0 (min (1- count) (+ current delta))))))
        (when (plusp count)
          (setf (base:view-state-caret state)
                (eikonal.document:make-document-position
                 (+ header (* 2 next)) 0))
          (setf (base:view-state-selection state) nil)
          (%dired-refresh-frame-pane frame))))))

(eikonal.clim:define-command-table dired-table
  :inherit-from (document-surface-table))

(define-internal-command (com-dired-visit
                          :name "Visit directory entry"
                          :command-table dired-table)
    ()
  "打开光标处的目录（新 dired）或文件（主编辑区）。"
  (let ((entry (dired-current-entry)))
    (cond
      ((null entry)
       (eikonal.esclados.minibuffer:display-message "光标处没有目录条目。"))
      ((eq :dir (dired-entry-kind entry))
       (open-dired (dired-entry-path entry)))
      (t
       (let ((opened (ignore-errors (open-path (namestring (dired-entry-path entry))))))
         (unless opened
           (eikonal.esclados.minibuffer:display-message "打不开：~a"
                                                        (dired-entry-name entry))))))))

(define-internal-command (com-dired-up
                          :name "Go to parent directory"
                          :command-table dired-table)
    ()
  "回到父目录的 dired，光标落在刚才那个子目录上。"
  (let ((dired (dired-current)))
    (when dired
      (let* ((directory (dired-document-directory dired))
             (parent (uiop:pathname-parent-directory-pathname directory))
             (child (dired-name-of-directory directory)))
        (open-dired parent :caret-on child)))))

(define-internal-command (com-dired-refresh
                          :name "Refresh dired"
                          :command-table dired-table)
    ()
  "重新读目录，保留光标/滚动/排序与显示开关。"
  (dired-refresh eikonal.clim:*application-frame*))

(define-internal-command (com-dired-quit
                          :name "Quit dired"
                          :command-table dired-table)
    ()
  (eikonal.clim:frame-exit eikonal.clim:*application-frame*))

(define-internal-command (com-dired-next
                          :name "Next dired entry"
                          :command-table dired-table)
    ()
  (dired-move-to-entry eikonal.clim:*application-frame* 1))

(define-internal-command (com-dired-previous
                          :name "Previous dired entry"
                          :command-table dired-table)
    ()
  (dired-move-to-entry eikonal.clim:*application-frame* -1))

(define-internal-command (com-dired-sort
                          :name "Rotate dired sort key"
                          :command-table dired-table)
    ()
  "排序字段 name -> size -> mtime -> name。"
  (let* ((dired (dired-current)))
    (when dired
      (let ((next (case (dired-document-sort-key dired)
                    (:name :size)
                    (:size :mtime)
                    (t :name))))
        (dired-rebuild eikonal.clim:*application-frame* :sort-key next)))))

(define-internal-command (com-dired-reverse-sort
                          :name "Reverse dired sort order"
                          :command-table dired-table)
    ()
  (let ((dired (dired-current)))
    (when dired
      (dired-rebuild eikonal.clim:*application-frame*
                     :reverse (not (dired-document-reverse dired))))))

(define-internal-command (com-dired-toggle-details
                          :name "Toggle dired details"
                          :command-table dired-table)
    ()
  (let ((dired (dired-current)))
    (when dired
      (dired-rebuild eikonal.clim:*application-frame*
                     :details-p (not (dired-document-details-p dired))))))

(define-internal-command (com-dired-toggle-hidden
                          :name "Toggle dired hidden files"
                          :command-table dired-table)
    ()
  (let ((dired (dired-current)))
    (when dired
      (dired-rebuild eikonal.clim:*application-frame*
                     :show-hidden-p
                     (not (dired-document-show-hidden-p dired))))))

(bind-key 'dired-table '(#\Return) 'com-dired-visit)
(bind-key 'dired-table '(#\^) 'com-dired-up)
(bind-key 'dired-table '(#\g) 'com-dired-refresh)
(bind-key 'dired-table '(#\q) 'com-dired-quit)
(bind-key 'dired-table '(#\n) 'com-dired-next)
(bind-key 'dired-table '(#\p) 'com-dired-previous)
(bind-key 'dired-table '(:down) 'com-dired-next)
(bind-key 'dired-table '(:up) 'com-dired-previous)
(bind-key 'dired-table '(#\s) 'com-dired-sort)
(bind-key 'dired-table '(#\S) 'com-dired-reverse-sort)
(bind-key 'dired-table '(#\() 'com-dired-toggle-details)
(bind-key 'dired-table '(#\.) 'com-dired-toggle-hidden)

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

(defun dired-run-deletions (frame)
  "删除所有 `D` 旗标：删前确认，结果汇总到迷你缓冲。"
  (let* ((dired (dired-current))
         (paths (and dired (dired-marked-paths dired #\D))))
    (cond
      ((null paths)
       (eikonal.esclados.minibuffer:display-message
        "没有待删除的条目（先按 d）。"))
      (t
       (let ((answer (eikonal.clim:accept
                      'string
                      :prompt (format nil "删除 ~d 项？(yes/no)" (length paths))
                      :default "no")))
         (if (not (dired-yes-p answer))
             (eikonal.esclados.minibuffer:display-message "取消。")
             (multiple-value-bind (deleted errors)
                 (dired-execute-deletions paths)
               (dired-rebuild frame)
               (if errors
                   (eikonal.esclados.minibuffer:display-message
                    "删除 ~d 项，~d 项失败。" deleted (length errors))
                   (eikonal.esclados.minibuffer:display-message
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
      (eikonal.esclados.minibuffer:display-message
       "~a ~d 项，~d 项失败：~a" label done (length errors)
       (handler-case (princ-to-string (cdar errors))
         (error () "未知错误")))
      (eikonal.esclados.minibuffer:display-message "~a ~d 项。" label done)))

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
       (eikonal.esclados.minibuffer:display-message "光标处没有条目。"))
      ((not (dired-yes-p
             (eikonal.clim:accept
              'string
              :prompt (format nil "删除 ~d 项？(yes/no)" (length paths))
              :default "no")))
       (eikonal.esclados.minibuffer:display-message "取消。"))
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
      (let ((target (eikonal.clim:accept
                     'string
                     :prompt "Copy to directory"
                     :default (namestring (dired-document-directory dired)))))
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
             (input (eikonal.clim:accept
                     'string
                     :prompt (if many-p "Move to directory" "New name")
                     :default default)))
        (when (and input (plusp (length input)))
          (let ((target (uiop:parse-native-namestring input)))
            (when (and many-p (not (uiop:directory-pathname-p target)))
              (eikonal.esclados.minibuffer:display-message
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
      (let ((name (eikonal.clim:accept 'string :prompt "Create directory")))
        (when (and name (plusp (length name)))
          (handler-case
              (progn
                (ensure-directories-exist
                 (merge-pathnames (uiop:ensure-directory-pathname
                                   (uiop:parse-native-namestring name))
                                  (dired-document-directory dired)))
                (dired-rebuild frame)
                (eikonal.esclados.minibuffer:display-message "建好了：~a" name))
            (error (condition)
              (eikonal.esclados.minibuffer:display-message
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
  (let ((dired (dired-current)))
    (if dired
        (let* ((directory (dired-document-directory dired))
               (parent (uiop:pathname-parent-directory-pathname directory)))
          (open-dired parent :caret-on (dired-name-of-directory directory)))
        (let* ((buffer (current-buffer))
               (path (and buffer (ignore-errors (buf:filepath buffer)))))
          (multiple-value-bind (directory caret-on) (dired-jump-target path)
            (cond
              ((null directory)
               (eikonal.esclados.minibuffer:display-message
                "当前缓冲区没有文件路径。"))
              (t (open-dired directory :caret-on caret-on))))))))

(define-user-command (dired
                      :name "Open a directory in dired"
                      :command-table global-table)
    ()
  "问一个目录，用 dired 打开。"
  (let* ((default (namestring (uiop:getcwd)))
         (input (eikonal.clim:accept 'string :prompt "Directory"
                                     :default default)))
    (when (and input (plusp (length input)))
      (let ((directory (uiop:ensure-directory-pathname
                        (uiop:parse-native-namestring input))))
        (if (uiop:directory-exists-p directory)
            (open-dired directory)
            (eikonal.esclados.minibuffer:display-message "没有这个目录：~a"
                                                         input))))))

(bind-key 'global-table '((#\x :control) (#\d)) 'dired)
(bind-key 'global-table '((#\x :control) (#\d :control)) 'dired)
(bind-key 'global-table '((#\x :control) (#\j)) 'dired-jump)
