;;; check-list-hanging-indent.lisp --- 列表项换行要与上一行行首（文字）对齐。
;;;
;;; 用户 2026-12-27（derivations.eikon 子项 3.「The oriented element is …」）：
;;; 「这里换行应该和上一行的行首，即字母 T 对齐，而不是和 3 对齐」。
;;; 标记（圆点 / 「3.」）只占第一行；续行要让出标记的宽度，和第一行的文字左缘对齐。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-list-hanging-indent.lisp
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *failures* 0)
(defun check (name ok detail)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[FAIL~;ok~] ~a ~a~%" ok name detail)
  (finish-output))

(defun box-text (box)
  (typecase box
    (eikonal.typesetting:text-box (eikonal.typesetting:text-box-string box))
    (t (eikonal.typesetting:box-source box))))

(defun collect-lines (box)
  (typecase box
    (eikonal.typesetting:line-box
     (cons box (mapcan #'collect-lines (eikonal.typesetting:line-box-boxes box))))
    (eikonal.typesetting:block-box (mapcan #'collect-lines (eikonal.typesetting:vbox-children box)))
    (eikonal.typesetting:hbox (mapcan #'collect-lines (eikonal.typesetting:hbox-children box)))
    (t nil)))

(defun line-prefix-box (line)
  (find-if (lambda (b)
             (eq (eikonal.typesetting:box-source b) :line-prefix))
           (eikonal.typesetting:line-box-boxes line)))

(defun line-first-x (line)
  (let ((first (first (eikonal.typesetting:line-box-boxes line))))
    (and first (eikonal.typesetting:box-x first))))

(defun line-text-start-x (line)
  "第一行文字盒的左缘（跳过 generated 前缀标记盒）。"
  (let ((box (find-if (lambda (b)
                        (not (eq (eikonal.typesetting:box-source b) :line-prefix)))
                      (eikonal.typesetting:line-box-boxes line))))
    (and box (eikonal.typesetting:box-x box))))

(handler-case
    (let* ((document
             (eikonal.file-io:make-tree-document
              :nodes
              (list
               (eikonal.document:make-block
                :list-item
                (list (eikonal.document:make-text-run
                       "The oriented element is on the forward branch, on the backward branch, and on the imaginary axis; it orders operators along the contour."))
                :attributes (list :ordered t :indent 2)))))
           (layout nil))
      (eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 400 :height 400)
        (let ((metrics (eikonal.editor.base:make-clim-metrics stream)))
          (setf layout (eikonal.typesetting:typeset-document
                        document metrics :width 260))))
      (let* ((lines (mapcan #'collect-lines
                            (coerce (eikonal.typesetting:layout-lines layout) 'list)))
             (tail (member-if #'line-prefix-box lines))
             (first-line (first tail))
             (continuation (second tail))
             (prefix (and first-line (line-prefix-box first-line))))
        (format t "~&@@@ lines=~d prefix=~s text-x=~s cont-x=~s~%"
                (length lines)
                (and prefix (box-text prefix))
                (and first-line (line-text-start-x first-line))
                (and continuation (line-first-x continuation)))
        (check "第一行有生成标记（圆点 / 编号）"
               (and prefix (stringp (box-text prefix)) (plusp (length (box-text prefix))))
               (format nil "prefix=~s" (and prefix (box-text prefix))))
        (check "列表项确实换行"
               (and continuation t)
               (format nil "lines=~d" (length lines)))
        (check "续行左缘与第一行文字左缘对齐（悬挂缩进）"
               (and continuation first-line
                    (< (abs (- (line-first-x continuation)
                               (line-text-start-x first-line)))
                       0.51))
               (format nil "text-x=~s cont-x=~s first-x=~s"
                       (and first-line (line-text-start-x first-line))
                       (and continuation (line-first-x continuation))
                       (and first-line (line-first-x first-line))))))
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))))

(format t "~&@@@ LIST-HANGING-INDENT ~a failures=~d~%"
        (if (zerop *failures*) "OK" "FAILED") *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
