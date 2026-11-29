;;; dired 临时页下半的摘要面板：目录统计 + 光标所在条目的详情。
;;;
;;; 用户 2026-11-29 定的版式：dired 不做成 Emacs 那种整页列表，而是
;;; **上半是文件列表、下面是略缩信息**。列表仍是原来的 document surface
;;; （光标/滚动/搜索全部复用），这里只加一块挂在 EDITOR-COLUMN 底部的普通窗格；
;;; 打开临时页时挂上、关闭时摘掉，不占普通编辑页的空间。
;;;
;;; 窗格高度按编辑区高度的 32% 取，夹在 180–300@26px 之间；窄窗口下改为单列。
(cl:in-package #:eikonal.editor.base)

(defparameter +dired-info-min-height+ (max 110 (round (* 170 *ui-scale*)))
  "摘要面板最矮多高（0.7 档 126）：至少放得下四行。")

(defparameter +dired-info-max-height+ (max 180 (round (* 260 *ui-scale*)))
  "摘要面板最高多高（0.7 档 210）：再高就把列表挤没了。")

(defun dired-info-height-for (column-height)
  "编辑区总高 COLUMN-HEIGHT 时摘要面板占多高（32%，夹在最小/最大之间）。"
  (max +dired-info-min-height+
       (min +dired-info-max-height+
            (round (* (max 0 column-height) 0.30)))))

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
         (dired-entry-at-node dired (doc:document-position-index caret)))))

(defun dired-info-redisplay (frame)
  "只重画摘要窗格（光标在 dired 列表里移动时用）。"
  (let ((pane (frame-dired-info-pane frame)))
    (when (and pane (eikonal.clim:sheet-grafted-p pane))
      (with-noted-errors ()
        (eikonal.clim:redisplay-frame-pane frame pane :force-p t)))))

;;; ---------------------------------------------------------------------------
;;; 画
;;; ---------------------------------------------------------------------------

(defun dired-info-draw-heading (pane text x y ink)
  (eikonal.clim:with-drawing-options (pane :ink ink :text-style *ui-text-style*)
    (eikonal.clim:draw-text* pane text x y :align-y :center)))

(defun dired-info-draw-row (pane text x y ink max-width)
  "一行文字，放不下就截；X 是左缘、Y 是行中线。"
  (when (and text (plusp (length text)) max-width (plusp max-width))
    (let ((fitted (chat-fit-text pane text max-width)))
      (when fitted
        (draw-status-bar-text pane fitted x y ink)))))

(defun dired-info-draw-value (pane text x y ink max-width)
  "像 DRAW-INFO-ROW 但用正文墨色（不截掉左侧的类型前缀）。"
  (dired-info-draw-row pane text x y ink max-width))

