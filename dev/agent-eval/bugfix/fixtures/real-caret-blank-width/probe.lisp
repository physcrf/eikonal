;;; check-blank-caret-width.lisp --- 空处光标宽必须是半角字符的步进宽。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-blank-caret-width.lisp
;;;
;;; 用户 2026-12-15：「光标在输入框空白处宽度还是全角字符的」。
;;; 聊天输入框（:CHAT 18）实测：STREAM-STRING-WIDTH "0" = 10（步进宽），
;;; STREAM-CHARACTER-WIDTH #\0 = 12（字形盒宽，含边距），行高 ascent+descent = 21.1
;;; （cap = 11）。旧代码取字符盒宽再被 cap 压成 11，空处光标一直比半角宽 10%；
;;; 新代码取步进宽 → 10。这里用一个假 stream 复现实测字宽，不依赖离屏字体。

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
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defclass probe-blank-caret-stream () ())

(defmethod eikonal.clim:stream-string-width ((stream probe-blank-caret-stream)
                                             character &key start end text-style)
  (declare (ignore stream start end text-style))
  (cond ((string= character "0") 10)
        ((string= character "中") 18)
        (t 10)))

(defmethod eikonal.clim:stream-character-width ((stream probe-blank-caret-stream)
                                                character &key text-style)
  (declare (ignore stream text-style))
  (cond ((eql character #\0) 12)
        ((eql character #\中) 22)
        (t 12)))

(when (uiop:getenv "OLD_BLANK_CARET")
  ;; 旧公式：STREAM-CHARACTER-WIDTH #\0 = 12（字形盒宽）再被行高一半 11 封顶。
  (setf (fdefinition 'eikonal.editor.surface:document-surface-blank-caret-width)
        (lambda (pane ascent descent)
          (let* ((height (+ (or ascent 0) (or descent 0)))
                 (cap (round (* height 0.5)))
                 (half (handler-case (eikonal.clim:stream-character-width pane #\0)
                         (error () nil))))
            (max 2 (or (and half (plusp half) (min half cap)) cap))))))

(handler-case
    (let* ((pane (make-instance 'probe-blank-caret-stream))
           (advance (eikonal.clim:stream-string-width pane "0"))
           (box (eikonal.clim:stream-character-width pane #\0))
           (blank (eikonal.editor.surface:document-surface-blank-caret-width
                   pane 16.704 4.392)))
      (format t "~&@@@ 参考：advance=~a box=~a blank=~a~%" advance box blank)
      (check "半角字符步进宽是 10，字形盒宽是 12（前提）"
             (and (eql advance 10) (eql box 12))
             (format nil "advance=~s box=~s" advance box))
      (check "空处光标宽 = 半角字符步进宽 10（不是盒宽/行高一半 11）"
             (and (eql blank 10) (eql blank advance))
             (format nil "blank=~s" blank))
      (check "空处光标宽明显小于全角字符宽 18"
             (< blank 18)
             (format nil "blank=~s" blank)))
  (error (e)
    (format t "~&@@@ 探针异常：~a~%" e)))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ BLANK-CARET-WIDTH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BLANK-CARET-WIDTH-FAILED~%") (uiop:quit 1)))
