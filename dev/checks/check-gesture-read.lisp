(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(load (merge-pathnames "support.lisp" *load-truename*))

(defun key-event (name character &optional (modifiers 0))
  (make-instance 'eikonal.clim:key-press-event
                 :sheet nil :x 0 :y 0
                 :key-name name
                 :modifier-state modifiers
                 :key-character character))

(let ((control eikonal.clim.internals::+control-key+)
      (meta eikonal.clim.internals::+meta-key+)
      (shift eikonal.clim.internals::+shift-key+))
  (check "字符手势原样返回"
         (eql #\a (eikonal.editor.base::gesture-char-or-key-name #\a)))
  (check "关键字手势原样返回"
         (eq :kp-enter (eikonal.editor.base::gesture-char-or-key-name :kp-enter)))
  (check "事件有字符时取字符"
         (eql #\Tab (eikonal.editor.base::gesture-char-or-key-name
                     (key-event :tab #\Tab))))
  (check "事件没有字符时取键名"
         (eq :kp-enter (eikonal.editor.base::gesture-char-or-key-name
                        (key-event :kp-enter nil))))
  (check "Control 组合被识别"
         (eikonal.editor.base::gesture-command-modifier-p
          (key-event :n #\n control)))
  (check "Shift 不算命令修饰"
         (not (eikonal.editor.base::gesture-command-modifier-p
               (key-event :A #\A shift))))
  (check "C-n / M-p 判定共用同一读键"
         (and (eikonal.editor.base::gesture-control-key-p
               (key-event :n #\n control) '(:n))
              (eikonal.editor.base::gesture-meta-key-p
               (key-event :p #\p meta) '(:p)))))

(report-audit :label "裸手势读取")
