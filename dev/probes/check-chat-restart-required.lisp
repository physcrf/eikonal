;;; check-chat-restart-required.lisp --- CF1.7 结构改动返回待重启，不是红色装载失败。
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-chat-restart-required.lisp
;;;
;;; 实际会话里 11 条 “RUNTIME_COMPILE_REFUSED ... 文件级装载不安全”来自
;;; lisp-load {op:"load-file"}。这里用真正的工具定义加载含顶层 DEFSTRUCT 的文件：
;;; 结果必须是 RESTART_REQUIRED（工具调用本身成功），列出文件与待验证项，且不执行
;;; 文件里排在结构 form 前面的 defun；同一文件再装载不产生重复 pending 项。
(cl:in-package #:cl-user)

(defparameter *state*
  (merge-pathnames "eikonal-chat-restart-required/state/" #p"/tmp/"))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)
(defparameter *root*
  (merge-pathnames "eikonal-chat-restart-required/sources/" #p"/tmp/"))
(when (uiop:directory-exists-p *root*)
  (uiop:delete-directory-tree *root* :validate t))
(ensure-directories-exist *root*)
(defparameter *source* (merge-pathnames "structural.lisp" *root*))
(defparameter *write-source* (merge-pathnames "write-structural.lisp" *root*))
(with-open-file (out *source* :direction :output :if-exists :supersede
                              :external-format :utf-8)
  (write-line "(in-package #:cl-user)" out)
  (write-line "(defun cf1-restart-probe-fn () :should-not-load)" out)
  (write-line "(defstruct cf1-restart-probe-struct slot)" out))
(with-open-file (out *write-source* :direction :output :if-exists :supersede
                                   :external-format :utf-8)
  (write-line "(in-package #:cl-user)" out)
  (write-line "(defun cf1-write-probe-fn () :old)" out))

(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))
(setf (uiop:getenv "EIKONAL_DEV_ROOTS") (namestring *root*))
(setf (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1")
(setf (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") "1")
(setf (uiop:getenv "EIKONAL_AGENT_TRUST") "trusted")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.editor.api"
                      "eikonal.chat.harness")
                :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun tool-definition (name)
  (find name (eikonal.chat.harness::%editor-tool-group-4)
        :key (lambda (definition)
               (nth-value 0 (eikonal.harness.util.json:json-object-field
                             definition "name")))
        :test #'string=))

(defun tool-execute (name &rest args)
  (let* ((definition (tool-definition name))
         (execute (nth-value 0 (eikonal.harness.util.json:json-object-field
                                 definition "execute")))
         (value (funcall execute args nil)))
    (values (nth-value 0 (eikonal.harness.util.json:json-object-field
                          value "text"))
            value)))

(eikonal.selfmod:selfmod-clear-pending-restart)
(multiple-value-bind (text value)
    (tool-execute "lisp-load-file" "file" (namestring *source*))
  (declare (ignore value))
  (check "含 DEFSTRUCT 的 lisp-load-file 返回 RESTART_REQUIRED"
         (and (search "RESTART_REQUIRED" text)
              (search "当前 image 未装载" text)
              (not (search "RUNTIME_COMPILE_REFUSED" text)))
         text)
  (check "待重启结果列出文件与待验证项"
         (and (search "affected file" text)
              (search (file-namestring *source*) text)
              (search "pending verification" text)
              (search "lisp-inspect" text))
         text))
(check "结构 form 前面的 defun 没有装入"
       (let ((symbol (find-symbol "CF1-RESTART-PROBE-FN" "CL-USER")))
         (or (null symbol) (not (fboundp symbol)))))
(let ((state (eikonal.selfmod:selfmod-pending-restart-state)))
  (check "pending-restart 记下文件与验证"
         (and state
              (some (lambda (target)
                      (search (file-namestring *source*) (princ-to-string target)))
                    (getf state :targets))
              (getf state :pending-verification))
         (format nil "~s" state))
  (let ((before (length (getf state :targets))))
    (tool-execute "lisp-load-file" "file" (namestring *source*))
    (check "同一文件重复装载不重复记 pending 项"
           (= before
              (length (getf (eikonal.selfmod:selfmod-pending-restart-state)
                            :targets)))
           (format nil "before=~a after=~a" before
                   (length (getf (eikonal.selfmod:selfmod-pending-restart-state)
                                 :targets))))))

;; 真失败仍是失败，别被 RESTART_REQUIRED 吞掉。
(handler-case
    (progn
      (tool-execute "lisp-load-file" "file"
                    (namestring (merge-pathnames "missing.lisp" *root*)))
      (check "找不到文件仍是失败" nil "no error"))
  (error (condition)
    (let ((text (princ-to-string condition)))
      (check "找不到文件仍是失败"
             (and (search "找不到要装载的文件" text)
                  (not (search "RESTART_REQUIRED" text)))
             text))))


;;; --- 写文件路径：lisp-source write-file 保存含 DEFSTRUCT 的文本后 load。
;;; 工具结果应为 RESTART_REQUIRED（工具调用成功），文件在盘上但 image 没装。
(defvar *frame* nil)
(defvar *process* nil)
(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "chat restart required"))
       (check "离屏 editor frame 起来"
              (loop repeat 9000
                    until (and *frame* (eikonal.editor.api:editor-window *frame*))
                    do (sleep 0.01)
                    finally (return (and *frame*
                                         (eikonal.editor.api:editor-window *frame*)))))
       (check "frame 进入 enabled"
              (loop repeat 2000
                    until (eq (eikonal.clim:frame-state *frame*) :enabled)
                    do (sleep 0.01)
                    finally (return (eq (eikonal.clim:frame-state *frame*) :enabled))))
       (let* ((outline (eikonal.editor.platform:lisp-source-outline
                        (namestring *write-source*) *frame*))
              (revision (getf outline :revision))
              (form (find "CF1-WRITE-PROBE-FN" (getf outline :forms)
                          :key (lambda (entry) (getf entry :name))
                          :test #'string-equal))
              (new-text "(defstruct cf1-source-restart-struct y)")
              (row (eikonal.editor.platform::editor-call-on-frame
                    *frame*
                    (lambda ()
                      (let ((eikonal.clim:*application-frame* *frame*))
                        (eikonal.editor.platform:lisp-source-replace-form
                         (namestring *write-source*) new-text
                         :index-number (getf form :index)
                         :revision revision :save t :load t :frame *frame*)))
                    :seconds 30 :label "source-write")))
         (check "含 DEFSTRUCT 的 replace-form 返回 :restart-required"
                (eq (getf row :load-status) :restart-required)
                (format nil "~s" row))
         (check "含 DEFSTRUCT 的 replace-form 渲染为 RESTART_REQUIRED"
                (let ((text (eikonal.chat.harness::%restart-required-text
                             :condition (getf row :restart-condition)
                             :path (or (getf row :save-path) (getf row :path))
                             :pending (getf row :restart-required))))
                  (and (search "RESTART_REQUIRED" text)
                       (search "当前 image 未装载" text)
                       (not (search "RUNTIME_COMPILE_REFUSED" text))))
                (format nil "~s" (getf row :load-error)))
         (check "lisp-source replace-form 的工具文案用 RESTART_REQUIRED"
                (let ((text (eikonal.chat.harness::%lisp-source-replace-text row)))
                  (and (search "RESTART_REQUIRED" text)
                       (not (search "RUNTIME_COMPILE_REFUSED" text))))
                (eikonal.chat.harness::%lisp-source-replace-text row))
         (check "replace-form 已把结构文本写到盘上"
                (search "cf1-source-restart-struct"
                        (uiop:read-file-string *write-source*)))
         (check "replace-form 的结构 form 没有装进 image"
                (null (find-class (find-symbol "CF1-SOURCE-RESTART-STRUCT"
                                               "CL-USER")
                                  nil)))
         (check "replace-form 的 pending 清单含该文件与验证"
                (let ((state (eikonal.selfmod:selfmod-pending-restart-state)))
                  (and (some (lambda (target)
                               (search (file-namestring *write-source*)
                                       (princ-to-string target)))
                             (getf state :targets))
                       (getf state :pending-verification))
                  (format nil "~s" state)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ CHAT-RESTART-REQUIRED：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ CHAT-RESTART-REQUIRED-~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
