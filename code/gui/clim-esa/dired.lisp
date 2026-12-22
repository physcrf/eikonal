;;; 2026-11-02 LF1：本文件保留 dired session、打开/刷新/导航/排序；
;;; 标记、删除/复制/改名与用户入口见 DIRED-ACTIONS.LISP。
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
  (let* ((session (eikonal.editor.surface:current-document-session))
         (document (and session (base:session-document session))))
    (dired-of-document document)))

(defun dired-current-session ()
  (eikonal.editor.surface:current-document-session))

(defun dired-frame-session (frame)
  "FRAME 上的 dired session：独立 document-editor 或主 frame 的临时页。"
  (cond
    ((typep frame 'document-editor) (document-editor-session frame))
    ((temporary-document-open-p frame) (temporary-document-session frame))
    (t (let ((pane (and frame (eikonal.editor.surface:main-surface-current-pane frame))))
         (and pane (eikonal.editor.surface:document-surface-session pane))))))

(defun dired-info-refresh (frame &key force)
  "dired 详情宿主存在时按当前选择刷新它；DETAIL-PANE.LISP 比本文件晚加载。"
  (let ((refresh (and (fboundp 'detail-pane-refresh)
                      (symbol-function 'detail-pane-refresh))))
    (when refresh
      ; swallow-ok: dired 页面刷新回调失败不改变目录数据
      (ignore-errors (funcall refresh frame :force force)))))

(defun dired-page-p (frame)
  "FRAME 是不是主 frame 里的临时 dired 页。"
  (and frame (temporary-document-open-p frame)))

(defun dired-current-entry ()
  "光标所在行/偏移对应的条目；标题/空行给 NIL。"
  (let* ((dired (dired-current))
         (session (dired-current-session))
         (state (and session (base:session-view-state session)))
         (caret (and state (base:view-state-caret state))))
    (and dired caret
         (dired-entry-at-position dired
                                  (doc:document-position-index caret)
                                  (doc:document-position-offset caret)))))

(base:define-mode dired-mode
    (:description "Dired" :lighter "Dired"
     :documentation "目录浏览模式：一行一个条目，RET 打开、按键做文件操作。"
     ;; 模式自带命令表：按键分派走 FOCUS-TARGET 的「session 模式表」这一支
     ;; （见 FOCUS-TARGET.LISP 的 %FOCUS-TARGET-EDITOR-TABLE），不读 FRAME-COMMAND-TABLE。
     ;; 少了它，主 frame 里的 dired 临时页会落到 MAIN-LINE-VIEW-TABLE：RET/s/q/n 全无绑定
     ;; （2026-11-16 实测；独立 document-editor 有 :command-table 覆盖项，所以没暴露）。
     :command-table 'dired-table)
  nil)

(defmethod base:mode-document-capabilities ((mode dired-mode))
  (declare (ignore mode))
  '(:document.read-only :selection :copy))

(defun dired-session (document)
  (base:make-document-session document :mode dired-mode :backend :tree
                                        :read-only t))

(defun dired-update-selection (frame)
  "把当前条目的选中底色同步到文档注解；表头/无条目时清掉。"
  (let* ((session (dired-frame-session frame))
         (document (and session (base:session-document session)))
         (dired (and document (dired-of-document document)))
         (state (and session (base:session-view-state session)))
         (caret (and state (base:view-state-caret state))))
    (when dired
      (dired-update-selection-annotation dired caret))))

(defmethod eikonal.editor.surface:document-surface-caret-moved :after
    ((pane eikonal.editor.surface:document-surface-pane) direction)
  "dired 的选中底色也跟着任何光标移动走（翻页、鼠标等不只走 dired 命令）。"
  (declare (ignore direction))
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (base:session-document session)))
         (dired (and document (dired-of-document document)))
         (state (and session (base:session-view-state session)))
         (caret (and state (base:view-state-caret state))))
    (when dired
      (dired-update-selection-annotation dired caret))))

(defun %dired-refresh-frame-pane (frame)
  (let ((pane (and frame (eikonal.editor.surface:document-surface-pane-of-frame frame))))
    (when pane
      (dired-update-selection frame)
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t)
      ;; REDISPLAY 会按 session mode 重 sync 命令表；dired 页每次重画后都要钉回自己的表。
      (when (and (fboundp 'dired-page-p) (dired-page-p frame))
        (setf (eikonal.clim:frame-command-table frame)
              (eikonal.clim:find-command-table 'dired-table))))
    ;; 摘要面板跟着光标走（列表重画之后才刷新，保证读到的 caret 是新的）。
    (dired-info-refresh frame)))

(defun dired-goto-name (frame dired name)
  "把光标放到名字为 NAME 的条目；找不到不动。"
  (let* ((session (and frame (dired-frame-session frame)))
         (state (and session (base:session-view-state session)))
         (span (and name (dired-entry-position dired name)))
         (node (and span (getf span :node))))
    (when (and state span (< node (doc:document-node-count
                                   (base:session-document session))))
      (let ((pane (eikonal.editor.surface:document-surface-pane-of-frame frame)))
        (when pane
          (eikonal.editor.surface:document-surface-apply-caret
           pane (doc:make-document-position node (getf span :start)))))
      (setf (base:view-state-selection state) nil)
      (%dired-refresh-frame-pane frame))))

(defun open-dired (directory &key (sort-key :name) reverse (details-p nil)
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
    (let ((frame (eikonal.editor.surface:open-document-session
                  session
                  :title (format nil "Dired ~a" (namestring root))
                  :command-table 'dired-table)))
      (when caret-on
        (dired-goto-name frame dired caret-on))
      frame)))

(defun open-dired-page (directory &key (sort-key :name) reverse (details-p nil)
                                   (show-hidden-p t) caret-on)
  "把 DIRECTORY 的 dired 打开成主 frame 的临时整页（关闭即销毁）。
与独立 `OPEN-DIRED` 共用 DIRED-DOCUMENT/SESSION，只是装进主编辑区。"
  (let* ((frame eikonal.clim:*application-frame*)
         (root (uiop:ensure-directory-pathname directory))
         (dired (dired-build-document root
                                      :sort-key sort-key
                                      :reverse reverse
                                      :details-p details-p
                                      :show-hidden-p show-hidden-p))
         (document (dired-document-document dired))
         (session (dired-session document)))
    (setf (gethash document *dired-by-document*) dired)
    (open-temporary-document
     session frame
     :command-table 'dired-table
     :anchor root
     :title (format nil "Dired ~a" (namestring root)))
    (let* ((entries (dired-document-entries dired))
           (target (or caret-on
                       (and (plusp (length entries))
                            (dired-entry-name (aref entries 0))))))
      (when target
        (dired-goto-name frame dired target)))
    ;; 临时页装好后再挂详情宿主：列表用上半，信息用下半。光标前面已经放到
    ;; 目标条目上，挂载里的重排会按它画摘要。
    (detail-pane-ensure frame (dired-detail-source frame))
    ;; REDISPLAY 会按 mode 重新 sync；dired 页的最后一步必须把表钉回 dired-table。
    (setf (eikonal.clim:frame-command-table frame)
          (eikonal.clim:find-command-table 'dired-table))
    frame))

(defun dired-rebuild-page (frame fresh name)
  "临时 dired 页重列：换 session/文档，保留 frame 的临时页状态与命令表。"
  (let* ((pane (eikonal.editor.surface:main-surface-current-pane frame))
         (session (dired-session (dired-document-document fresh)))
         (document (base:session-document session)))
    (setf (gethash document *dired-by-document*) fresh)
    (when pane
      (eikonal.editor.base:document-surface-set-session pane session))
    (setf (frame-main-surface-session frame) session
          (frame-main-surface-tree-document frame) document
          (eikonal.clim:frame-command-table frame)
          (eikonal.clim:find-command-table 'dired-table))
    (let ((state (gethash frame *temporary-document-states*)))
      (when state
        (setf (getf state :session) session)
        (setf (gethash frame *temporary-document-states*) state)))
    (dired-goto-name frame fresh name)
    ;; 目录内容/选中条目的统计可能变了，即使 key 相同也要重画详情。
    (dired-info-refresh frame :force t)
    (setf (eikonal.clim:frame-command-table frame)
          (eikonal.clim:find-command-table 'dired-table))
    fresh))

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
        (cond
          ((dired-page-p frame)
           (dired-rebuild-page frame fresh name))
          (t
           (eikonal.editor.surface:refresh-read-only-document-session frame new-document)
           (when frame
             (setf (eikonal.clim:frame-pretty-name frame)
                   (format nil "Dired ~a" (namestring directory))))
           (dired-goto-name frame fresh name)))
        fresh))))

(defun dired-motion-target (pane direction &key goal-x)
  "dired 的 `:entry` 单位：上/下一条目录项，越界夹住。

条目是一行文本节点里的字符区间；这里只回答目标位置，写入/重画交给
`DOCUMENT-SURFACE-APPLY-CARET`。以前直接写 session caret，绕过了选区、
affinity 与局部重画。
"
  (declare (ignore goal-x))
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (base:session-document session)))
         (dired (dired-of-document document))
         (state (and session (base:session-view-state session))))
    (when (and dired state)
      (let* ((entries (dired-document-entries dired))
             (count (length entries))
             (caret (base:view-state-caret state))
             (node-index (doc:document-position-index caret))
             (offset (doc:document-position-offset caret))
             (current-entry (dired-entry-at-position dired node-index offset))
             (current (and current-entry
                           (position current-entry entries :test #'eq)))
             (delta (ecase direction (:next 1) (:previous -1)))
             (next (if current
                       (max 0 (min (1- count) (+ current delta)))
                       0))
             (entry-spans (dired-document-entry-spans dired))
             (next-span (and entry-spans (< next (length entry-spans))
                             (aref entry-spans next))))
        (when (and (plusp count) next-span)
          (values (doc:make-document-position (getf next-span :node)
                                              (getf next-span :start))
                  nil nil))))))

(eikonal.editor.surface:register-document-surface-motion-unit :entry #'dired-motion-target)

(defun dired-move-to-entry (frame delta)
  "把光标移到当前条目往上/下 DELTA 条（越界夹住）。"
  (let ((pane (eikonal.editor.surface:document-surface-pane-of-frame frame)))
    (when pane
      (eikonal.editor.surface:document-surface-move pane
                             :entry
                             (if (plusp delta) :next :previous)
                             :count (abs delta))
      (%dired-refresh-frame-pane frame)
      t)))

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
       (eikonal.clim.esa.minibuffer:display-message "光标处没有目录条目。"))
      ((eq :dir (dired-entry-kind entry))
       (open-dired (dired-entry-path entry)))
      (t
       (let ((opened (with-noted-errors () (open-path (namestring (dired-entry-path entry))))))
         (unless opened
           (eikonal.clim.esa.minibuffer:display-message "打不开：~a"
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
  (dired-rebuild eikonal.clim:*application-frame*))

(define-internal-command (com-dired-quit
                          :name "Quit dired"
                          :command-table dired-table)
    ()
  (let ((frame eikonal.clim:*application-frame*))
    (if (dired-page-p frame)
        (close-temporary-document frame)
        (eikonal.clim:frame-exit frame))))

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

(defun dired-move-by-row (frame delta)
  "紧凑网格里上下移一行：一次跨一整行（COLUMNS 个条目）。"
  (let* ((dired (dired-current))
         (columns (and dired (max 1 (dired-document-columns dired)))))
    (when dired
      (dired-move-to-entry frame (* delta columns)))))

(define-internal-command (com-dired-next-row
                          :name "Next dired row"
                          :command-table dired-table)
    ()
  (dired-move-by-row eikonal.clim:*application-frame* 1))

(define-internal-command (com-dired-previous-row
                          :name "Previous dired row"
                          :command-table dired-table)
    ()
  (dired-move-by-row eikonal.clim:*application-frame* -1))

(define-internal-command (com-dired-forward-entry
                          :name "Next dired entry (column)"
                          :command-table dired-table)
    ()
  (dired-move-to-entry eikonal.clim:*application-frame* 1))

(define-internal-command (com-dired-backward-entry
                          :name "Previous dired entry (column)"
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
(bind-key 'dired-table '(:down) 'com-dired-next-row)
(bind-key 'dired-table '(:up) 'com-dired-previous-row)
(bind-key 'dired-table '(:right) 'com-dired-forward-entry)
(bind-key 'dired-table '(:left) 'com-dired-backward-entry)
(bind-key 'dired-table '(#\s) 'com-dired-sort)
(bind-key 'dired-table '(#\S) 'com-dired-reverse-sort)
(bind-key 'dired-table '(#\() 'com-dired-toggle-details)
(bind-key 'dired-table '(#\.) 'com-dired-toggle-hidden)
