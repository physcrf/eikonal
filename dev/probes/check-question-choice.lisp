;;; check-question-choice.lisp --- CG1.2: question choice via CLIM choosers.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-question-choice.lisp
;;;
;;; READ-QUESTION-CHOICE now asks single-select questions with CHOOSE-ONE and
;;; multi-select ones with CHOOSE-MANY (recommended preselected); PENDING feeds
;;; the cancel predicate.  Offscreen, :AUTO-SUBMIT picks the default.

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail) ok)

(defvar *frame* nil) (defvar *process* nil) (defvar *answer* nil) (defvar *error* nil)

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100)) until (funcall predicate) do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-question-choice :command-table global-table) ()
  (setf cl-user::*answer* nil cl-user::*error* nil)
  (handler-case
      (setf cl-user::*answer*
            (multiple-value-list
             (eikonal.editor.chat::read-question-choice
              eikonal.clim:*application-frame*
              (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
              nil 1 1
              '(:question "Pick one?" :options #((:label "A") (:label "B")))
              :auto-submit t)))
    (error (condition) (setf cl-user::*error* condition))))
(define-internal-command (com-probe-question-choice-multi :command-table global-table) ()
  (setf cl-user::*answer* nil cl-user::*error* nil)
  (handler-case
      (setf cl-user::*answer*
            (multiple-value-list
             (eikonal.editor.chat::read-question-choice
              eikonal.clim:*application-frame*
              (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
              nil 1 1
              '(:question "Pick many?" :multi-select t
                :options #((:label "A") (:label "B (recommended)")))
              :auto-submit t)))
    (error (condition) (setf cl-user::*error* condition))))

(cl:in-package #:cl-user)

;; 形状回归（2026-12-14）：`:OPTIONS' 的容器形状是后端定的，`tool-ask-user' 那条路
;; 给的不一定是 vector。以前 OPTION-LABELS 写死 `across'，碰到 list 就
;; `The value (...) is not of type VECTOR'，从 %APPEND-QUESTION-CARD 炸出去后被
;; COM-ANSWER-USER-QUESTION 咽掉：界面只剩半张卡片，键全部不路由（「选择框卡死」）。
(check "list 形状的 :options 也读得出标签"
       (equal '("甲" "乙")
              (ignore-errors
                (eikonal.editor.chat:option-labels
                 (list :options (list (list :label "甲") (list :label "乙"))))))
       "list / vector 两种容器都要认")

;; 同一根因的第三处（2026-12-14，票 20261214-113730-4703）：`QUESTION-CARD-TEXT`
;; 对请求的 `:QUESTIONS' 也写死了 `across'；list 形状的请求会在拼卡片正文时抛
;; type-error，同样是「卡片画一半、键全不路由」。
(check "list 形状的 :questions 也拼得出卡片正文"
       (let ((text (ignore-errors
                     (eikonal.editor.chat:question-card-text
                      (list :questions
                            (list (list :header "标题" :question "甲?")))))))
         (and (stringp text)
              (search "甲?" text)
              (search "1)" text)))
       "list / vector 两种容器都要认；正文只写问题不抄选项")

;; 选项说明（2026-12-15）：`:OPTIONS' 里的 :DESCRIPTION 与标签一一对应，
;; 选择框按行高把它画在标签下面（缺省 NIL 不影响纯选项）。
(check "选项说明与标签一一对应"
       (equal '("说明甲" nil "说明丙")
              (ignore-errors
                (eikonal.editor.chat::option-descriptions
                 (list :options
                       (list (list :label "甲" :description "说明甲")
                             (list :label "乙")
                             (list :label "丙" :description "说明丙"))))))
       "缺说明的选项给 NIL，list / vector 两种容器都要认")

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "question-choice probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame* (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))))
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-question-choice))
       (wait-until (lambda () (or *answer* *error*)))
       (if *error*
           (check "QUESTION-CHOICE 没有报错" nil (princ-to-string *error*))
           (check "单选用 CHOOSE-ONE 返回默认项"
                  (equal '(("A") nil nil) *answer*)
                  (format nil "answer=~s" *answer*)))
       (setf *answer* nil *error* nil)
       (eikonal.clim:execute-frame-command *frame*
                                          '(eikonal.editor.base::com-probe-question-choice-multi))
       (wait-until (lambda () (or *answer* *error*)))
       (if *error*
           (check "多选没有报错" nil (princ-to-string *error*))
           (check "多选用 CHOOSE-MANY 预选推荐项"
                  (equal '(("B (recommended)") nil nil) *answer*)
                  (format nil "answer=~s" *answer*))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ QUESTION-CHOICE：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ QUESTION-CHOICE-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ QUESTION-CHOICE-FAILED~%") (uiop:quit 1)))
