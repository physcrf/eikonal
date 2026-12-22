;;; dired 临时页下半的摘要面板：目录统计 + 光标所在条目的详情。
;;;
;;; 用户 2026-11-29 定的版式：dired 不做成 Emacs 那种整页列表，而是
;;; **上半是文件列表、下面是略缩信息**。列表仍是原来的 document surface
;;; （光标/滚动/搜索全部复用），这里只加一块挂在 EDITOR-COLUMN 底部的普通窗格；
;;; 打开临时页时挂上、关闭时摘掉，不占普通编辑页的空间。
;;;
;;; 窗格高度按编辑区高度的 40% 取，夹在 180–300@26px 之间（见 DETAIL-PANE）；
;;; 窄窗口下改为单列。本文件现在只实现 dired 的 DETAIL-SOURCE，不再拥有窗格、
;;; 高度、布局或关闭逻辑。
(cl:in-package #:eikonal.editor.base)

(defun dired-format-size (bytes)
  "字节数 → 人类可读的 B/KB/MB/GB；NIL 给 \"-\"。"
  (cond
    ((null bytes) "-")
    ((< bytes 1024) (format nil "~d B" bytes))
    ((< bytes (* 1024 1024)) (format nil "~,1f KB" (/ bytes 1024.0)))
    ((< bytes (* 1024 1024 1024))
     (format nil "~,1f MB" (/ bytes (* 1024.0 1024.0))))
    (t (format nil "~,1f GB" (/ bytes (* 1024.0 1024.0 1024.0))))))

(defun dired-info-kind-label (entry)
  (case (dired-entry-kind entry)
    (:dir "目录")
    (:symlink "符号链接")
    (:file "文件")
    (t "其他")))

(defun dired-info-summary (dired)
  "DIRED 的 (values 目录数 文件数 总字节 隐藏数)。"
  (let ((entries (and dired (dired-document-entries dired)))
        (dirs 0) (files 0) (bytes 0) (hidden 0))
    (loop for entry across (or entries #())
          do (if (eq (dired-entry-kind entry) :dir)
                 (incf dirs)
                 (incf files))
             (when (dired-entry-size entry)
               (incf bytes (dired-entry-size entry)))
             (let ((name (dired-entry-name entry)))
               (when (and (plusp (length name)) (char= (char name 0) #\.))
                 (incf hidden))))
    (values dirs files bytes hidden)))

(defun dired-info-selected-entry (frame)
  "FRAME 上 dired 页光标所在的条目；没有给 NIL。"
  (let* ((session (dired-frame-session frame))
         (document (and session (base:session-document session)))
         (dired (and document (dired-of-document document)))
         (state (and session (base:session-view-state session)))
         (caret (and state (base:view-state-caret state))))
    (and dired caret
         (dired-entry-at-position dired
                                  (doc:document-position-index caret)
                                  (doc:document-position-offset caret)))))

;;; ---------------------------------------------------------------------------
;;; 选中目录的内容预览（只列名字，不 stat 每个孩子）
;;; ---------------------------------------------------------------------------

(defparameter +dired-preview-limit+ 400
  "内容预览最多先收多少个名字；更多的只报数量。")

(defvar *dired-preview-cache* (make-hash-table :test #'equal)
  "目录 -> (名字向量 目录 mtime 总数)。mtime 变了就重列。")

(defun dired-preview-contents (directory)
  "DIRECTORY 里的名字，返回 (values 名字向量 总数)。

只列名字（目录补 `/`），不逐个 lstat：这是光标停在条目上时的预览，不能因为目录大
就卡住。按「目录优先、再名字」排序；结果按目录 mtime 缓存。"
  (let* ((root (uiop:ensure-directory-pathname directory))
         ; swallow-ok: dired 预览 UI；失败回落到无预览
         (stamp (ignore-errors (file-write-date root)))
         (cached (gethash root *dired-preview-cache*)))
    (if (and cached (eql stamp (second cached)))
        (values (first cached) (third cached))
        (let ((items '()))
          ; swallow-ok: dired 预览 UI；失败回落到无预览
          (dolist (path (ignore-errors (uiop:subdirectories root)))
            (let ((name (dired-name-of-directory path)))
              (unless (member name '("." "..") :test #'string=)
                (push (cons name t) items))))
          ; swallow-ok: dired 预览 UI；失败回落到无预览
          (dolist (path (ignore-errors (uiop:directory-files root)))
            (let ((name (file-namestring path)))
              (unless (member name '("." "..") :test #'string=)
                (push (cons name nil) items))))
          (setf items
                (stable-sort items
                             (lambda (left right)
                               (if (eq (cdr left) (cdr right))
                                   (string-lessp (car left) (car right))
                                   (cdr left)))))
          (let* ((count (length items))
                 (names (coerce (mapcar (lambda (item)
                                          (if (cdr item)
                                              (concatenate 'string (car item) "/")
                                              (car item)))
                                        (subseq items 0
                                                (min count +dired-preview-limit+)))
                                'vector)))
            (setf (gethash root *dired-preview-cache*)
                  (list names stamp count))
            (values names count))))))

;;; ---------------------------------------------------------------------------
;;; 画
;;; ---------------------------------------------------------------------------

(defun dired-info-draw-heading (pane text x y ink)
  (eikonal.clim:with-drawing-options (pane :ink ink :text-style *ui-text-style*)
    (eikonal.clim:draw-text* pane text x y :align-y :center)))

(defun dired-info-draw-row (pane text x y ink max-width)
  "一行文字，放不下就截；X 是左缘、Y 是行中线。"
  (when (and text (plusp (length text)) max-width (plusp max-width))
    (let ((fitted (%chat-call "CHAT-FIT-TEXT" pane text max-width)))
      (when fitted
        (draw-status-bar-text pane fitted x y ink)))))

(defun dired-info-draw-value (pane text x y ink max-width)
  "像 DRAW-INFO-ROW 但用正文墨色（不截掉左侧的类型前缀）。"
  (dired-info-draw-row pane text x y ink max-width))

(defun dired-info-draw-contents (pane x y width height names count row-height
                                         ink-main ink-muted ink-faint)
  "在 (X, Y) 起、WIDTH×HEIGHT 的区域里按列铺开 NAMES（像 ls 的多列）。"
  (declare (ignore count))
  (when (and names (plusp (length names)) (plusp width) (plusp height))
    (let* ((columns (max 1 (min 5 (if (>= width 640) 4 2))))
           (cell-width (floor width columns))
           (rows (max 0 (floor height (+ row-height 2))))
           (shown (min (length names) (* columns rows))))
      (loop for index below shown
            for name = (aref names index)
            for column = (mod index columns)
            for row = (floor index columns)
            for dir-p = (char= (char name (1- (length name))) #\/)
            for hidden-p = (and (plusp (length name))
                                (char= (char name 0) #\.))
            do (draw-status-bar-text
                pane (%chat-call "CHAT-FIT-TEXT" pane name (- cell-width 8))
                (+ x (* column cell-width))
                (+ y (* row (+ row-height 2)) (floor row-height 2))
                (cond (dir-p ink-main)
                      (hidden-p ink-faint)
                      (t ink-muted))))
      )))

(defun dired-detail-render (frame pane entry inner-x inner-y inner-width inner-height)
  "在宿主内区画 dired 详情：目录统计 + 选中条目 + 选中目录的内容预览。

INNER-X/Y/WIDTH/HEIGHT 是宿主扣掉卡片边距与内边距之后的内容区；卡片壳由
DETAIL-PANE 画。这里不再自己创建窗格、定高度或画卡片。"
  (let* ((session (dired-frame-session frame))
         (document (and session (base:session-document session)))
         (dired (and document (dired-of-document document))))
    (when (and dired (plusp inner-width) (plusp inner-height))
      ;; 两列阈值原来按整个窗格宽（内容宽 + 两侧内边距）判断；源只拿到内容区，
      ;; 这里补回同样的内边距再比较，保证迁移前后换列点不变。
      (let* ((content-pad (max 10 (design-px base:+dired-pad+)))
             (width inner-width)
             (height inner-height)
             (gap (max 16 (design-px base:+dired-gap+)))
             (ink-main (status-bar-ink :mode-line eikonal.clim:+gray20+))
             (ink-muted (status-bar-ink :shadow eikonal.clim:+gray40+))
             (ink-faint (status-bar-ink :mode-line-inactive eikonal.clim:+gray60+))
             (accent (status-bar-ink :link eikonal.clim:+blue+))
             (two-column (>= (+ width (* 2 content-pad))
                             (design-px base:+dired-two-column-threshold+)))
             (left-room (if two-column (floor (- width gap) 2) width))
             (right-x (if two-column (+ inner-x left-room gap) inner-x))
             (right-room (if two-column (- width left-room gap) width))
             (row-height (max 18 (design-px base:+dired-row-height+)))
             (y (+ inner-y (floor row-height 2)))
             (contents-y (if two-column
                             (+ y (* 5 row-height))
                             (+ y (* 10 row-height))))
             (directory (dired-document-directory dired)))
        (multiple-value-bind (dirs files bytes hidden)
            (dired-info-summary dired)
          ;; 左上：目录与统计。
          (dired-info-draw-heading pane "目录" inner-x y ink-faint)
          (dired-info-draw-row pane (display-directory-name directory)
                               inner-x (+ y row-height) ink-main left-room)
          (dired-info-draw-row
           pane (format nil "~d 个目录 · ~d 个文件 · ~a~@[ · ~d 个隐藏~]"
                        dirs files (dired-format-size bytes)
                        (and (plusp hidden) hidden))
           inner-x (+ y (* 2 row-height)) ink-muted left-room)
          (dired-info-draw-row
           pane (format nil "排序 ~a~@[ · 倒序~] · ~a"
                        (string-capitalize
                         (string (dired-document-sort-key dired)))
                        (dired-document-reverse dired)
                        (if (dired-document-show-hidden-p dired)
                            "显示隐藏文件"
                            "隐藏隐藏文件"))
           inner-x (+ y (* 3 row-height)) ink-faint left-room)
          ;; 右上：选中条目（权限只在这里出现，列表里是纯名字）。
          (let ((x (if two-column right-x inner-x))
                (room (if two-column right-room left-room))
                (base (if two-column y (+ y (* 5 row-height)))))
            (dired-info-draw-heading pane "选中" x base ink-faint)
            (cond
              ((null entry)
               (dired-info-draw-row pane "（列表为空）" x (+ base row-height)
                                    ink-muted room))
              (t
               (let* ((icon (max 12 (design-px base:+dired-icon-size+)))
                      (name (format nil "~a~a"
                                    (dired-entry-name entry)
                                    (if (eq (dired-entry-kind entry) :dir) "/" "")))
                      (name-x (+ x icon (max 6 (design-px base:+space-2+)))))
                 (draw-ui-icon pane
                               (if (eq (dired-entry-kind entry) :dir)
                                   :folder :document)
                               x (- (+ base row-height) (floor icon 2)) icon
                               :ink (if (eq (dired-entry-kind entry) :dir)
                                        ink-muted accent))
                 (eikonal.clim:with-drawing-options
                     (pane :ink ink-main :text-style *ui-bold-text-style*)
                   (let ((fitted (%chat-call "CHAT-FIT-TEXT" pane name (- room icon 10))))
                     (when fitted
                       (eikonal.clim:draw-text* pane fitted name-x
                                                (+ base row-height)
                                                :align-y :center))))
                 (dired-info-draw-row
                  pane (format nil "~a · ~a · ~a"
                               (dired-info-kind-label entry)
                               (dired-format-size (dired-entry-size entry))
                               (dired-format-mtime (dired-entry-mtime entry)))
                  x (+ base (* 2 row-height)) ink-muted room)
                 (dired-info-draw-row
                  pane (format nil "~a · 属主 ~a:~a · 链接 ~a"
                               (dired-mode-string (dired-entry-mode entry))
                               (or (dired-entry-uid entry) "-")
                               (or (dired-entry-gid entry) "-")
                               (or (dired-entry-nlink entry) "-"))
                  x (+ base (* 3 row-height)) ink-faint room)
                 (when (and (eq (dired-entry-kind entry) :symlink)
                            (dired-entry-target entry))
                   (dired-info-draw-row
                    pane (format nil "→ ~a" (dired-entry-target entry))
                    x (+ base (* 4 row-height)) accent room))))))
          ;; 下半：目录内容预览（文件没有）。
          (let* ((hint-y (- (+ inner-y height) (floor row-height 2)))
                 (grid-y (+ contents-y row-height))
                 (grid-height (max 0 (- hint-y grid-y))))
            (cond
              ((null entry)
               (dired-info-draw-heading pane "内容" inner-x contents-y ink-faint))
              ((not (eq (dired-entry-kind entry) :dir))
               (dired-info-draw-heading pane "内容" inner-x contents-y ink-faint)
               (dired-info-draw-row pane "（文件没有内容预览）" inner-x grid-y
                                    ink-faint width))
              (t
               (multiple-value-bind (names count)
                   (dired-preview-contents (dired-entry-path entry))
                 (dired-info-draw-heading
                  pane (format nil "内容 · ~d 项" count)
                  inner-x contents-y ink-faint)
                 (if (zerop count)
                     (dired-info-draw-row pane "（空目录）" inner-x grid-y
                                          ink-faint width)
                     (dired-info-draw-contents
                      pane inner-x grid-y width grid-height
                      names count row-height ink-main ink-muted ink-faint))))))
          ;; 底部提示
          (dired-info-draw-row
           pane (format nil "RET 打开 · q 关闭~@[ · ~d 项已标记~]"
                        (let ((marks (dired-document-marks dired)))
                          (and (hash-table-p marks)
                               (plusp (hash-table-count marks))
                               (hash-table-count marks))))
           inner-x (- (+ inner-y height) (floor row-height 2)) ink-faint width))))))

(defun dired-detail-source (frame)
  "dired 临时页的 DETAIL-SOURCE：选中条目由光标与 ENTRY-SPANS 给出。"
  (make-detail-source
   :selected (lambda (frame)
               (let ((entry (dired-info-selected-entry frame)))
                 (values entry
                         (and entry (dired-entry-path entry)))))
   :render (lambda (pane entry inner-x inner-y inner-width inner-height)
             (dired-detail-render frame pane entry
                                  inner-x inner-y inner-width inner-height))
   :height-policy #'default-detail-height
   :empty-text "（未选中）"))
