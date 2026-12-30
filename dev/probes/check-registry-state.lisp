;;; check-registry-state.lisp --- RG1: registry snapshot/restore and repair rollback.
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-registry-state.lisp
;;;
;;; Manual probe, not a gate.  It uses temporary registrations, restores the
;;; real live state at the end, and never writes outside the temporary state
;;; the normal probe runner uses.
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.api" :silent t)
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

(defun release-provider (id)
  (eikonal.selfmod:selfmod-unregister-state-provider id))

;;; ---------------------------------------------------------------------------
;;; Framework: ordering, replacement, snapshot failure, restore aggregation
;;; ---------------------------------------------------------------------------

(dolist (id '(:rg1-probe-a :rg1-probe-b :rg1-probe-fail :rg1-probe-ok
              :rg1-probe-missing :rg1-probe-snapshot-fail))
  (release-provider id))

(defvar *rg1-order* '())

(eikonal.selfmod:selfmod-register-state-provider
 :rg1-probe-a
 :owner "probe"
 :snapshot (lambda () :snap-a)
 :restore (lambda (value)
            (declare (ignore value))
            (setf *rg1-order* (append *rg1-order* (list :a)))))
(eikonal.selfmod:selfmod-register-state-provider
 :rg1-probe-b
 :owner "probe"
 :snapshot (lambda () :snap-b)
 :restore (lambda (value)
            (declare (ignore value))
            (setf *rg1-order* (append *rg1-order* (list :b)))))

(let* ((snapshot (eikonal.selfmod:selfmod-snapshot-live-state))
       (ids (mapcar #'car (eikonal.selfmod:selfmod-state-snapshot-entries snapshot))))
  (check "快照按登记顺序列出 provider"
         (< (position :rg1-probe-a ids) (position :rg1-probe-b ids)))
  (check "快照对象可查询"
         (and (eikonal.selfmod:selfmod-state-snapshot-p snapshot)
              (integerp (eikonal.selfmod:selfmod-state-snapshot-generation snapshot))
              (integerp (eikonal.selfmod:selfmod-state-snapshot-taken-at snapshot))))
  (setf *rg1-order* '())
  (let ((result (eikonal.selfmod:selfmod-restore-live-state snapshot)))
    (check "恢复按登记逆序执行" (equal '(:b :a) *rg1-order*))
    (check "全部恢复成功为 :complete" (eq :complete (getf result :status)))
    (check "每个 provider 都有结果行"
           (every (lambda (id)
                    (find id (getf result :providers)
                          :key (lambda (row) (getf row :id))))
                  '(:rg1-probe-a :rg1-probe-b)))))

(let ((before (eikonal.selfmod:selfmod-list-state-providers)))
  (eikonal.selfmod:selfmod-register-state-provider
   :rg1-probe-a :owner "probe-reloaded"
   :snapshot (lambda () :snap-a2)
   :restore (lambda (value) (declare (ignore value))))
  (let ((after (eikonal.selfmod:selfmod-list-state-providers)))
    (check "同 id 重登记替换且不重复"
           (and (= (length before) (length after))
                (equal (mapcar (lambda (p) (getf p :id)) before)
                       (mapcar (lambda (p) (getf p :id)) after))))
    (check "替换保留原位置"
           (= (position :rg1-probe-a (mapcar (lambda (p) (getf p :id)) before))
              (position :rg1-probe-a (mapcar (lambda (p) (getf p :id)) after))))))

(release-provider :rg1-probe-a)
(release-provider :rg1-probe-b)

(eikonal.selfmod:selfmod-register-state-provider
 :rg1-probe-snapshot-fail
 :owner "probe"
 :snapshot (lambda () (error "probe snapshot failure"))
 :restore (lambda (value) (declare (ignore value))))
(let ((condition (handler-case
                    (progn (eikonal.selfmod:selfmod-snapshot-live-state) nil)
                  (error (condition) condition))))
  (check "provider snapshot 失败使整个快照失败"
         (and condition
              (typep condition 'eikonal.selfmod:selfmod-state-snapshot-error)
              (eq :rg1-probe-snapshot-fail
                  (eikonal.selfmod:selfmod-state-snapshot-error-provider-id
                   condition)))))
(release-provider :rg1-probe-snapshot-fail)

(eikonal.selfmod:selfmod-register-state-provider
 :rg1-probe-fail :owner "probe"
 :snapshot (lambda () :fail)
 :restore (lambda (value)
            (declare (ignore value))
            (error "probe restore failure")))
(eikonal.selfmod:selfmod-register-state-provider
 :rg1-probe-ok :owner "probe"
 :snapshot (lambda () :ok)
 :restore (lambda (value)
            (declare (ignore value))
            (setf *rg1-order* (append *rg1-order* (list :ok)))))
(let* ((snapshot (eikonal.selfmod:selfmod-snapshot-live-state))
       (result (progn (setf *rg1-order* '())
                      (eikonal.selfmod:selfmod-restore-live-state snapshot))))
  (check "一个 provider 恢复失败仍继续其余 provider"
         (member :ok *rg1-order*))
  (check "恢复失败聚合为结构化结果"
         (let ((row (find :rg1-probe-fail (getf result :providers)
                          :key (lambda (row) (getf row :id)))))
           (and (eq :failed (getf row :status))
                (stringp (getf row :condition)))))
  (check "部分恢复报告 :partial"
         (eq :partial (getf result :status))))
(release-provider :rg1-probe-fail)
(release-provider :rg1-probe-ok)

(eikonal.selfmod:selfmod-register-state-provider
 :rg1-probe-missing :owner "probe"
 :snapshot (lambda () :missing)
 :restore (lambda (value) (declare (ignore value))))
(let* ((snapshot (eikonal.selfmod:selfmod-snapshot-live-state))
       result)
  (release-provider :rg1-probe-missing)
  (setf result (eikonal.selfmod:selfmod-restore-live-state snapshot))
  (check "缺失 provider 明确报告"
         (let ((row (find :rg1-probe-missing (getf result :providers)
                          :key (lambda (row) (getf row :id)))))
           (and row (eq :missing-provider (getf row :status))))))

(check "registry coverage 分类"
       (and (eq :not-captured
                (eikonal.selfmod:selfmod-state-coverage nil nil))
            (eq :failed
                (eikonal.selfmod:selfmod-state-coverage
                 :snapshot '(:status :failed)))
            (eq :partial
                (eikonal.selfmod:selfmod-state-coverage
                 :snapshot '(:status :partial)))
            (eq :restored
                (eikonal.selfmod:selfmod-state-coverage
                 :snapshot '(:status :complete)))))

;;; ---------------------------------------------------------------------------
;;; Real registries: snapshot, mutate, restore
;;; ---------------------------------------------------------------------------

(defun rg1-probe-handler () nil)

(defun rg1-hook-entry-present-p ()
  (let ((hook (eikonal.mode:find-hook 'rg1-probe-hook)))
    (and hook
         (some (lambda (entry)
                 (eq #'rg1-probe-handler
                     (if (consp entry) (first entry) entry)))
               (eikonal.mode:hook-entries hook))
         t)))

(defun rg1-binding-present-p ()
  (let ((found nil))
    (handler-case
        (eikonal.clim:map-over-command-table-keystrokes
         (lambda (name gesture item)
           (declare (ignore name gesture))
           (let ((value (eikonal.clim:command-menu-item-value item)))
             (when (or (eq value 'rg1-probe-command)
                       (and (consp value) (eq (first value) 'rg1-probe-command)))
               (setf found t))))
         'global-table)
      (error () nil))
    found))

(defun rg1-injected-state ()
  (list :mode (not (null (eikonal.mode:find-mode "rg1-probe-mode")))
        :hook (rg1-hook-entry-present-p)
        :file-type (not (null (find "rg1probe"
                                     eikonal.base::*file-type-associations*
                                     :key #'car :test #'equal)))
        :object-kind (eikonal.document:document-object-kind-registered-p
                      :rg1-probe)
        :resolver (not (null (eikonal.document:inline-resolver :rg1-probe)))
        :command-metadata (not (null
                                (eikonal.editor.base:command-metadata
                                 'rg1-probe-command)))
        :keybinding (rg1-binding-present-p)))

(defun rg1-inject! ()
  (eikonal.mode:register-mode
   (make-instance 'eikonal.mode:mode :name "rg1-probe-mode"))
  (eikonal.mode:add-hook 'rg1-probe-hook #'rg1-probe-handler)
  (eikonal.base:register-file-type '("rg1probe")
                                   (eikonal.mode:find-mode "text-mode"))
  (eikonal.document:register-document-object-kind
   :rg1-probe :package "rg1-probe" :documentation "RG1 probe object")
  (eikonal.document:register-inline-resolver
   :rg1-probe (lambda (payload context)
                (declare (ignore payload context))
                nil))
  (eikonal.editor.base:register-command-metadata 'rg1-probe-command)
  (eikonal.editor.base:bind-key
   'eikonal.editor.api:global-table '((#\~ :control)) 'rg1-probe-command))

(let* ((snapshot (eikonal.selfmod:selfmod-snapshot-live-state))
       (before (rg1-injected-state)))
  (unwind-protect
       (progn
         (rg1-inject!)
         (check "真实注册表注入后状态改变"
                (not (equal before (rg1-injected-state))))
         (let ((result (eikonal.selfmod:selfmod-restore-live-state snapshot)))
           (check "真实注册表恢复 status :complete"
                  (eq :complete (getf result :status)))
           (check "mode/hook/file-type/object/command/keybinding 都回到原状"
                  (equal before (rg1-injected-state)))))
    ;; A failed assertion or unexpected error must not leave the probe's
    ;; temporary registrations installed in the test image.
    (handler-case
        (eikonal.selfmod:selfmod-restore-live-state snapshot)
      (error () nil))))

(check "重复 restore 幂等"
       (let* ((snapshot (eikonal.selfmod:selfmod-snapshot-live-state))
              (before (rg1-injected-state)))
         (rg1-inject!)
         (unwind-protect
              (progn
                (eikonal.selfmod:selfmod-restore-live-state snapshot)
                (eikonal.selfmod:selfmod-restore-live-state snapshot)
                (equal before (rg1-injected-state)))
           (handler-case
               (eikonal.selfmod:selfmod-restore-live-state snapshot)
             (error () nil)))))

(let* ((mode (make-instance 'eikonal.mode:mode
                            :name "rg1-slot-probe"
                            :description "old description"))
       (snapshot (progn (eikonal.mode:register-mode mode)
                        (eikonal.selfmod:selfmod-snapshot-live-state))))
  (unwind-protect
       (progn
         (reinitialize-instance mode :description "new description")
         (eikonal.selfmod:selfmod-restore-live-state snapshot)
         (check "mode 对象原位槽位随快照恢复"
                (equal "old description" (eikonal.mode:mode-description mode))))
    (eikonal.mode:unregister-mode mode)))

;;; ---------------------------------------------------------------------------
;;; repair-attempt integration: snapshot, fake load side effects, rollback
;;; ---------------------------------------------------------------------------

(defvar *rg1-fake-replace-calls* 0)
(defvar *rg1-fake-inject-p* t)
(defvar *rg1-fake-mutated* nil)

(defun rg1-fake-platform-query (op args exec)
  (declare (ignore exec))
  (case op
    (:lisp-source-form
     (list :status :ok :index 0 :name "rg1-attempt-sample"
           :kind :defun :start 0 :end 30
           :text "(defun rg1-attempt-sample () 1)"))
    (:read-file
     (list :source :disk :path "fake-rg1.lisp"))
    (:lisp-source-replace-form
     (incf *rg1-fake-replace-calls*)
     (when (and *rg1-fake-inject-p* (= *rg1-fake-replace-calls* 1))
       (setf *rg1-fake-mutated* t)
       (rg1-inject!))
     (append
      (list :status :ok :dry-run nil :index 0 :name "rg1-attempt-sample"
            :revision-before 1 :revision-after *rg1-fake-replace-calls*
            :old-text "(defun rg1-attempt-sample () 1)"
            :new-text (getf args :new-text))))
    (otherwise
     (error "unexpected fake platform op: ~s" op))))

;; The fake platform query reports a source form for this symbol; the
;; definition snapshot resolves it by name, so the probe image must intern (and
;; define) it just like a real live form would.
(defun rg1-attempt-sample () 1)

(let* ((before (rg1-injected-state))
       (outer-snapshot (eikonal.selfmod:selfmod-snapshot-live-state))
       (original (symbol-function 'eikonal.chat.harness::%platform-query)))
  (unwind-protect
       (progn
         (setf *rg1-fake-replace-calls* 0
               *rg1-fake-mutated* nil)
         (setf (symbol-function 'eikonal.chat.harness::%platform-query)
               #'rg1-fake-platform-query)
         (let ((text (eikonal.chat.harness::%repair-attempt-text
                      (list "path" "fake-rg1.lisp"
                            "name" "rg1-attempt-sample"
                            "revision" 1
                            "old" "() 1" "new" "() 2"
                            "probe" "check-live-probe-fail-smoke.lisp"
                            "live" t
                            "rollback" t)
                      nil)))
           (check "失败 repair-attempt 执行了注册表恢复"
                  (and *rg1-fake-mutated*
                       (search "REGISTRY COVERAGE: :RESTORED" text)
                       (search "REGISTRY PROVIDERS:" text)
                       (search "REGISTRY" text))
                  (format nil "~s" text))
           (check "失败 repair-attempt 后真实注册表回到原状"
                  (equal before (rg1-injected-state)))))
    (setf (symbol-function 'eikonal.chat.harness::%platform-query) original)
    (handler-case
        (eikonal.selfmod:selfmod-restore-live-state outer-snapshot)
      (error () nil))))

(let* ((original (symbol-function 'eikonal.chat.harness::%platform-query)))
  (unwind-protect
       (progn
         (setf *rg1-fake-replace-calls* 0
               *rg1-fake-mutated* nil
               *rg1-fake-inject-p* nil)
         (setf (symbol-function 'eikonal.chat.harness::%platform-query)
               #'rg1-fake-platform-query)
         (eikonal.selfmod:selfmod-register-state-provider
          :rg1-probe-snapshot-fail
          :owner "probe"
          :snapshot (lambda () (error "probe snapshot failure"))
          :restore (lambda (value) (declare (ignore value))))
         (let ((text (eikonal.chat.harness::%repair-attempt-text
                      (list "path" "fake-rg1.lisp"
                            "name" "rg1-attempt-sample"
                            "revision" 1
                            "old" "() 1" "new" "() 2"
                            "probe" "check-live-probe-smoke.lisp"
                            "live" t
                            "rollback" t)
                      nil)))
           (check "快照失败在 load 前中止 repair-attempt"
                  (and (search "PATCH FAILED" text)
                       (= *rg1-fake-replace-calls* 0))))
         (release-provider :rg1-probe-snapshot-fail))
    (release-provider :rg1-probe-snapshot-fail)
    (setf (symbol-function 'eikonal.chat.harness::%platform-query) original)))

(let* ((points (eikonal.selfmod:selfmod-extension-points))
       (text (eikonal.chat.harness::%extension-points-text))
       (snapshot (eikonal.selfmod:selfmod-self-snapshot))
       (providers (getf points :state-providers)))
  (check "extension-points 暴露已登记 provider"
         (and (>= (length providers) 7)
              (find :command-registry providers
                    :key (lambda (row) (getf row :id)))))
  (check "extension-points 文本列出 provider"
         (and (search "state-providers" text)
              (search "command-registry" text)
              (search "mode-registry" text)))
  (check "self 快照带 provider 数量"
         (= (length providers)
            (getf (getf snapshot :extension-points) :state-providers))))

(format t "~&@@@ RG1 ~d/~d 通过~%" (- *checks* *failures*) *checks*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
