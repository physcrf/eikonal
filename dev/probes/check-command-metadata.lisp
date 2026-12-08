;;; check-command-metadata.lisp --- CG1: public command parser metadata.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-command-metadata.lisp
;;;
;;; The application reads DEFINE-COMMAND's required/keyword argument lists
;;; through COMMAND-REQUIRED-ARGS / COMMAND-KEYWORD-ARGS instead of
;;; CLIMI::*COMMAND-PARSER-TABLE*.  Check a real command with one required
;;; argument and one without keyword arguments.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(check "COMMAND-REQUIRED-ARGS 已导出" (fboundp 'eikonal.clim:command-required-args))
(check "COMMAND-KEYWORD-ARGS 已导出" (fboundp 'eikonal.clim:command-keyword-args))
(check "ENSURE-COMPLETE-COMMAND 已导出" (fboundp 'eikonal.clim:ensure-complete-command))

(let ((required (eikonal.clim:command-required-args
                 'eikonal.editor.base::com-set-mode)))
  (check "com-set-mode 有一个必填参数"
         (and (= 1 (length required))
              (string-equal "MODE" (symbol-name (first (first required)))))
         (format nil "required=~s" required)))

(check "没有关键字的命令返回 NIL"
       (null (eikonal.clim:command-keyword-args
              'eikonal.editor.base::com-set-mode)))
(check "未定义命令返回 NIL"
       (null (eikonal.clim:command-required-args 'eikonal.editor.base::no-such-com)))

(format t "~&@@@ command metadata：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ COMMAND-METADATA-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ COMMAND-METADATA-FAILED~%") (uiop:quit 1)))