(defun display-dired-info (frame pane)
  "摘要面板：左列目录统计，右列选中条目；窄窗口下改成上下两段。"
  (let* ((session (dired-frame-session frame))
         (document (and session (base:session-document session)))
         (dired (and document (dired-of-document document))))
    (if (null dired)
        (format pane "")
        (let* ((width (or (with-noted-errors ()
                            (round (eikonal.clim:bounding-rectangle-width pane)))
                          800))
               (height (or (with-noted-errors ()
                             (round (eikonal.clim:bounding-rectangle-height pane)))
                           200))
               (pad (max 10 (round (* 16 *ui-scale*))))
               (gap (max 16 (round (* 28 *ui-scale*))))
               (ink-main (status-bar-ink :mode-line eikonal.clim:+gray20+))
               (ink-muted (status-bar-ink :shadow eikonal.clim:+gray40+))
               (ink-faint (status-bar-ink :mode-line-inactive eikonal.clim:+gray60+))
               (accent (status-bar-ink :link eikonal.clim:+blue+))
               (two-column (>= width (round (* 720 *ui-scale*))))
               (left-room (if two-column
                              (floor (- width (* 2 pad) gap) 2)
                              (- width (* 2 pad))))
               (right-x (if two-column (+ pad left-room gap) pad))
               (right-room (if two-column
                               (- width right-x pad)
                               (- width (* 2 pad))))
               (row-height (max 18 (round (* 26 *ui-scale*))))
               (y (+ pad (floor row-height 2)))
               (entry (dired-info-selected-entry frame))
               (directory (dired-document-directory dired)))
          (multiple-value-bind (dirs files bytes hidden)
              (dired-info-summary dired)
            ;; 顶边一条细线，把摘要和上面的列表分开。
            (eikonal.clim:draw-line* pane 0 0 width 0 :ink ink-faint)
            (dired-info-draw-heading pane "目录" pad y ink-faint)
            (dired-info-draw-row pane (display-directory-name directory)
                                 pad (+ y row-height) ink-main left-room)
            (dired-info-draw-row
             pane (format nil "~d 个目录 · ~d 个文件 · ~a~@[ · ~d 个隐藏~]"
                          dirs files (dired-format-size bytes)
                          (and (plusp hidden) hidden))
             pad (+ y (* 2 row-height)) ink-muted left-room)
            (dired-info-draw-row
             pane (format nil "排序 ~a~@[ · 倒序~] · ~a"
                          (string-capitalize
                           (string (dired-document-sort-key dired)))
                          (dired-document-reverse dired)
                          (if (dired-document-show-hidden-p dired)
                              "显示隐藏文件"
                              "隐藏隐藏文件"))
             pad (+ y (* 3 row-height)) ink-faint left-room)
            ;; 右列（或窄窗口的下一段）
            (let ((x (if two-column right-x pad))
                  (room (if two-column right-room left-room))
                  (base (if two-column y (+ y (* 5 row-height)))))
              (dired-info-draw-heading pane "选中" x base ink-faint)
              (cond
                ((null entry)
                 (dired-info-draw-row pane "（列表为空）" x (+ base row-height)
                                      ink-muted room))
                (t
                 (let* ((icon (max 12 (round (* 18 *ui-scale*))))
                        (name (format nil "~a~a"
                                      (dired-entry-name entry)
                                      (if (eq (dired-entry-kind entry) :dir) "/" "")))
                        (name-x (+ x icon (max 6 (round (* 8 *ui-scale*))))))
                   (draw-ui-icon pane
                                 (if (eq (dired-entry-kind entry) :dir)
                                     :folder :document)
                                 x (- (+ base row-height) (floor icon 2)) icon
                                 :ink (if (eq (dired-entry-kind entry) :dir)
                                          ink-muted accent))
                   (eikonal.clim:with-drawing-options
                       (pane :ink ink-main :text-style *ui-bold-text-style*)
                     (let ((fitted (chat-fit-text pane name (- room icon 10))))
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
                      x (+ base (* 4 row-height)) accent room)))))
              ;; 底部提示
              (dired-info-draw-row
               pane (format nil "RET 打开 · q 关闭~@[ · ~d 项已标记~]"
                            (let ((marks (dired-document-marks dired)))
                              (and (hash-table-p marks)
                                   (plusp (hash-table-count marks))
                                   (hash-table-count marks))))
               pad (- height pad (floor row-height 2)) ink-faint
               (- width (* 2 pad))))
            (finish-output pane))))))

;;; ---------------------------------------------------------------------------
;;; 挂上 / 摘掉
;;; ---------------------------------------------------------------------------

(defun dired-info-relayout (frame)
  "摘要面板挂上/摘掉之后按窗口尺寸重排一次。"
  (multiple-value-bind (width height) (frame-window-dimensions frame)
    (declare (ignore height))
    (sync-pane-widths frame width)
    ;; **先让布局跑完再手工摆**：SYNC 会挂起一次 allocate，VRACK 的 allocate 按它自己的
    ;; 顺序重摆孩子（和 PLACE-WINDOWS 的口径不同）。先 LAYOUT 再 PLACE，最后的变换
    ;; 才是我们算的；顺序反过来时面包屑会被 rack 盖住（关闭 dired 页后必现）。
    (layout-frame-with-current-size frame)
    (place-windows frame)
    (eikonal.clim:redisplay-frame-panes frame :force-p t)))

(defun dired-info-ensure (frame)
  "确保 FRAME 的编辑列底部有摘要窗格；返回窗格（失败 NIL）。"
  (or (frame-dired-info-pane frame)
      (let ((column (frame-editor-column frame)))
        (when column
          (let ((pane (eikonal.clim:make-pane
                       'dired-info-pane
                       :background (or (with-noted-errors ()
                                         (eikonal.theme:face-background-ink :mode-line nil))
                                       (eikonal.clim:medium-background column))
                       :width 0 :height 0
                       :min-width 0 :max-width 0
                       :min-height 0 :max-height 0)))
            (eikonal.clim:sheet-adopt-child column pane)
            (setf (frame-dired-info-pane frame) pane)
            (dired-info-relayout frame)
            pane)))))

(defun dired-info-teardown (frame)
  "摘掉 FRAME 的摘要窗格并重排；没有就什么都不做，返回真表示摘掉了。"
  (let ((pane (frame-dired-info-pane frame)))
    (when pane
      (setf (frame-dired-info-pane frame) nil)
      (let ((parent (eikonal.clim:sheet-parent pane)))
        (when parent
          (with-noted-errors () (eikonal.clim:sheet-disown-child parent pane))))
      (dired-info-relayout frame)
      t)))

(defclass dired-info-pane (eikonal.clim:application-pane)
  ()
  (:default-initargs
   :display-function 'display-dired-info
   :display-time t
   :incremental-redisplay nil
   :end-of-line-action :allow
   :end-of-page-action :allow)
  (:documentation
   "dired 临时页底部的摘要条：目录统计 + 光标所在条目的详情。"))
