;;; check-title-center.lisp --- 文档标题整行居中；标题/章节标题是整行块，删字后位置跟着变。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-title-center.lisp
;;;
;;; 用户 2026-12-24：「标题应该自动居中，我删除了其中一些内容，位置没有变化。我觉得标题
;;; 和章节应该不是一个宽度有限的块，而应该是宽度无限的整行」。
;;;
;;; 契约：
;;;   * 页头 :title 物化出的标题块（:heading + :title t）在整幅可用宽里水平居中：
;;;     行长中点 = 可用宽中点。
;;;   * 标题块和章节标题块的块盒宽度 = 可用宽（整行，不是贴着文字宽的有限块）。
;;;   * 删字后重新排版，标题文字的中点仍在可用宽中点，左缘随文字变短右移。
;;;   * 正文段落仍左对齐（居中只属于标题）。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.clim.raster-image" :silent t)
      (ql:quickload "eikonal.eikon" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪~%") (finish-output)

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (ensure-directories-exist "/tmp/eikonal/")
  (with-open-file (out "/tmp/eikonal/title-center.log"
                       :direction :output :if-exists :append
                       :if-does-not-exist :create)
    (format out "~:[FAIL~;ok  ~] ~a~@[ | ~a~]~%" ok name detail))
  (finish-output)
  ok)

(defparameter *measure* 500)

(defun layout-of (title)
  "按宽度 *MEASURE* 排一份带标题块 + 章节标题 + 正文的文档。"
  (let* ((document (eikonal.eikon::make-eikon-document
                    :fields (list (cons "title" title))
                    :nodes (list (eikonal.document:make-block
                                  :heading
                                  (list (eikonal.document:make-text-run "Intro"))
                                  :attributes (list :level 1))
                                 (eikonal.document:make-line-break)
                                 (eikonal.document:make-text-run "Body text."))))
         (layout nil))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern
        (stream :width *measure* :height 400)
      (let ((metrics (eikonal.editor.base:make-clim-metrics stream)))
        (setf layout (eikonal.typesetting:typeset-document
                      document metrics :width *measure*))))
    layout))

(defun content-lines (layout)
  (coerce (eikonal.typesetting:layout-content-lines layout) 'list))

(defun line-text-boxes (line)
  (remove-if-not (lambda (box)
                   (typep box 'eikonal.typesetting:text-box))
                 (eikonal.typesetting::content-line-boxes line)))

(defun line-text (line)
  (with-output-to-string (out)
    (dolist (box (line-text-boxes line))
      (write-string (eikonal.typesetting:text-box-string box) out))))

(defun line-extent (line)
  "该行文字盒的 (values 左缘 右缘)；坐标是版面绝对 x。"
  (let* ((boxes (line-text-boxes line))
         (line-x (eikonal.typesetting::content-line-x line)))
    (when boxes
      (let ((first (first boxes))
            (last (car (last boxes))))
        (values (+ line-x (eikonal.typesetting:box-x first))
                (+ line-x (eikonal.typesetting:box-x last)
                   (eikonal.typesetting:box-width last)))))))

(defun line-by-text (layout needle)
  (find-if (lambda (line)
             (search needle (line-text line)))
           (content-lines layout)))

(defun title-extent (layout needle)
  "包含 NEEDLE 的行文字的 (values 左缘 右缘)；找不到行时 NIL。"
  (let ((line (line-by-text layout needle)))
    (and line (line-extent line))))

(defun heading-block-widths (layout)
  (let ((widths '()))
    (eikonal.typesetting:map-box-tree
     layout
     (lambda (box bx by line)
       (declare (ignore bx by line))
       (when (and (typep box 'eikonal.typesetting:block-box)
                  (eq (eikonal.typesetting:block-box-kind box) :heading))
         (push (eikonal.typesetting:box-width box) widths))))
    (nreverse widths)))

(defun run ()
  (let* ((long-title "A Very Long Document Title Here")
         (long-layout (layout-of long-title))
         (long-line (line-by-text long-layout long-title))
         (long-widths (heading-block-widths long-layout)))
    (check "标题行存在且独占一行"
           (and long-line
                (string= (string-trim " " (line-text long-line)) long-title))
           (format nil "lines=~s"
                   (mapcar #'line-text (content-lines long-layout))))
    (multiple-value-bind (left right) (title-extent long-layout long-title)
      (let ((center (and left (/ (+ left right) 2.0))))
        (check "标题文字在整幅可用宽里居中（中点 = 250）"
               (and center (<= (abs (- center (/ *measure* 2.0))) 1.0))
               (format nil "left=~@[~,1f~] right=~@[~,1f~] center=~@[~,1f~] measure=~,1f"
                       left right center *measure*))))
    (check "标题块和章节标题块的块盒宽度 = 可用宽（整行）"
           (and (= (length long-widths) 2)
                (every (lambda (w) (<= (abs (- w *measure*)) 1.0)) long-widths))
           (format nil "heading-widths=~s" long-widths))
    (let* ((short-title "Short Title")
           (short-layout (layout-of short-title)))
      (multiple-value-bind (s-left s-right)
          (title-extent short-layout short-title)
        (let ((s-center (and s-left (/ (+ s-left s-right) 2.0))))
          (check "删字后标题仍居中（中点 = 250）"
                 (and s-center (<= (abs (- s-center (/ *measure* 2.0))) 1.0))
                 (format nil "left=~@[~,1f~] right=~@[~,1f~] center=~@[~,1f~]"
                         s-left s-right s-center))
          (multiple-value-bind (long-left)
              (title-extent long-layout long-title)
            (check "删字后标题左缘右移（位置跟着文字长度变）"
                   (and long-left s-left (> (- s-left long-left) 20.0))
                   (format nil "long-left=~@[~,1f~] short-left=~@[~,1f~]"
                           long-left s-left)))))
      (multiple-value-bind (body-left body-right)
          (title-extent short-layout "Body text.")
        (declare (ignore body-right))
        (check "正文段落不居中（仍左对齐）"
               (and body-left (< body-left 1.0))
               (format nil "body-left=~@[~,1f~]" body-left))))))

(handler-case (run)
  (error (e)
    (incf *failures*)
    (format t "~&@@@ ERROR: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (ignore-errors (sb-debug:print-backtrace :count 18))))

(format t "~&@@@ 失败项：~s~%" (reverse *failed*))
(format t "~&@@@ TITLE-CENTER：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ TITLE-CENTER-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ TITLE-CENTER-FAILED~%") (uiop:quit 1)))
