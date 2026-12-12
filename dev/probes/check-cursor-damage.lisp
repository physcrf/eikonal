;;; check-cursor-damage.lisp --- UC1.7：caret/selection damage 覆盖旧/新几何。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-cursor-damage.lisp
;;;
;;; 合同（tasks/2026-12-12-UC1-document-cursor-projection.md §D6/UC1.7）：
;;;   - caret/selection 的 dirty 由 `CURSOR-DELTA` / `DAMAGE-BETWEEN` 产；
;;;   - 旧/新光标矩形都被覆盖；选区变化有矩形；滚动后旧矩形也能被覆盖；
;;;   - 最终仍只调 CG6 的 `DAMAGE-SHEET`（GUI 一个 damage 入口），不自建队列。
;;;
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

(defun wait-pane (frame)
  (loop repeat 100
        for pane = (eikonal.editor.base::document-editor-editor-pane frame)
        when (and pane
                  (eikonal.editor.surface:document-surface-layout pane))
          return pane
        do (sleep 0.02)))

(defun geometry-rect (geometry)
  (and geometry (eikonal.focus:geometry-rect-rect geometry)))

(defun rect-covers-p (outer inner &optional (slack 0.01))
  (and outer inner
       (<= (- (eikonal.focus:rect-x outer) slack)
           (eikonal.focus:rect-x inner))
       (<= (- (eikonal.focus:rect-y outer) slack)
           (eikonal.focus:rect-y inner))
       (>= (+ (eikonal.focus:rect-x outer)
              (eikonal.focus:rect-width outer)
              slack)
           (+ (eikonal.focus:rect-x inner)
              (eikonal.focus:rect-width inner)))
       (>= (+ (eikonal.focus:rect-y outer)
              (eikonal.focus:rect-height outer)
              slack)
           (+ (eikonal.focus:rect-y inner)
              (eikonal.focus:rect-height inner)))))

(defun damage-cover (damage)
  (eikonal.focus:damage-cover damage :space :content))

;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-text-buffer-from-string
                (format nil "alpha beta gamma~%delta epsilon~%zeta~%")))
       (session (eikonal.base:make-buffer-document-session buffer))
       (frame (eikonal.editor.surface:open-document-session
               session :title "cursor damage")))
  (unwind-protect
       (let* ((pane (wait-pane frame))
              (document (eikonal.base:session-document session))
              (view (eikonal.editor.surface:document-surface-focus-view pane))
              (revision (eikonal.document:document-revision document))
              (start (eikonal.document:make-document-position 0 2))
              (end (eikonal.document:make-document-position 0 6)))
         (check "surface 就绪" (not (null pane)))
         (eikonal.base:session-set-caret session start)
         (let* ((old-location
                  (eikonal.focus:make-location
                   :navigable document :position start :revision revision))
                (new-location
                  (eikonal.focus:make-location
                   :navigable document :position end :revision revision))
                (old-geometry (eikonal.focus:view-location-geometry
                               view old-location))
                (new-geometry (eikonal.focus:view-location-geometry
                               view new-location))
                (delta (eikonal.focus:make-cursor-delta-between
                        view old-location new-location))
                (damage (eikonal.focus:cursor-delta-damage delta))
                (cover (damage-cover damage)))
           (check "cursor-delta 有 old/new location"
                  (and (eikonal.focus:cursor-delta-old delta)
                       (eikonal.focus:cursor-delta-new delta)))
           (check "damage 覆盖旧光标矩形"
                  (rect-covers-p cover (geometry-rect old-geometry))
                  (format nil "cover=~s old=~s" cover
                          (geometry-rect old-geometry)))
           (check "damage 覆盖新光标矩形"
                  (rect-covers-p cover (geometry-rect new-geometry))
                  (format nil "cover=~s new=~s" cover
                          (geometry-rect new-geometry)))
           (check "damage 不为相同几何制造条目"
                  (null (eikonal.focus:cursor-delta-damage
                         (eikonal.focus:make-cursor-delta-between
                          view old-location old-location)))))
         ;; 选区几何：活动选区给出 :selection 矩形；清掉后不再给。
         (eikonal.focus:cursor-select
          (eikonal.base:session-focus-cursor session)
          (eikonal.focus:make-select-operation :kind :anchor :position start))
         (eikonal.base:session-set-caret session end)
         (let* ((cursor (eikonal.base:session-focus-cursor session))
                (geometries (eikonal.focus:view-cursor-geometry view cursor))
                (roles (mapcar #'eikonal.focus:geometry-rect-role geometries)))
           (check "view-cursor-geometry 含 caret"
                  (member :caret roles :test #'eq)
                  (format nil "roles=~s" roles))
           (check "view-cursor-geometry 含 selection 矩形"
                  (member :selection roles :test #'eq)
                  (format nil "roles=~s" roles)))
         (eikonal.focus:cursor-select
          (eikonal.base:session-focus-cursor session)
          (eikonal.focus:make-select-operation :kind :clear))
         (let* ((cursor (eikonal.base:session-focus-cursor session))
                (roles (mapcar #'eikonal.focus:geometry-rect-role
                               (eikonal.focus:view-cursor-geometry view cursor))))
           (check "清掉选区后只剩 caret 几何"
                  (and (member :caret roles :test #'eq)
                       (not (member :selection roles :test #'eq)))))
         ;; 滚动：同一位置在滚动前后几何不同，damage 要同时覆盖两边。
         (eikonal.base:session-set-caret session start)
         (let* ((state (eikonal.base:session-view-state session))
                (location (eikonal.focus:cursor-location
                           (eikonal.base:session-focus-cursor session))))
           (setf (eikonal.base:view-state-scroll state) 0)
           (let* ((before (eikonal.focus:view-location-geometry view location))
                  (before-rect (geometry-rect before)))
             (setf (eikonal.base:view-state-scroll state) 60)
             (let* ((after (eikonal.focus:view-location-geometry view location))
                    (after-rect (geometry-rect after))
                    (damage (eikonal.focus:damage-between
                             view before after))
                    (cover (damage-cover damage)))
               (check "滚动后几何真的移位"
                      (and before-rect after-rect
                           (/= (eikonal.focus:rect-y before-rect)
                               (eikonal.focus:rect-y after-rect)))
                      (format nil "before-y=~s after-y=~s"
                              (and before-rect (eikonal.focus:rect-y before-rect))
                              (and after-rect (eikonal.focus:rect-y after-rect))))
               (check "滚动 damage 覆盖滚动前后的矩形"
                      (and (rect-covers-p cover before-rect)
                           (rect-covers-p cover after-rect))
                      (format nil "cover=~s before=~s after=~s"
                              cover before-rect after-rect))))
           (setf (eikonal.base:view-state-scroll state) 0))
         ;; 生产路径：incremental apply-caret 不报错，且 caret 落到目标。
         (eikonal.editor.surface:document-surface-apply-caret
          pane end :refresh :incremental :ensure nil)
         (check "incremental caret 移动落到目标"
                (eikonal.document:position-same-gap-p
                 document
                 (eikonal.editor.surface:document-surface-caret pane)
                 end)))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.3)))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 光标 damage 探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ CURSOR-DAMAGE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ CURSOR-DAMAGE-FAILED~%") (uiop:quit 1)))
