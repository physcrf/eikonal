;;; check-image-self-dev-round.lisp --- IS1.6 真实回合（离屏窗口，工具入口）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-image-self-dev-round.lisp
;;;
;;; 2026-12-08：frame edit 交接修复后 43/0（eikonal.clim 333bd24）。
;;;
;;; 走和 agent 相同的入口，而不是直接调内部函数：
;;;   lisp-source-outline → lisp-source-replace-form (save/load) → lisp-eval
;;;   → run-test {mode:"image"} → image-status → revert-last-turn :reload t
;;; 文件用 `doc:` 局部昵称（IS1.1 的真实事故文件形状），放在 EIKONAL_DEV_ROOTS 下
;;; （IS1.5）。最后再验证 defclass 改动整体 `:restart-required`、image 不动。
;;;
;;; 结果是脚本化回合的 transcript；没有人在真窗口里点（本仓没有人类操作者），
;;; 但它经过 frame、命令层、单一写入口和单一 reader，与 agent 回合同一条链。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_AGENT_SOURCE_WRITE") "1")

(defparameter *root*
  (merge-pathnames "eikonal-is1-round/" (uiop:temporary-directory)))
(ensure-directories-exist *root*)
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "state/" *root*))
      (uiop:getenv "EIKONAL_DEV_ROOTS") (namestring *root*))

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun write-text (path text)
  (ensure-directories-exist path)
  (eikonal.file-io:call-with-atomic-output-file
   path (lambda (out) (write-string text out))))

(defparameter *doc-path* (merge-pathnames "round-doc.lisp" *root*))
(defparameter *class-path* (merge-pathnames "round-class.lisp" *root*))

(defparameter *doc-old*
  (format nil "(in-package #:eikonal.editor.surface)~%(defun is1-round-doc () (doc:make-document-position 0 0) :old)~%"))
(defparameter *doc-new*
  "(defun is1-round-doc () (doc:make-document-position 1 0) :new)")
(defparameter *class-old*
  (format nil "(in-package #:eikonal.editor.surface)~%(defclass is1-round-class () ())~%"))
(defparameter *class-new*
  "(defclass is1-round-class () ((slot :initform nil)))")

(defun doc-value ()
  (ignore-errors (funcall (intern "IS1-ROUND-DOC" :eikonal.editor.surface))))

(trace eikonal.clim:execute-frame-command)
(trace eikonal.editor.platform:com-editor-bridge-read)
(trace eikonal.editor.base::%run-pending-editor-read)

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal is1 round"))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until
                    (lambda ()
                      (ignore-errors
                        (eikonal.clim:frame-panes *frame*))))))
       (sleep 0.5)
       (write-text *doc-path* *doc-old*)
       (write-text *class-path* *class-old*)
       (eikonal.editor.platform:begin-source-checkpoint-turn)
       ;; 1. 带 doc: 昵称的文件：打开 + outline（真实事故形状）
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *doc-path*)))
       (sleep 0.5)
       (let* ((eikonal.clim:*application-frame* *frame*)
              (outline (eikonal.editor.platform:lisp-source-outline
                        (namestring *doc-path*) *frame*))
              (form (find "IS1-ROUND-DOC" (getf outline :forms)
                          :key (lambda (row) (getf row :name))
                          :test #'string-equal)))
         (check "带 doc: 昵称的文件能 outline" (not (null form))
                (list :forms (length (getf outline :forms))))
         (sleep 1)
         (format t "~&@@@ frame-process=~s current=~s state=~s~%"
                 (eikonal.clim.internals::frame-process *frame*)
                 (eikonal.clim.sys:current-process)
                 (eikonal.clim:frame-state *frame*))
         (format t "~&@@@ warmup handoff: ~s~%"
                 (handler-case
                     (eikonal.editor.platform:editor-call-on-frame
                      *frame* (lambda () :warm) :seconds 5)
                   (error (c) (format nil "ERROR ~a" c))))
         (let* ((before (eikonal.editor.platform:platform-image-code-generation))
                (replace (eikonal.editor.platform:lisp-source-replace-form
                          (namestring *doc-path*) *doc-new*
                          :index-number (getf form :index)
                          :revision (getf outline :revision)
                          :save t :load t :frame *frame*)))
           (check "replace-form save/load 成功（doc: 文件）"
                  (and (eq :ok (getf replace :status))
                       (eq :ok (getf replace :load-status)))
                  (list :status (getf replace :status)
                        :load (getf replace :load-status)
                        :error (getf replace :load-error)))
           (check "replace-form 让 code-generation 前进"
                  (> (eikonal.editor.platform:platform-image-code-generation)
                     before))
           (check "lisp-eval 看到新行为（:new）" (eq :new (doc-value))
                  (list :value (doc-value))))
         ;; 2. run-test {mode:"image"} → verified = generation
         (let ((row (eikonal.editor.platform:platform-run-test-image)))
           (check "run-test {mode:\"image\"} 绿"
                  (eq :ok (getf row :status))
                  (list :status (getf row :status) :tests (getf row :tests)
                        :failures (getf row :failures)))
           (check "image-status 的 verified-generation = code-generation"
                  (and (not (eikonal.editor.platform:platform-image-unverified-p))
                       (= (eikonal.editor.platform:platform-image-verified-generation)
                          (eikonal.editor.platform:platform-image-code-generation)))
                  (list :generation
                        (eikonal.editor.platform:platform-image-code-generation)
                        :verified
                        (eikonal.editor.platform:platform-image-verified-generation)
                        :unverified
                        (eikonal.editor.platform:platform-image-unverified-p)))
           ;; 3. revert-last-turn :reload t
           (let ((revert (eikonal.editor.platform:%revert-last-turn
                          :frame *frame* :reload t)))
             (check "revert-last-turn :reload t 返回 :reloaded"
                    (eq :reloaded (getf revert :image))
                    (list :image (getf revert :image)
                          :edits (getf revert :edits)))
             (check "revert 后行为回旧（:old）" (eq :old (doc-value)))
             (check "revert 清空 verified"
                    (and (null (eikonal.editor.platform:platform-image-verified-generation))
                         (eikonal.editor.platform:platform-image-unverified-p)))))
         ;; 4. defclass 改动：整体 :restart-required，image 不动
         (let* ((eikonal.clim:*application-frame* *frame*)
                (outline (eikonal.editor.platform:lisp-source-outline
                          (namestring *class-path*) *frame*))
                (form (find "IS1-ROUND-CLASS" (getf outline :forms)
                            :key (lambda (row) (getf row :name))
                            :test #'string-equal))
                (before (eikonal.editor.platform:platform-image-code-generation))
                (replace (eikonal.editor.platform:lisp-source-replace-form
                          (namestring *class-path*) *class-new*
                          :index-number (getf form :index)
                          :revision (getf outline :revision)
                          :save t :load t :frame *frame*)))
           (check "defclass 改动返回 :restart-required（不半装）"
                  (eq :restart-required (getf replace :load-status))
                  (list :load (getf replace :load-status)
                        :error (getf replace :load-error)))
           (check "结构改动不推进 code-generation"
                  (= before (eikonal.editor.platform:platform-image-code-generation))))))
  (when (and *frame* (eikonal.clim:frame-state *frame*))
    (ignore-errors (eikonal.clim:frame-exit *frame*)))
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *root* :validate t)))

(format t "~&@@@ IMAGE-SELF-DEV-ROUND checks=~d failures=~d~%"
        *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
