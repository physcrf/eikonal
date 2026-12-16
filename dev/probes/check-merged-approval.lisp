;;; 合并工具的审批回归（2026-12-05 工具面收口）。
;;;
;;; 工具层把 lisp-load / lisp-source 收成一个入口后，审批请求里只剩执行名，op 在
;;; execution 的 ARGUMENTS 里。gate 必须把「这个 call-id 实际是原工具」记下来，
;;; 回答者才认得出免审名单与 grant 选项；否则 load-file 会重新弹面板、compile 丢掉
;;; 「本会话内允许」。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-merged-approval.lisp
;;;
;;; 断言：
;;;   1. lisp-load {op:"load-file"} 进回答者后自动放行，不弹面板，并记下会话 grant；
;;;   2. lisp-load {op:"compile"} 的审批面板带「本会话内允许」，选中后记 grant；
;;;   3. lisp-source {op:"replace-form"} 同样带 grant 选项；
;;;   4. 面板显示原工具名 + op，而不是只有合并名。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *probe-failures* 0)

(defun probe-check (name ok &optional detail)
  (format t "~&~:[FAIL~;ok  ~] ~a~@[ — ~a~]~%" ok name detail)
  (unless ok (incf *probe-failures*)))

(defun probe-exec (name args call-id agent)
  "The EXECUTION object native.tools hands a pre-execute listener."
  (eikonal.harness.native.tools:execution-from-plist
   (list :name name :call-id call-id :arguments args :agent agent)))

(defun probe-args (&rest pairs)
  "A wire JSON object: string keys, as the tool runtime builds them."
  pairs)

(defun probe-gate (exec)
  (eikonal.chat.harness::%editor-command-gate exec
                                               (lambda () (list :kind :allow))))

