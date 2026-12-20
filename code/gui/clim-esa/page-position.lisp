;;; page-position.lisp --- 记住每个页面关掉时读到哪儿（光标 + 滚动）。
;;;
;;; 用户 2026-12-17 要求：「eikonal关闭时应该保存当前页面位置（最好以光标位置为准），
;;; 再次打开则直接到该位置」。页面位置存在状态目录的 `page-positions.sexp`，按文件的
;;; 真实路径记；不走 config.lisp —— 那是用户手写的配置，每开一个文件就改一次不合适，
;;; 而且一张表放进注释行里读起来太糟。
;;;
;;; 存储单位是文档位置（DOCUMENT-POSITION：路径 + 偏移 + 可选的内部坐标），不是滚动的
;;; 像素：重新打开时窗口大小、字号、第一行缩进可能不同，同一文档位置落在哪一行才是
;;; 稳定的。滚动量也存一份，只用来尽量保持原来的视口；光标不在视口内时由
;;; DOCUMENT-SURFACE-ENSURE-CARET-VISIBLE 把视图拉回来，光标优先。
;;;
;;; 位置由两层记得：
;;;   * 离开一个页面时（打开新路径 / 切换缓冲区）把当前页位置写进内存表；
;;;   * 退出程序时（FRAME-EXIT :BEFORE，和 GUI-COMMANDS 的 UNWIND-PROTECT 兜底）
;;;     把内存表原子写到状态文件。
;;;
;;; 载入只在第一次用到时读一次。文件读不出来、条目坏了、位置在改动后的文档里不再
;;; 合法，都只是没有可恢复的位置，不挡打开页面。条目上限 200，按最近在前的顺序写。
(cl:in-package #:eikonal.editor.base)

;; EXTENDED-COMMAND-READ.LISP 提供 EDITOR-STATE-DIRECTORY（commands 系统，比本文件晚
;; 加载）。这里只在打开/退出时调用，运行时函数已经在了。
(declaim (ftype (function () t) editor-state-directory))
(declaim (ftype (function (&optional t) t) note-current-page-position))

(defparameter +page-positions-file-name+ "page-positions.sexp"
  "状态目录里页面位置表的文件名。")

(defparameter +page-positions-limit+ 200
  "最多保留多少条页面位置。超过就忘掉最久没有离开过的那几条。")

(defvar *page-positions* nil
  "已记住的页面位置表（最近在前的 alist）；第一次用时从 `page-positions.sexp` 读。

每条是一个 plist：`:PATH`（真实路径字符串）、`:KIND`（`:TREE` 或 `:BUFFER`）、
`:CARET`（文档位置的序列化形式）、`:SCROLL`（整数像素）。")

(defvar *page-positions-loaded-p* nil
  "NIL = 还没有从状态文件读过 `*PAGE-POSITIONS*`。")

;;; ---------------------------------------------------------------------------
;;; 存储位置与序列化
;;; ---------------------------------------------------------------------------

(defun page-positions-file ()
  "页面位置表落在哪儿：`<状态目录>/page-positions.sexp`。"
  (merge-pathnames +page-positions-file-name+ (editor-state-directory)))

(defun page-position-path-key (path)
  "把文件路径变成稳定的表键：能解析到文件就用 TRUENAME，否则用原路径的 namestring。

同一个文件从相对路径打开、再按绝对路径打开，应当算同一条位置。
"
  (let ((pathname (handler-case (uiop:ensure-pathname path) (error () nil))))
    (and pathname
         ; swallow-ok: 页面位置持久化的路径探测回落；位置数据可选
         (namestring (or (ignore-errors (probe-file pathname))
                         pathname)))))

(defun page-position-serialize-caret (position)
  "把 DOCUMENT-POSITION 写成能落盘的形式；NIL 给 NIL。"
  (when position
    (let ((internal (doc:document-position-internal position)))
      (list :path (coerce (doc:document-position-path position) 'list)
            :offset (doc:document-position-offset position)
            ;; 内部坐标只能是整数向量；别把别的哨兵值（活窗里见过 :NIL）写进去。
            :internal (when (and (typep internal 'vector)
                                 (every (lambda (i)
                                          (and (integerp i) (not (minusp i))))
                                        internal))
                        (coerce internal 'list))))))

(defun page-position-deserialize-caret (plist)
  "把落盘的位置写回 DOCUMENT-POSITION；形状不对或越界给 NIL。"
  (when (and (listp plist)
             (consp (getf plist :path))
             (integerp (getf plist :offset))
             (not (minusp (getf plist :offset))))
    (handler-case
        (doc:make-document-position-path
         (coerce (getf plist :path) 'vector)
         (getf plist :offset)
         ;; 兼容旧文件里可能出现的 :NIL 之类非向量哨兵值；那部分当作没有内部坐标。
         (let ((internal (getf plist :internal)))
           (when (and (listp internal)
                      (every (lambda (i)
                               (and (integerp i) (not (minusp i))))
                             internal))
             (coerce internal 'vector))))
      (error () nil))))

;;; ---------------------------------------------------------------------------
;;; 读写
;;; ---------------------------------------------------------------------------

(defun page-position-read-file ()
  "读 `page-positions.sexp`，返回位置表；文件不在/读不动/版本不对给 NIL。"
  (let ((path (page-positions-file)))
    (when (probe-file path)
      (handler-case
          (with-open-file (in path :direction :input :external-format :utf-8)
            (let* ((*read-eval* nil)
                   (*package* (find-package :keyword))
                   (form (read in nil nil)))
              (when (and (listp form)
                         (eql (getf form :version) 1)
                         (listp (getf form :positions)))
                (getf form :positions))))
        (error () nil)))))

(defun page-positions ()
  "当前的内存位置表；第一次调用时从盘上读一次。"
  (unless *page-positions-loaded-p*
    (setf *page-positions-loaded-p* t
          *page-positions* (page-position-read-file)))
  *page-positions*)

(defun page-position-entry (path)
  "PATH 对应的位置条目；没有给 NIL。"
  (let ((key (page-position-path-key path)))
    (and key
         (find key (page-positions)
               :key (lambda (entry) (getf entry :path))
               :test #'equal))))

(defun note-page-position (path caret scroll kind)
  "把 PATH 的光标 CARET 与滚动量 SCROLL 记进内存表（最近在前）。"
  (let ((key (page-position-path-key path))
        (caret (page-position-serialize-caret caret)))
    (when (and key caret)
      (setf *page-positions*
            (cons (list :path key
                        :kind kind
                        :caret caret
                        :scroll (and (numberp scroll)
                                     (max 0 (round scroll))))
                  (remove key (page-positions)
                          :key (lambda (entry) (getf entry :path))
                          :test #'equal))))
    key))

(defun flush-page-positions (&optional frame)
  "把当前页位置记一笔并把整张表原子写进 `page-positions.sexp`。

FRAME 为本帧在当前状态；也接受 NIL（只写内存里已经记下的条目）。写不进去只
WARNING，绝不挡住退出。
"
  (when frame
    (note-current-page-position frame))
  (let* ((entries (page-positions))
         (entries (if (> (length entries) +page-positions-limit+)
                      (subseq entries 0 +page-positions-limit+)
                      entries))
         (path (page-positions-file)))
    (handler-case
        (progn
          (ensure-directories-exist path)
          (base:call-with-atomic-output-file
           path
           (lambda (out)
             (let ((*print-pretty* t)
                   (*print-length* nil)
                   (*print-level* nil))
               (prin1 (list :version 1 :positions entries) out)
               (terpri out))))
          entries)
      (error (condition)
        (warn "页面位置保存失败（下次打开回到默认位置）：~a" condition)
        nil))))

;;; ---------------------------------------------------------------------------
;;; 保存 / 恢复当前页
;;; ---------------------------------------------------------------------------

(defun note-current-page-position
    (&optional (frame (and (boundp 'eikonal.clim:*application-frame*)
                           eikonal.clim:*application-frame*)))
  "把 FRAME 主编辑区当前页面的光标与滚动记进内存表；没有可记的东西就什么也不做。"
  (handler-case
      (when (typep frame 'eikonal)
        (let* ((pane (frame-main-surface-pane frame))
               (session (and pane
                             (eikonal.editor.surface:document-surface-session pane)))
               (document (and session (base:session-document session)))
               (path (and document (doc:document-pathname document)))
               (state (and session (base:session-view-state session)))
               (caret (and state (base:view-state-caret state)))
               (scroll (and state (base:view-state-scroll state))))
          (when (and path caret)
            (note-page-position path caret scroll
                                (if (typep document 'base:tree-document)
                                    :tree
                                    :buffer)))))
    (error () nil)))

(defun restore-page-position (document &key path)
  "从位置表里取 DOCUMENT 上次离开时的位置，返回 (values CARET SCROLL)。

没有条目、条目种类对不上、或位置在文档改动后不再合法，都返回 NIL, NIL —— 调用方
照旧用文档起点和滚动 0。CARET 已经是夹在合法缝隙上的文档位置。
"
  ; swallow-ok: 页面位置持久化的路径探测回落；位置数据可选
  (let* ((path (or path (ignore-errors (doc:document-pathname document))))
         (entry (and path (page-position-entry path)))
         (kind (if (typep document 'base:tree-document) :tree :buffer)))
    (when (and entry
               (or (null (getf entry :kind))
                   (eq (getf entry :kind) kind)))
      (let ((caret (page-position-deserialize-caret (getf entry :caret))))
        (when caret
          (let ((gap (eikonal.buffer:document-position-gap document caret)))
            (when gap
              (let ((scroll (getf entry :scroll)))
                (values gap (and (numberp scroll)
                                 (max 0 (round scroll))))))))))))

(defun restore-session-page-position (session &key path)
  "把 SESSION 的光标/滚动恢复到该文档上次离开时的位置；返回 T 表示恢复了。

给启动路径用：`MAKE-STARTUP-MAIN-SESSION` 在布局阶段就造好了 session，不经过
`OPEN-TREE-MAIN-SURFACE`。对 buffer 文档，顺便把 buffer 自己的 point 也摆到
同一个位置（line view / BUFFER-VIEW-STATE-SNAPSHOT 读的是 point）。
"
  (handler-case
      (let* ((document (base:session-document session))
             (state (base:session-view-state session)))
        (multiple-value-bind (caret scroll)
            (restore-page-position document :path path)
          (when caret
            (base::%session-note-caret session caret)
            (setf (base:view-state-scroll state) (or scroll 0))
            (when (typep document 'base:buffer)
              (multiple-value-bind (line column)
                  (base:document-position-line-column document caret)
                (edit:move-cursor-to-line (edit:point document) line column)))
            t)))
    (error () nil)))

(defmethod eikonal.clim:frame-exit :before ((frame eikonal))
  "帧关闭前把当前页位置记下来并落盘（GUI-COMMANDS 退出时的 FLUSH 是兜底）。"
  (flush-page-positions frame))
