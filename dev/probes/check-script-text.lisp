;;; check-script-text.lisp --- 正文上下标 :SCRIPT 的样式/几何探针（手动运行）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-script-text.lisp
;;;
;;; 验证 CLIM-STYLE-CONTEXT 把 :SCRIPT :SUPER/:SUB 解成缩小字号 + 基线抬升，
;;; 排版引擎把它转成 text-box 的 RISE / 偏移后高度。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun context ()
  (eikonal.typesetting.clim::make-render-context
   :text-style (eikonal.clim:make-text-style :fix :roman 20)
   :ink (eikonal.clim:make-rgb-color 0.1 0.1 0.1)))

(defun resolve (attributes &key (base (context)))
  (eikonal.typesetting.clim:clim-style-context
   nil 0 0 attributes :stream nil :base-context base))

(defun style-size (style)
  (eikonal.clim:text-style-size style))

(let* ((resolved (resolve '(:script :super)))
       (style (getf resolved :text-style)))
  (check "上标字号缩到 0.7" (= 14 (style-size style))
         (format nil "~a" (style-size style)))
  (check "上标 rise 是正 0.35 正文字号"
         (= 7.0 (getf resolved :script-rise))
         (format nil "~s" (getf resolved :script-rise))))

(let* ((resolved (resolve '(:script :sub)))
       (style (getf resolved :text-style)))
  (check "下标字号缩到 0.7" (= 14 (style-size style))
         (format nil "~a" (style-size style)))
  (check "下标 rise 是负的"
         (= -3.0 (getf resolved :script-rise))
         (format nil "~s" (getf resolved :script-rise))))

(let ((resolved (resolve nil)))
  (check "普通正文样式不变"
         (and (= 20 (style-size (getf resolved :text-style)))
              (= 0.0 (getf resolved :script-rise)))))

(let* ((base (context))
       (style-context
         (lambda (node start end attributes)
           (declare (ignore node start end))
           (eikonal.typesetting.clim:clim-style-context
            nil 0 0 attributes :stream nil :base-context base)))
       (document
         (eikonal.document:make-simple-document
          :nodes (list (eikonal.document:make-text-run "x")
                       (eikonal.document:make-text-run
                        "2" :attributes '(:script :super)))))
       (layout (eikonal.typesetting:typeset-document
                document (eikonal.typesetting:make-fixed-metrics)
                :width 200 :style-context style-context))
       (boxes (eikonal.typesetting:layout-boxes-in layout 0 200))
       (super (second boxes)))
  (check "文档把 :SCRIPT 视为富文本"
         (eq :rich-text
             (eikonal.document:document-object-kind
              (eikonal.document:make-text-run
               "2" :attributes '(:script :super)))))
  (check "排版盒带抬升"
         (and (= 7.0 (eikonal.typesetting:text-box-rise super))
              (= 18.0 (eikonal.typesetting:box-height super))
              (= 0.0 (eikonal.typesetting:box-depth super)))
         (format nil "rise=~s height=~s depth=~s"
                 (eikonal.typesetting:text-box-rise super)
                 (eikonal.typesetting:box-height super)
                 (eikonal.typesetting:box-depth super))))

(finish-output)
(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ SCRIPT-TEXT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SCRIPT-TEXT-FAILED~%") (uiop:quit 1)))
