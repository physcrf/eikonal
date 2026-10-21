;;; 取证：画行时的布局与光标矩形的确切参数。
(cl:in-package #:cl-user)

(defparameter *trace* nil)
(defparameter *trace-stream* nil)

(defun tr (fmt &rest args)
  (when *trace*
    (apply #'format *trace-stream* fmt args)))

(defmethod eikonal.editor.fundamental-view::draw-line :around
    (pane (analyzer eikonal.editor.fundamental-view::output-history) contents
     line-number)
  (let* ((layout (eikonal.editor.fundamental-view::line-layout-for
                  analyzer pane line-number contents))
         (rows (eikonal.editor.fundamental-view::line-layout-rows layout)))
    (tr "~&画行 ~a top=~a h=~a 行数=~a 行高=~a wrap=~a~%"
        line-number
        (round (eikonal.editor.fundamental-view::line-top-of
                analyzer pane line-number))
        (round (eikonal.editor.fundamental-view::line-height-of
                analyzer pane line-number))
        (length rows)
        (mapcar (lambda (r)
                  (round (+ (eikonal.editor.fundamental-view::row-ascent r)
                            (eikonal.editor.fundamental-view::row-descent r))))
                rows)
        (eikonal.editor.base:view-wrap-width
         (eikonal.editor.base:eikonal.view
          (eikonal.clim:stream-default-view pane)))))
  (call-next-method))

(defun eikonal.editor.fundamental-view::draw-cursor (pane x y ascent descent)
  (tr "~&    光标 x=~a y=~a asc=~a desc=~a  → 矩形 ~a..~a~%"
      (round x) (round y) (round ascent) (round descent)
      (round (- y ascent)) (round (+ y descent)))
  (eikonal.clim:draw-rectangle* pane (1- x) (- y ascent) (+ x 2) (+ y descent)
                                :ink eikonal.clim:+blue+))

(defun cursor-state (&optional frame)
  (let ((frame (or frame *frame*)))
    (on-frame-result
     (lambda ()
       (let* ((pane (find-text-pane frame))
              (view (eikonal.clim:stream-default-view pane))
              (v (eikonal.editor.base:eikonal.view view))
              (site (eikonal.base:site v))
              (cursor (eikonal.text.editing:point site)))
         (list :line (eikonal.cluffer:line-number cursor)
               :column (eikonal.cluffer:cursor-position cursor))))
     frame)))

(defun goto-line (line column &optional frame)
  (let ((frame (or frame *frame*)))
    (on-frame-result
     (lambda ()
       (let* ((pane (find-text-pane frame))
              (view (eikonal.clim:stream-default-view pane))
              (v (eikonal.editor.base:eikonal.view view))
              (site (eikonal.base:site v))
              (cursor (eikonal.text.editing:point site)))
         (eikonal.text.editing:move-cursor-to-line cursor line column)
         (list :line (eikonal.cluffer:line-number cursor)
               :column (eikonal.cluffer:cursor-position cursor))))
     frame)))

(defun grab (path &optional frame)
  (let ((frame (or frame *frame*)))
    (on-frame-result (lambda () (snapshot-frame path)) frame)))

(defun line-tops (&optional frame)
  (let ((frame (or frame *frame*)))
    (on-frame-result
     (lambda ()
       (let* ((pane (find-text-pane frame))
              (view (eikonal.clim:stream-default-view pane)))
         (loop for n from 0 below 20
               collect (list n
                             (round (eikonal.editor.base:view-line-top view n))
                             (round (eikonal.editor.base:view-line-height view n))))))
     frame)))

(defun run-probe4 ()
  (let ((frame *frame*)
        (dir #p"/home/crf/.quicklisp/local-projects/eikonal/dev/"))
    (format t "~&@@@ 起点 ~a~%" (cursor-state frame))
    (format t "~&@@@ 布局 ~s~%" (line-tops frame))
    (setf *trace-stream* (open (merge-pathnames "_trace.txt" dir)
                               :direction :output :if-exists :supersede))
    (setf *trace* t)
    (format t "~&@@@ 移到第 10 行第 0 列 → ~a~%" (goto-line 10 0 frame))
    (push-key #\l eikonal.clim:+control-key+ frame)
    (sleep 1.0)
    (setf *trace* nil)
    (close *trace-stream*)
    (format t "~&@@@ 移动后 ~a~%" (cursor-state frame))
    (format t "~&@@@ 布局 ~s~%" (line-tops frame))
    (grab (merge-pathnames "_u1.ppm" dir) frame)))

(run-probe4)
