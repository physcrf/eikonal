;;; check-ask.lisp --- CG1.2: one-field inline accepting-values form.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-ask.lisp
;;;
;;; ASK opens an inline ACCEPTING-VALUES form and returns the submitted string.
;;; The probe uses the :AUTO-SUBMIT test seam (queue a submit event once the form
;;; is displayed) so the round-trip can be checked without a human.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *fields* nil)
(defvar *timeout-result* nil)
(defvar *invalid-result* nil)
(defvar *choose-one-result* nil)
(defvar *choose-many-result* nil)
(defvar *enforce-valid-result* nil)
(defvar *enforce-invalid-result* nil)
(defvar *theme-result* nil)
(defvar *cancel-result* nil)
(defvar *package-result* nil)
(defvar *error* nil)

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-ask :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*result*
            (ask "Probe name: " :default "probe" :auto-submit t))
    (error (condition)
      (setf cl-user::*error* condition))))
(define-internal-command (com-probe-ask-fields :command-table global-table) ()
  (setf cl-user::*fields* nil
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*fields*
            (ask-fields
             (list (list :name :name :prompt "Name: " :type 'string :default "probe"
                         :view eikonal.clim:+textual-dialog-view+)
                   (list :name :count :prompt "Count: " :type 'integer :default 7)
                   (list :name :choice :prompt "Choice: "
                         :type '(member "a" "b") :default "b")
                   (list :name :flag :prompt "Flag: " :type :boolean :default t)
                   (list :name :comp :prompt "Comp: "
                         :type '(eikonal.clim:completion ("a" "b")) :default "a"
                         :view eikonal.clim:+gadget-dialog-view+)
                   (list :name :path :prompt "Path: " :type :pathname
                         :default #p"/tmp/x"))
             :auto-submit t :style :compact))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-ask-timeout :command-table global-table) ()
  (setf cl-user::*timeout-result* nil
        cl-user::*error* nil)
  (handler-case
      (multiple-value-bind (value cancelled)
          (ask "Probe timeout: " :default "probe" :timeout 0.3)
        (setf cl-user::*timeout-result* (list value cancelled)))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-ask-invalid :command-table global-table) ()
  (setf cl-user::*invalid-result* nil
        cl-user::*error* nil)
  (handler-case
      (multiple-value-bind (result cancelled invalid)
          (ask-fields
           (list (list :name :count :prompt "Even count: " :type 'integer
                       :default 7 :validate #'evenp))
           :auto-submit t)
        (setf cl-user::*invalid-result* (list result cancelled invalid)))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-choose-one :command-table global-table) ()
  (setf cl-user::*choose-one-result* nil
        cl-user::*error* nil)
  (handler-case
      (multiple-value-bind (item cancelled)
          (choose-one '("x" "y") :default "y" :auto-submit t)
        (setf cl-user::*choose-one-result* (list item cancelled)))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-choose-many :command-table global-table) ()
  (setf cl-user::*choose-many-result* nil
        cl-user::*error* nil)
  (handler-case
      (multiple-value-bind (selected cancelled)
          (choose-many '("x" "y") :default '("x") :auto-submit t)
        (setf cl-user::*choose-many-result* (list selected cancelled)))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-ask-enforce-valid :command-table global-table) ()
  (setf cl-user::*enforce-valid-result* nil
        cl-user::*error* nil)
  (handler-case
      (multiple-value-bind (result cancelled invalid)
          (ask-fields
           (list (list :name :count :prompt "Even: " :type 'integer
                       :default 8 :validate #'evenp))
           :auto-submit t :enforce-validation t)
        (setf cl-user::*enforce-valid-result* (list result cancelled invalid)))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-ask-enforce-invalid :command-table global-table) ()
  (setf cl-user::*enforce-invalid-result* nil
        cl-user::*error* nil)
  (handler-case
      (multiple-value-bind (result cancelled invalid)
          (ask-fields
           (list (list :name :count :prompt "Even: " :type 'integer
                       :default 7 :validate #'evenp))
           :auto-submit t :enforce-validation t :max-attempts 1)
        (setf cl-user::*enforce-invalid-result* (list result cancelled invalid)))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-theme-choice :command-table global-table) ()
  (setf cl-user::*theme-result* nil
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*theme-result*
            (read-theme-name :names '("theme-a" "theme-b") :auto-submit t))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-choose-cancel :command-table global-table) ()
  (setf cl-user::*cancel-result* nil
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*cancel-result*
            (multiple-value-list
             (choose-one '("a" "b") :prompt "Cancel me: "
                         :cancel-predicate (lambda () t))))
    (error (condition)
      (setf cl-user::*error* condition))))

(define-internal-command (com-probe-package-choice :command-table global-table) ()
  (setf cl-user::*package-result* nil
        cl-user::*error* nil)
  (handler-case
      (setf cl-user::*package-result*
            (read-package-name "Package: " '("pkg-a" "pkg-b") :auto-submit t))
    (error (condition)
      (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(check "ASK 已导出" (fboundp 'eikonal.editor.base:ask))
(check "COMPACT 提示用字段名"
       (equal "name: "
              (eikonal.editor.base:ask-field-prompt
               '(:name :name :prompt "Long name: ") :compact)))
(check "默认提示用 :prompt"
       (equal "Long name: "
              (eikonal.editor.base:ask-field-prompt
               '(:name :name :prompt "Long name: ") nil)))
(check "ASK-FIELDS 已导出" (fboundp 'eikonal.editor.base:ask-fields))

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "eikonal ask probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ask))
       (wait-until (lambda () (or *result* *error*)))
       (if *error*
           (check "ASK 没有报错" nil (princ-to-string *error*))
           (check "ASK 返回表单默认值" (equal "probe" *result*)
                  (format nil "result=~s" *result*)))
       (setf *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ask-fields))
       (wait-until (lambda () (or *fields* *error*)))
       (if *error*
           (check "ASK-FIELDS 没有报错" nil (princ-to-string *error*))
           (check "ASK-FIELDS 返回六个字段的当前值"
                  (equal '((:name . "probe") (:count . 7) (:choice . "b")
                           (:flag . t) (:comp . "a") (:path . #p"/tmp/x"))
                         *fields*)
                  (format nil "fields=~s" *fields*)))
       (setf *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ask-timeout))
       (wait-until (lambda () (or *timeout-result* *error*)))
       (if *error*
           (check "ASK timeout 没有报错" nil (princ-to-string *error*))
           (check "ASK timeout 取消并返回默认值"
                  (equal '("probe" t) *timeout-result*)
                  (format nil "result=~s" *timeout-result*)))
       (setf *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ask-invalid))
       (wait-until (lambda () (or *invalid-result* *error*)))
       (if *error*
           (check "ASK-FIELDS 校验没有报错" nil (princ-to-string *error*))
           (check "ASK-FIELDS 报告校验失败的字段"
                  (equal '(((:count . 7)) nil (:count)) *invalid-result*)
                  (format nil "result=~s" *invalid-result*)))
       (setf *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-choose-one))
       (wait-until (lambda () (or *choose-one-result* *error*)))
       (if *error*
           (check "CHOOSE-ONE 没有报错" nil (princ-to-string *error*))
           (check "CHOOSE-ONE 返回默认项" (equal '("y" nil) *choose-one-result*)
                  (format nil "result=~s" *choose-one-result*)))
       (setf *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-choose-many))
       (wait-until (lambda () (or *choose-many-result* *error*)))
       (if *error*
           (check "CHOOSE-MANY 没有报错" nil (princ-to-string *error*))
           (check "CHOOSE-MANY 返回默认选中项" (equal '(("x") nil) *choose-many-result*)
                  (format nil "result=~s" *choose-many-result*)))
       (setf *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ask-enforce-valid))
       (wait-until (lambda () (or *enforce-valid-result* *error*)))
       (if *error*
           (check "校验通过的表单没有报错" nil (princ-to-string *error*))
           (check "校验通过时直接返回"
                  (equal '(((:count . 8)) nil nil) *enforce-valid-result*)
                  (format nil "result=~s" *enforce-valid-result*)))
       (setf *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-ask-enforce-invalid))
       (wait-until (lambda () (or *enforce-invalid-result* *error*)))
       (if *error*
           (check "强制校验（超限）没有报错" nil (princ-to-string *error*))
           (check "强制校验超限后返回失败字段"
                  (equal '(((:count . 7)) nil (:count)) *enforce-invalid-result*)
                  (format nil "result=~s" *enforce-invalid-result*)))
       (setf *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-theme-choice))
       (wait-until (lambda () (or *theme-result* *error*)))
       (if *error*
           (check "主题选择没有报错" nil (princ-to-string *error*))
           (check "read-theme-name 返回默认主题"
                  (equal "theme-a" *theme-result*)
                  (format nil "result=~s" *theme-result*)))
       (setf *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-choose-cancel))
       (wait-until (lambda () (or *cancel-result* *error*)) :seconds 5)
       (if *error*
           (check "CANCEL-PREDICATE 没有报错" nil (princ-to-string *error*))
           (check "CANCEL-PREDICATE 取消表单"
                  (equal '(nil t nil) *cancel-result*)
                  (format nil "result=~s" *cancel-result*)))
       (setf *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-package-choice))
       (wait-until (lambda () (or *package-result* *error*)))
       (if *error*
           (check "包名选择没有报错" nil (princ-to-string *error*))
           (check "read-package-name 返回默认包"
                  (equal "pkg-a" *package-result*)
                  (format nil "result=~s" *package-result*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.3)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ ASK：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ ASK-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ ASK-FAILED~%") (uiop:quit 1)))
