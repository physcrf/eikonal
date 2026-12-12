;;; check-repair-attempt.lisp --- EM4: delta edit + live probe + rollback.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-repair-attempt.lisp
;;;
;;; This checks the tool's own pieces, not a user bug:
;;;   - the OLD→NEW patch is unique and reports a useful error otherwise;
;;;   - the live runner loads a marked GUI-free probe in this image and judges
;;;     its @@@ output; unmarked probes are refused;
;;;   - both operations are reachable through `lisp-source' and `:repair';
;;;   - a bad probe name is rejected before any source edit.
;;;
;;; Manual probe, not `make test'.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

;;; --- OLD→NEW patch ---------------------------------------------------------
(check "patch 替换唯一的一段"
       (string= "(defun f () 2)"
                (eikonal.chat.harness::%patch-form-text "(defun f () 1)" "1" "2")))
(check "patch 的空 new 等于删除"
       (string= "(defun f () )"
                (eikonal.chat.harness::%patch-form-text "(defun f () 1)" "1" "")))
(check "patch 找不到 old 时报错"
       (handler-case
           (progn (eikonal.chat.harness::%patch-form-text "(defun f () 1)" "9" "2")
                  nil)
         (error () t)))
(check "patch 的 old 不唯一时报错"
       (handler-case
           (progn (eikonal.chat.harness::%patch-form-text "(f 1 1)" "1" "2")
                  nil)
         (error () t)))
(check "patch 的空 old 时报错"
       (handler-case
           (progn (eikonal.chat.harness::%patch-form-text "(f 1)" "" "2")
                  nil)
         (error () t)))

;;; --- live probe runner -----------------------------------------------------
(let ((text (eikonal.chat.harness::%live-probe-text
             "check-live-probe-smoke.lisp" 5000)))
  (check "live probe 通过（marker + EXIT:0）"
         (and (eikonal.chat.harness::%probe-pass-p text)
              (search "live-probe-smoke" text)
              (search "@@@ EXIT:0" text)
              t)
         (format nil "~s" text)))
(check "没有 LIVE-PROBE marker 的探针被拒"
       (handler-case
           (progn (eikonal.chat.harness::%live-probe-text "check-util.lisp" 5000)
                  nil)
         (error () t)))

;;; --- registration / merged-op plumbing ------------------------------------
(check "repair-attempt 是 lisp-source 的一个 op"
       (equal "lisp-source-repair-attempt"
              (cdr (assoc "repair-attempt"
                          eikonal.chat.harness::+lisp-source-ops+
                          :test #'string-equal))))
(check "patch-form 是 lisp-source 的一个 op"
       (equal "lisp-source-patch-form"
              (cdr (assoc "patch-form"
                          eikonal.chat.harness::+lisp-source-ops+
                          :test #'string-equal))))
(check "repair 允许 lisp-source（合并工具载体）"
       (member "lisp-source"
               (eikonal.chat.harness::action-space-allowed-tools :repair)
               :test #'equal))
(let* ((definition (eikonal.chat.harness::%editor-tool-repair-attempt-definition))
       (fields (eikonal.harness.native.tools::schema-of definition t)))
  (check "repair-attempt 有名字"
         (equal "lisp-source-repair-attempt" (getf fields :name))
         (format nil "~s" (getf fields :name))))
(let* ((definition (eikonal.chat.harness::%editor-tool-patch-form-definition))
       (fields (eikonal.harness.native.tools::schema-of definition t)))
  (check "patch-form 有名字"
         (equal "lisp-source-patch-form" (getf fields :name))
         (format nil "~s" (getf fields :name))))

;;; --- bad probe names fail before touching source --------------------------
(check "repair-attempt 在改源码前拒绝非法探针名"
       (handler-case
           (progn (eikonal.chat.harness::%repair-attempt-text
                   (list "probe" "../check-util.lisp"
                         "old" "a" "new" "b")
                   nil)
                  nil)
         (error () t)))

;;; --- orchestration with a fake platform (no frame needed) -----------------
;;;
;;; The real source path needs an editor frame; this fake answers the two
;;; platform queries so the patch/probe/rollback order and the rendered text
;;; are exercised here.  The probe runner is real (the smoke probes above).
(defvar *fake-replace-calls* 0)

(defun fake-platform-query (op args exec)
  (declare (ignore exec))
  (case op
    (:lisp-source-form
     (list :status :ok :index 0 :name "attempt-sample"
           :start 0 :end 28
           :text "(defun attempt-sample () 1)"))
    (:read-file
     (list :source :disk :path "fake-sample.lisp"))
    (:lisp-source-replace-form
     (incf *fake-replace-calls*)
     (list :status :ok :dry-run nil :index 0 :name "attempt-sample"
           :revision-before 1 :revision-after (1+ *fake-replace-calls*)
           :old-text "(defun attempt-sample () 1)"
           :new-text (getf args :new-text)))
    (otherwise
     (error "unexpected fake platform op: ~s" op))))

(defun call-repair-attempt (probe rollback)
  (let ((original (symbol-function 'eikonal.chat.harness::%platform-query)))
    (setf *fake-replace-calls* 0)
    (unwind-protect
         (progn
           (setf (symbol-function 'eikonal.chat.harness::%platform-query)
                 #'fake-platform-query)
           (eikonal.chat.harness::%repair-attempt-text
            (list "path" "fake-sample.lisp"
                  "name" "attempt-sample"
                  "revision" 1
                  "old" "1" "new" "2"
                  "probe" probe
                  "live" t
                  "rollback" rollback)
            nil))
      (setf (symbol-function 'eikonal.chat.harness::%platform-query) original))))

(let ((text (call-repair-attempt "check-live-probe-smoke.lisp" t)))
  (check "repair-attempt 的 patch+live PASS 输出"
         (and (search "REPAIR-ATTEMPT: patched [0] attempt-sample" text)
              (search "PROBE: PASS (live)" text)
              (search "ROLLBACK: not needed" text)
              t)
         (format nil "~s" text)))
(let ((text (call-repair-attempt "check-live-probe-fail-smoke.lisp" t)))
  (check "repair-attempt 红时回滚并报告"
         (and (search "PROBE: FAIL (live)" text)
              (search "ROLLBACK: restored the old form" text)
              (= *fake-replace-calls* 2)
              t)
         (format nil "~s" text)))
(let ((text (call-repair-attempt "check-live-probe-fail-smoke.lisp" nil)))
  (check "repair-attempt 关闭回滚时保留失败 patch"
         (and (search "PROBE: FAIL (live)" text)
              (search "ROLLBACK: skipped" text)
              (= *fake-replace-calls* 1)
              t)
         (format nil "~s" text)))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
