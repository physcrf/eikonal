;;; check-blank-caret-width.lisp --- 空处（行尾/块尾/空行）光标宽 = 正文平均字宽。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-blank-caret-width.lisp
;;;
;;; 用户 2026-12-26：「为什么在句尾（光标现在的位置）光标的宽度似乎是个全角宽度」。
;;; 实测 :PROSE :ROMAN 18：小写字母平均步进 9px，「0」步进 10px，句号 4px，全角汉字 18px。
;;; 空处光标原来是量「0」的步进宽 = 10px，比周围小写字母宽一截，看着像全角块；
;;; 现在量小写字母的平均步进（ABC…Z 共 26 字的 STREAM-STRING-WIDTH / 26），贴着正文平均字宽。
;;;
;;; 这里用一个假 stream 复现实测字宽，不依赖离屏字体。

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

(defparameter *probe-advance*
  (let ((table (make-hash-table)))
    (loop for ch across "abcdefghijklmnopqrstuvwxyz" do (setf (gethash ch table) 9))
    (setf (gethash #\0 table) 10
          (gethash #\中 table) 18
          (gethash #\Space table) 5)
    table))

(defun probe-advance (character)
  (or (gethash character *probe-advance*) 10))

;; 2026-12-24 起 DOCUMENT-SURFACE-BLANK-CARET-WIDTH 先问 SHEET-GRAFTED-P（未 graft 的
;; sheet 量不出字宽，退回 CAP 兜底）；假 stream 要自己回答「已 graft」。
(defmethod eikonal.clim:sheet-grafted-p ((stream probe-blank-caret-stream))
  (declare (ignore stream))
  t)

(defmethod eikonal.clim:stream-string-width ((stream probe-blank-caret-stream)
                                             string &key start end text-style)
  (declare (ignore stream start end text-style))
  (loop for i from 0 below (length string) sum (probe-advance (char string i))))

(defmethod eikonal.clim:stream-character-width ((stream probe-blank-caret-stream)
                                                character &key text-style)
  (declare (ignore stream text-style))
  (cond ((eql character #\0) 12)
        ((eql character #\中) 22)
        (t 12)))

(when (uiop:getenv "OLD_BLANK_CARET")
  ;; 旧公式：量 "0" 的步进宽（10）再被行高一半封顶。
  (setf (fdefinition 'eikonal.editor.surface:document-surface-blank-caret-width)
        (lambda (pane ascent descent)
          (let* ((height (+ (or ascent 0) (or descent 0)))
                 (cap (round (* height 0.5)))
                 (half (handler-case (eikonal.clim:stream-string-width pane "0")
                         (error () nil))))
            (max 2 (or (and half (plusp half) (min half cap)) cap))))))

(handler-case
    (let* ((pane (make-instance 'probe-blank-caret-stream))
           (lower (eikonal.clim:stream-string-width pane "abcdefghijklmnopqrstuvwxyz"))
           (mean (round (/ lower 26)))
           (zero (eikonal.clim:stream-string-width pane "0"))
           (box (eikonal.clim:stream-character-width pane #\0))
           (blank (eikonal.editor.surface:document-surface-blank-caret-width
                   pane 16.704 4.392))
           (capped (eikonal.editor.surface:document-surface-blank-caret-width
                    pane 6 4)))
      (format t "~&@@@ 参考：lower/26=~d zero=~a box=~a blank=~a capped=~a~%"
              mean zero box blank capped)
      (check "小写字母平均步进 9，「0」步进 10，字形盒宽 12（前提）"
             (and (eql mean 9) (eql zero 10) (eql box 12))
             (format nil "mean=~s zero=~s box=~s" mean zero box))
      (check "空处光标宽 = 正文平均字宽 9（不再是「0」的 10）"
             (eql blank 9)
             (format nil "blank=~s" blank))
      (check "空处光标宽窄于「0」的步进宽，也明显窄于全角 18"
             (and (< blank zero) (< blank 18))
             (format nil "blank=~s zero=~s" blank zero))
      (check "行高一半的封顶仍然生效（ascent 6 / descent 4 → 5）"
             (eql capped 5)
             (format nil "capped=~s" capped)))
  (error (e)
    (incf *failures*)
    (format t "~&@@@ 探针异常：~a~%" e)))

(format t "~&@@@ 探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ BLANK-CARET-WIDTH-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BLANK-CARET-WIDTH-FAILED~%") (uiop:quit 1)))
