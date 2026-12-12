;;; check-projection-total.lisp --- UC1.0 骨架：投影完整性（每个位置都有几何）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-projection-total.lisp
;;;
;;; UC1 的合同（tasks/2026-12-12-UC1-document-cursor-projection.md §D6、§5 判据 5）：
;;; GUI 层新增 `document-focus-view`，实现 focus 的 view 协议：
;;;   view-location-geometry / view-cursor-geometry / view-cursor-at-point /
;;;   view-ensure-visible / view-scroll / view-preferred-cell；
;;; 每个可定位 location 都有几何；geometry -> point -> cursor 命中可逆；
;;; selection 有矩形；IME 锚点复用 cursor 几何；旧入口降为内部实现。
;;;
;;; 这是 UC1.0 的骨架：今天 `document-focus-view` 还不存在，所以红的是“协议入口
;;; 没有接进 GUI”；下面按位置展开的矩阵在 UC1.6 建类之后自动开始跑。
;;; 不是门禁，不进 `make test`。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

;;; ---------------------------------------------------------------------------
;;; fixture：空 / 单 run / 换行 / inline object / block / table 一个文档
;;; ---------------------------------------------------------------------------

(defun make-projection-document ()
  (eikonal.document:make-simple-document
   :nodes
   (list (eikonal.document:make-text-run "alpha")
         (eikonal.document:make-line-break)
         (eikonal.document:make-text-run "beta")
         (eikonal.document:make-inline-object
          (eikonal.document:make-placeholder :name "probe-object"))
         (eikonal.document:make-block
          :paragraph (list (eikonal.document:make-text-run "in block")))
         (eikonal.document:make-block
          :table
          (list (eikonal.document:make-block
                 :table-row
                 (list (eikonal.document:make-block
                        :table-cell
                        (list (eikonal.document:make-text-run "cell-a")))
                       (eikonal.document:make-block
                        :table-cell
                        (list (eikonal.document:make-text-run "cell-b"))))))))))

(defun canonical-gaps (document)
  (let ((position (eikonal.focus:navigable-default-position document))
        (seen '()))
    (loop while position
          do (let ((gap (eikonal.buffer:document-position-gap document position)))
               (unless (member gap seen :test #'equalp)
                 (push gap seen)))
             (setf position (eikonal.buffer:document-position-character-next
                             document position)))
    (nreverse seen)))

;;; ---------------------------------------------------------------------------
;;; 1. GUI 投影宿主的入口
;;; ---------------------------------------------------------------------------

(defun view-class ()
  (find-class (find-symbol "DOCUMENT-FOCUS-VIEW" "EIKONAL.EDITOR.SURFACE") nil))

(check "GUI 投影宿主 document-focus-view 存在" (not (null (view-class))))

;; 只读投影 session 的 backend 必须反映 provenance（§0.5/:BUILDER）。
(let* ((chat (eikonal.chat:make-chat-session))
       (document (eikonal.chat:chat-session-document chat))
       (session (eikonal.editor.surface:make-read-only-session document)))
  (check "只读 chat 投影 session 的 backend 是 :builder"
         (eq :builder (eikonal.base:session-backend session))
         (format nil "backend=~s" (eikonal.base:session-backend session))))

(let* ((document (make-projection-document))
       (session (eikonal.base:make-document-session document :backend :tree))
       (frame (eikonal.editor.surface:open-document-session
               session :title "projection total")))
  (unwind-protect
       (progn
         (check "surface 就绪"
                (loop repeat 100
                      for pane = (eikonal.editor.base::document-editor-editor-pane
                                  frame)
                      when (and pane
                                (eikonal.editor.surface:document-surface-layout pane))
                        return t
                      do (sleep 0.02)))
         (let* ((pane (eikonal.editor.base::document-editor-editor-pane frame))
                (class (view-class)))
           (if (null class)
               (progn
                 (check "view-location-geometry 有 document-focus-view 方法"
                        nil "类不存在，跳过位置矩阵（UC1.6 建类后自动启用）")
                 (check "view-cursor-at-point 有 document-focus-view 方法"
                        nil "类不存在"))
               (let* ((view (make-instance class :pane pane))
                      (gaps (canonical-gaps document)))
                 (check "每个 fixture gap 都有几何"
                        (every (lambda (gap)
                                 (ignore-errors
                                   (eikonal.focus:view-location-geometry
                                    view
                                    (eikonal.focus:make-location
                                     :navigable document :position gap
                                     :revision (eikonal.document:document-revision
                                                document)))))
                               gaps)
                        (format nil "gaps=~d" (length gaps)))
                 (check "geometry -> point -> cursor 命中可逆"
                        (every
                         (lambda (gap)
                           (let* ((location (eikonal.focus:make-location
                                             :navigable document :position gap
                                             :revision
                                             (eikonal.document:document-revision
                                              document)))
                                  (geometry (ignore-errors
                                              (eikonal.focus:view-location-geometry
                                               view location)))
                                  (rect (and geometry
                                             (eikonal.focus:geometry-rect-rect
                                              geometry)))
                                  (hit (and rect
                                            (ignore-errors
                                              (eikonal.focus:view-cursor-at-point
                                               view
                                               (+ (eikonal.focus:rect-x rect)
                                                  (/ (eikonal.focus:rect-width rect) 2))
                                               (+ (eikonal.focus:rect-y rect)
                                                  (/ (eikonal.focus:rect-height rect) 2))
                                               :content)))))
                             (let* ((hit-location
                                      (if (typep hit 'eikonal.focus:cursor)
                                          (eikonal.focus:cursor-location hit)
                                          hit))
                                    (hit-geometry
                                      (and hit-location
                                           (ignore-errors
                                             (eikonal.focus:view-location-geometry
                                              view hit-location)))))
                               ;; 多个结构缝隙会在屏幕上落成同一个矩形（表格末尾 =
                               ;; 行尾 = 根尾）；可逆性按几何比较，不按拼法。
                               (and hit
                                    geometry
                                    hit-geometry
                                    (eikonal.focus:geometry= geometry
                                                             hit-geometry)))))
                         gaps))
                 (check "selection 有矩形"
                        (let ((cursor (eikonal.base:session-focus-cursor session)))
                          (setf (eikonal.focus:cursor-anchor cursor)
                                (eikonal.focus:cursor-location cursor))
                          (not (null (ignore-errors
                                       (eikonal.focus:view-cursor-geometry
                                        view cursor))))))
                 (check "view-ensure-visible 有实现"
                        (not (null (ignore-errors
                                     (eikonal.focus:view-ensure-visible
                                      view
                                      (eikonal.base:session-focus-cursor
                                       session)))))))))
      (ignore-errors (eikonal.clim:frame-exit frame))
      (sleep 0.2))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 投影完整探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ PROJECTION-TOTAL-OK~%") (uiop:quit 0))
    (progn
      (format t "~&@@@ PROJECTION-TOTAL-RED（UC1.0 骨架；UC1.6 接协议后应变绿）~%")
      (uiop:quit 1)))