(defun probe-labels (question)
  (let* ((row (aref (getf question :questions) 0))
         (options (coerce (getf row :options) 'list)))
    (values (mapcar (lambda (option) (getf option :label)) options)
            (getf row :question))))

;; This probe calls the pre-execute gate directly, without a deployment.  Give
;; the gate a runtime-dev allow set so the tool-named agents below pass the U4
;; action-space check and reach the approval branch this probe is about.
(setf eikonal.chat.harness::*action-space-global*
      (list :mode :runtime-dev
            :allowed (eikonal.chat.harness::action-space-allowed-tools :runtime-dev)
            :registered (eikonal.chat.harness::action-space-allowed-tools :runtime-dev)))

;; 部署闸：门禁探针里没有编辑器包时 gate 把它当开着（见 LIVE-WRITE-GATE-OPEN-P）；
;; 有包时显式打开，免得探针被 :deny 挡在审批之前。
(let ((package (find-package "EIKONAL.EDITOR.BASE")))
  (when package
    (set (intern "*PLATFORM-RUNTIME-WRITE-ENABLED*" package) t)))

;;; 1. load-file：自动放行，不弹面板。
(let* ((agent (list :agent-load))
       (answer (probe-gate
                (probe-exec "lisp-load"
                            (probe-args "op" "load-file" "file" "/tmp/example.lisp")
                            "call_00_load" agent))))
  (probe-check 'load-file-gate-asks (eq (getf answer :kind) :ask)
               (format nil "answer=~s" answer))
  (let* ((asked 0)
         (eikonal.chat:*user-question-answerer*
           (lambda (&rest ignore)
             (declare (ignore ignore))
             (incf asked)
             nil))
         (outcome (eikonal.chat.harness::answer-approval-request
                   nil
                   (list :agent agent :tool-name "lisp-load"
                         :call-id "call_00_load")
                   nil)))
    (probe-check 'load-file-auto-allowed (eq outcome :allowed-once)
                 (format nil "outcome=~s" outcome))
    (probe-check 'load-file-no-panel (zerop asked)
                 (format nil "asked=~d" asked))
    (probe-check 'load-file-grant-recorded
                 (eikonal.chat.harness::live-write-granted-p agent))))

;;; 2. compile：面板带 grant 选项，显示 op；选中后记 grant。
(let* ((agent (list :agent-compile))
       (answer (probe-gate
                (probe-exec "lisp-load"
                            (probe-args "op" "compile"
                                        "form" "(defun probe-f () 1)")
                            "call_00_compile" agent))))
  (probe-check 'compile-gate-asks (eq (getf answer :kind) :ask)
               (format nil "answer=~s" answer))
  (let ((request (list :agent agent :tool-name "lisp-load"
                       :call-id "call_00_compile"
                       :reason (getf answer :reason))))
    (multiple-value-bind (labels question-text)
        (probe-labels (eikonal.chat.harness::approval-question request))
      (probe-check 'compile-offers-grant
                   (member "本会话内允许" labels :test #'string=)
                   (format nil "labels=~s" labels))
      (probe-check 'compile-question-shows-op
                   (and (search "lisp-load" question-text)
                        (search "compile" question-text))
                   question-text))
    (let ((eikonal.chat:*user-question-answerer*
            (lambda (&rest ignore)
              (declare (ignore ignore))
              (list :answers (vector (list :selected (list "本会话内允许")))))))
      (let ((outcome (eikonal.chat.harness::answer-approval-request
                      nil request nil)))
        (probe-check 'compile-grant-selected (eq outcome :allowed-once)
                     (format nil "outcome=~s" outcome))
        (probe-check 'compile-grant-recorded
                     (eikonal.chat.harness::live-write-granted-p agent))))))

;;; 3. replace-form：同样是写入口，grant 选项不能消失。
(let* ((agent (list :agent-source))
       (exec (probe-exec "lisp-source"
                         (probe-args "op" "replace-form"
                                     "path" "/tmp/example.lisp")
                         "call_00_replace" agent))
       (answer (probe-gate exec))
       (request (list :agent agent :tool-name "lisp-source"
                      :call-id "call_00_replace"
                      :reason (getf answer :reason))))
  (probe-check 'replace-form-gate-asks (eq (getf answer :kind) :ask)
               (format nil "answer=~s" answer))
  (multiple-value-bind (labels question-text) (probe-labels
                                               (eikonal.chat.harness::approval-question
                                                request))
    (probe-check 'replace-form-offers-grant
                 (member "本会话内允许" labels :test #'string=)
                 (format nil "labels=~s" labels))
    (probe-check 'replace-form-question-shows-op
                 (search "replace-form" question-text)
                 question-text)))

;;; 3b. patch-form / repair-attempt 也是写入口：必须和 replace-form 走同一条
;;; live-write 审批路径，面板显示原 op 并带 grant 选项。
(dolist (case '(("patch-form" . "call_00_patch")
                ("repair-attempt" . "call_00_repair")))
  (destructuring-bind (op . call-id) case
    (let* ((agent (list (intern (string-upcase op) :keyword)))
           (exec (probe-exec "lisp-source"
                             (probe-args "op" op "path" "/tmp/example.lisp")
                             call-id agent))
           (answer (probe-gate exec))
           (request (list :agent agent :tool-name "lisp-source"
                          :call-id call-id :reason (getf answer :reason))))
      (probe-check (list op :gate-asks) (eq (getf answer :kind) :ask)
                   (format nil "answer=~s" answer))
      (multiple-value-bind (labels question-text)
          (probe-labels (eikonal.chat.harness::approval-question request))
        (probe-check (list op :offers-grant)
                     (member "本会话内允许" labels :test #'string=)
                     (format nil "labels=~s" labels))
        (probe-check (list op :question-shows-op)
                     (and (search "lisp-source" question-text)
                          (search op question-text))
                     question-text)))))

;;; 4. session-reset 保持原来的放行（不在 live 写名单里，gate 交给下一个 listener）。
(let ((answer (probe-gate
               (probe-exec "lisp-source"
                           (probe-args "op" "session-reset")
                           "call_00_reset" (list :agent-reset)))))
  (probe-check 'session-reset-not-gated (eq (getf answer :kind) :allow)
               (format nil "answer=~s" answer)))

;;; 5. Merged schemas keep the required arguments of the tools they wrap.
(flet ((spec-has-field (spec field)
         (loop for key in (loop for tail on spec by #'cddr collect (car tail))
               thereis (and (stringp key) (string= key field)))))
  (let ((source-spec eikonal.chat.harness::+lisp-source-parameter-spec+)
        (editor-act-spec eikonal.chat.harness::+editor-act-parameter-spec+))
  (probe-check 'lisp-source-write-file-schema-has-text
               (spec-has-field source-spec "text"))
  (probe-check 'editor-act-verify-run-schema-has-finish-fields
               (every (lambda (field)
                        (spec-has-field editor-act-spec field))
                      '("bug" "kind" "level" "reproduced" "before" "after"
                        "probe_name" "probe_parent" "probe_head")))
  ;; The merged schema's only required field is OP; the finish fields belong to
  ;; verify-run and must be optional for edit/snapshot/input (2026-12-15 document
  ;; eval: every editor-act op was rejected for missing bug/kind/probe_*).
  (probe-check 'editor-act-only-op-is-required
               (equal (loop for (name value) on editor-act-spec by #'cddr
                            when (loop for (key item) on value by #'cddr
                                       thereis (and (stringp key)
                                                    (string-equal key "required")))
                              collect name)
                      '("op"))
               (format nil "required=~s"
                       (loop for (name value) on editor-act-spec by #'cddr
                             when (loop for (key item) on value by #'cddr
                                        thereis (and (stringp key)
                                                     (string-equal key "required")))
                               collect name)))))

(format t "~&@@@ MERGED-APPROVAL ~:[FAILED (~d)~;OK~]~%"
        (zerop *probe-failures*) *probe-failures*)
(uiop:quit (if (zerop *probe-failures*) 0 1))
