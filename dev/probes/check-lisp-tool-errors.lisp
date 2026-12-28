;;; check-lisp-tool-errors.lisp --- 三个 lisp-* 工具 error 的回归探针。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-lisp-tool-errors.lisp
;;;
;;; 覆盖 2026-12-24 从会话记录里发现的三个可避免 error：
;;;   1. lisp-inspect {op:"apropos"} 把 :documentation 字符串传给 FIRST；
;;;      带 docstring 的命中会报 not of type LIST。当前渲染取首行。
;;;   2. lisp-eval {op:"batch"} / eval-batch 省略 package 时，工具层传 ""；
;;;      platform-lisp-eval-batch 把 "" 当作包名 → “没有这个包 ”。空格不再算包名，
;;;      但仍要拒绝真正不存在的包。
;;;   3. lisp-source 联合 schema 只标 op 必填，写操作缺 revision 时内部只报
;;;      “missing required property revision”。dispatcher 在调用内层前给出
;;;      带 source-outline 指引的必填写法；会话 op 不受影响。
;;;
;;; 不联网、不调模型；离屏环境只用于加载 editor。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *state* (merge-pathnames "_eikonal-fasl/lisp-tool-errors-state/"
                                       (uiop:pathname-parent-directory-pathname
                                        (uiop:pathname-parent-directory-pathname
                                         (uiop:pathname-directory-pathname
                                          *load-truename*)))))
(when (uiop:directory-exists-p *state*)
  (uiop:delete-directory-tree *state* :validate t))
