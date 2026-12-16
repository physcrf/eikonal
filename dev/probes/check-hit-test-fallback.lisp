;;; check-hit-test-fallback.lisp --- 点击空白处的最近光标回退不扫整篇文档。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-hit-test-fallback.lisp
;;;
;;; 2026-12-15 卡顿：聊天转录 19k 节点，点在行尾空白时主命中几何不含点，退到
;;; %DOCUMENT-FOCUS-VIEW-NEAREST-CURSOR；旧实现从文档头逐字扫到尾，每字都走
;;; view-location-geometry -> document-surface-layout。这里钉住：大文档上点空白
;;; 只扫 Y 所在的内容行，几何调用次数是 O(行宽)，不是 O(文档字符数)。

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

(defvar *view-location-geometry-calls* 0)
(defmethod eikonal.focus:view-location-geometry :around
    ((view eikonal.editor.surface:document-focus-view) location)
  (incf *view-location-geometry-calls*)
  (call-next-method))

(defun make-fallback-document (lines)
  (let ((nodes '()))
    (dotimes (i lines)
      (push (eikonal.document:make-text-run
             (format nil "line ~d has a few characters to test fallback" i))
            nodes)
      (push (eikonal.document:make-line-break) nodes))
    (eikonal.document:make-simple-document
     :nodes (coerce (nreverse nodes) 'vector))))

(let* ((document (make-fallback-document 2000))
       (session (eikonal.base:make-document-session document :backend :tree))
       (frame (eikonal.editor.surface:open-document-session
               session :title "hit-test fallback"))
       (pane (loop repeat 200
                   for pane = (eikonal.editor.base::document-editor-editor-pane frame)
                   when (and pane
                             (eikonal.editor.surface:document-surface-layout pane))
                     return pane
                   do (sleep 0.02))))
  (unwind-protect
       (progn
         (check "离屏 surface 就绪" (not (null pane)))
         (when pane
           (let* ((view (eikonal.editor.surface:document-surface-focus-view pane))
                  (start (eikonal.focus:navigable-default-position document))
                  (geometry (eikonal.focus:view-location-geometry
                             view
                             (eikonal.focus:make-location
                              :navigable document :position start
                              :revision (eikonal.document:document-revision document))))
                  (rect (and geometry (eikonal.focus:geometry-rect-rect geometry))))
             (check "文档首位置有几何" (not (null rect)))
             (when rect
               (setf *view-location-geometry-calls* 0)
               (let* ((y (+ (eikonal.focus:rect-y rect)
                            (/ (eikonal.focus:rect-height rect) 2)))
                      (hit (eikonal.focus:view-cursor-at-point
                            view 99999 y :content)))
                 (check "点行尾空白仍返回 cursor" (not (null hit)))
                 (check "回退只扫 Y 所在的行（几何调用 < 100）"
                        (< *view-location-geometry-calls* 100)
                        (format nil "calls=~d, lines=~d"
                                *view-location-geometry-calls* 2000)))))))
    (ignore-errors (eikonal.clim:frame-exit frame))
    (sleep 0.2)))

(format t "~&@@@ HIT-TEST-FALLBACK：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ HIT-TEST-FALLBACK-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ HIT-TEST-FALLBACK-FAILED~%") (uiop:quit 1)))