(ensure-directories-exist *state*)
(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen"
      (uiop:getenv "EIKONAL_AUTOSAVE") "0"
      (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE") "1"
      (uiop:getenv "EIKONAL_AGENT_TRUST") "trusted"
      (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload (list "eikonal.editor" "eikonal.chat.harness") :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (format t "~&@@@ 失败 ~a~@[  ~a~]~%" name detail))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

;;; --- 1. apropos：:documentation 是字符串，不是行列表。
(let ((row (list :symbols
                 (list (list :kind "FUNCTION"
                             :package "CL"
                             :name "CAR"
                             :documentation "Return the car of a cons.
Second line must not be rendered.")
                       (list :kind "VARIABLE"
                             :package "CL"
                             :name "NIL-DOC"
                             :documentation nil)))))
  (let* ((text (eikonal.chat.harness::%lisp-apropos-text row)))
    (check 'apropos-renders-string-documentation
           (and (search "Return the car of a cons." text)
                (not (search "Second line" text)))
           text)
    (check 'apropos-documentation-first-line
           (eikonal.chat.harness::%documentation-first-line
            (format nil "one~%two"))
           (format nil "~s" (eikonal.chat.harness::%documentation-first-line
                             (format nil "one~%two"))))
    (check 'apropos-skips-nil-documentation
           (and (search (format nil "VARIABLE CL:NIL-DOC~%") text)
                (not (search "NIL-DOC  " text)))
           text)))

;;; --- 2. eval-batch：空 package 是缺省；不存在的包仍被拒绝。
(let ((row (eikonal.editor.platform:platform-lisp-eval-batch
            (vector "(+ 1 2)")
            :package "" :approval :none :timeout 30)))
  (check 'eval-batch-empty-package-ok
         (and (eq (getf row :status) :ok)
              (equal (getf row :printed) "3"))
         (format nil "status=~s printed=~s"
                 (getf row :status) (getf row :printed))))

(check 'eval-batch-rejects-missing-package
       (handler-case
           (progn (eikonal.editor.platform:platform-lisp-eval-batch
                   (vector "(+ 1 2)")
                   :package "NO-SUCH-PACKAGE-FOR-PROBE"
                   :approval :none :timeout 30)
                  nil)
         (error (condition)
           (search "没有这个包" (princ-to-string condition)))))

;;; --- 3. lisp-source：写 op 缺 revision 的提示要指出下一步。
(handler-case
    (progn
      (eikonal.chat.harness::%lisp-source-check-required-args
       "patch-form" (list "op" "patch-form" "path" "/tmp/example.lisp"))
      (check 'lisp-source-missing-revision-refused nil "no error signalled"))
  (error (condition)
    (let ((text (princ-to-string condition)))
      (check 'lisp-source-missing-revision-refused
             (and (search "revision" text)
                  (search "lisp-inspect" text)
                  (search "source-outline" text)
                  (not (search "lisp-source {op" text)))
             text))))

(check 'lisp-source-required-args-satisfied
       (handler-case
           (progn
             (eikonal.chat.harness::%lisp-source-check-required-args
              "patch-form" (list "op" "patch-form" "path" "/tmp/example.lisp"
                                 "old" "x" "revision" 7))
              t)
         (error () nil)))

(check 'lisp-source-session-op-not-requiring-revision
       (handler-case
           (progn
             (eikonal.chat.harness::%lisp-source-check-required-args
              "session-reset" (list "op" "session-reset"))
             t)
         (error () nil)))

;;; The dispatcher must call the precheck before the wrapped schema rejects.
(let* ((definitions (append
                     (eikonal.chat.harness::%editor-tool-group-4)
                     (list (eikonal.chat.harness::%editor-tool-patch-form-definition)
                           (eikonal.chat.harness::%editor-tool-repair-attempt-definition))))
       (merged (eikonal.chat.harness::%lisp-source-definition definitions))
       (execute (nth-value
                 0 (eikonal.harness.util.json:json-object-field merged "execute"))))
  (check 'lisp-source-dispatcher-uses-precheck
         (handler-case
             (progn
               (funcall execute
                        (list "op" "patch-form" "path" "/tmp/example.lisp")
                        nil)
               nil)
           (error (condition)
             (let ((text (princ-to-string condition)))
               (and (search "source-outline" text)
                    (search "lisp-inspect" text)
                    (not (search "lisp-source {op" text))))))))

(let ((schema (symbol-value 'eikonal.chat.harness::+lisp-source-parameter-spec+)))
  (let ((revision
          (loop for tail on schema by #'cddr
                when (equal (car tail) "revision")
                  return (cadr tail))))
    (let ((description
            (and revision
                 (nth-value
                  0 (eikonal.harness.util.json:json-object-field
                     revision "description")))))
      (check 'lisp-source-schema-says-revision-mandatory
             (and description
                  (search "mandatory" description)
                  (search "source-outline" description)
                  (search "lisp-inspect" description)
                  (not (search "lisp-source {op" description)))
             (format nil "~s" description)))))

;;; --- 4. 合并工具的 schema/说明必须指向实际存在的 op。
(check 'source-outline-is-a-lisp-inspect-op
       (string= "lisp-source-outline"
                (cdr (assoc "source-outline"
                            eikonal.chat.harness::+lisp-inspect-ops+
                            :test #'string=))))

(let* ((definition (eikonal.chat.harness::%editor-tool-state-definition))
       (parameters (nth-value
                    0 (eikonal.harness.util.json:json-object-field
                       definition "parameters")))
       (properties (nth-value
                    0 (eikonal.harness.util.json:json-object-field
                       parameters "properties")))
       (pane (nth-value
              0 (eikonal.harness.util.json:json-object-field
                 properties "pane")))
       (enum (nth-value
              0 (eikonal.harness.util.json:json-object-field
                 pane "enum"))))
  (check 'editor-state-pane-schema-accepts-all-and-current
         (and (some (lambda (name) (string= name "all")) enum)
              (some (lambda (name) (string= name "current")) enum))
         (format nil "~s" enum))
  (check 'editor-state-pane-all-means-default
         (null (eikonal.chat.harness::%editor-state-pane-arg
                (list "pane" "all"))))
  (check 'editor-state-pane-current-passes-through
         (eq :current
             (eikonal.chat.harness::%editor-state-pane-arg
              (list "pane" "current")))))

(let* ((definitions
         (append (eikonal.chat.harness::%editor-tool-group-4)
                 (list
                  (eikonal.chat.harness::%editor-tool-patch-form-definition)
                  (eikonal.chat.harness::%editor-tool-repair-attempt-definition)
                  (eikonal.chat.harness::%editor-tool-state-definition))))
       (descriptions
         (loop for definition in definitions
               for description =
                 (nth-value
                  0 (eikonal.harness.util.json:json-object-field
                     definition "description"))
               when description collect description)))
  (check 'lisp-tools-do-not-name-retired-lisp-source-outline
         (not (some (lambda (description)
                      (search "lisp-source-outline" description))
                    descriptions)))
  (check 'lisp-tools-do-not-point-source-outline-at-lisp-source
         (not (some (lambda (description)
                      (search "lisp-source {op:\"source-outline\""
                              description))
                    descriptions))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ LISP-TOOL-ERRORS-~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
