;;; image-transaction.lisp --- live image 写事务：一个入口、一个 change 记录
;;;
;;; IS1.0（2026-12-08）：在 U0–U5 的代际计数之上补一层事务：
;;;
;;;   (call-with-image-change thunk :kind :load-file :source path)
;;;
;;; 每次写（load-file / load-system / compile / compile-load / eval / run-test /
;;; revert）都落一条 change：KIND、SOURCE、TARGET、STATUS、GENERATION、CONDITION、
;;; EFFECTS、AT。成功与失败都记；被顶层算子白名单拒绝的（没有求值）记 :REFUSED，
;;; 不动代数。
;;;
;;; 这里还定义唯一的代际写入口：PLATFORM-NOTE-IMAGE-* 只在事务层内部调用。
;;; 工具代码不再直接记代际；它把工作包进 CALL-WITH-IMAGE-CHANGE-RESULT，由事务层
;;; 按 KIND 记 load/mutation/drift，并给结果补 :CHANGE 与最新 :IMAGE。
;;;
;;; 锁：事务层**不**拿 image 世界写锁。现有入口各自按原来的超时/线程语义持锁
;;; （frame 线程等锁有 1s 上限，worker 5s），事务层只串行化记账；嵌套事务合并进
;;; 外层 change（run-test 里的 load-system / eval-batch）。

(cl:in-package #:eikonal.editor.platform)

;;; ---------------------------------------------------------------------------
;;; change 记录
;;; ---------------------------------------------------------------------------

(defstruct (image-change
            (:constructor %make-image-change
                (&key index kind source target status generation condition
                      (effects '()) (bumped-p nil) at)))
  index
  kind
  source
  target
  (status :pending)
  (generation 0)
  condition
  (effects '())
  (bumped-p nil)
  at)

(defun %next-image-change-index ()
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (incf *platform-image-change-count*)))

(defun image-change-plist (change)
  "Wire shape of CHANGE; :EFFECTS is oldest-first so a recipe reads in order."
  (list :index (image-change-index change)
        :kind (image-change-kind change)
        :source (image-change-source change)
        :target (image-change-target change)
        :status (image-change-status change)
        :generation (image-change-generation change)
        :condition (image-change-condition change)
        :effects (reverse (image-change-effects change))
        :at (image-change-at change)))

;;; ---------------------------------------------------------------------------
;;; 唯一的代际写入口（原来在 platform-self.lisp）
;;; ---------------------------------------------------------------------------

(defun %note-change-effect (effect &key bumped)
  "Attach EFFECT to the in-flight change; BUMPED marks a real image change.

Outside a change (the image probes call the note functions directly) this is a
no-op: the accounting below still moves, there is just no transaction to attach
to."
  (let ((context *platform-image-change-context*))
    (when context
      (push effect (image-change-effects context))
      (when bumped
        (setf (image-change-bumped-p context) t)))))

(defun platform-note-image-load (kind name)
  "记一次装载，返回新的 load 代。KIND 是 :system 或 :file，NAME 是系统名/文件路径。

U5: also records a content hash per loaded .lisp, and for a system load every
ASDF component (.lisp) it covers.  Hashing happens before the bookkeeping lock
so a large load does not hold the table while reading files.

IS1: every recorded load also moves the one CODE generation and clears the
VERIFIED generation (the image must be re-tested).  It is only called from this
file; tools go through CALL-WITH-IMAGE-CHANGE-RESULT."
  (let ((records
          (unless (search "（失败）" name)
            (case kind
              (:file
               (let ((hash (%platform-file-content-hash name)))
                 (and hash (list (cons (namestring (or (probe-file name) name))
                                       hash)))))
              (:system
               (loop for file in (%platform-system-component-files name)
                     for hash = (%platform-file-content-hash file)
                     when hash collect (cons file hash)))
              (t nil)))))
    (sb-thread:with-mutex (*platform-image-state-lock*)
      (incf *platform-image-generation*)
      (incf *platform-image-code-generation*)
      (setf *platform-image-verified-generation* nil
            *platform-image-drift* :loads)
      (dolist (record records)
        (%platform-record-loaded-file (car record) (cdr record)))
      (push (list :generation *platform-image-generation*
                  :kind kind
                  :name name)
            *platform-image-loads*)
      (when (> (length *platform-image-loads*) *platform-image-loads-limit*)
        (setf *platform-image-loads*
              (subseq *platform-image-loads* 0 *platform-image-loads-limit*)))
      (%note-change-effect (list :load kind name) :bumped t)
      *platform-image-generation*)))

(defun platform-note-image-drift (kind)
  "Record that the image deviated for KIND (:evals/:tests/:replay/:reverted).

Cheap and conservative: a drift value is a reason to distrust \"cold image\",
not an error.  The last reason wins; the counters say how much happened.
Drift alone does not move the code generation."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (setf *platform-image-drift* kind))
  (%note-change-effect (list :drift kind))
  kind)

(defun platform-note-image-mutation (kind name &key suspect)
  "Record a live definition/state change, answer the new mutation generation.

KIND is :compile or :eval; NAME is a definition name or a short description.
Any mutation also sets DRIFT :EVALS and moves CODE-GENERATION; SUSPECT, when
given, is a one-line reason (a timeout/cancel/partial load) and is sticky until
restart."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (incf *platform-image-mutation-generation*)
    (incf *platform-image-code-generation*)
    (setf *platform-image-verified-generation* nil
          *platform-image-drift* :evals)
    (push (list :mutation *platform-image-mutation-generation*
                :kind kind
                :name name
                :at (get-universal-time))
          *platform-image-mutations*)
    (when (> (length *platform-image-mutations*)
             *platform-image-mutations-limit*)
      (setf *platform-image-mutations*
            (subseq *platform-image-mutations* 0
                    *platform-image-mutations-limit*)))
    (when suspect
      (unless *platform-image-suspect*
        (setf *platform-image-suspect*
              (list :reason (princ-to-string suspect)
                    :at (get-universal-time)))))
    (%note-change-effect (list :mutation kind name) :bumped t)
    *platform-image-mutation-generation*))

(defun platform-note-image-suspect (reason)
  "Keep one sticky SUSPECT reason; later reasons do not overwrite the first.

Answers the suspect plist (existing or new).  Nothing is reset here; a restart
is the only clear.  Suspect is information, not necessarily a code change, so
it does not move CODE-GENERATION by itself."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (unless *platform-image-suspect*
      (setf *platform-image-suspect*
            (list :reason (princ-to-string reason)
                  :at (get-universal-time))))
    (%note-change-effect (list :suspect (princ-to-string reason)))
    *platform-image-suspect*))

(defun platform-image-clear-verified ()
  "Forget the verified generation: a revert invalidated the tested state."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (setf *platform-image-verified-generation* nil)))

(defun platform-image-mark-verified (&optional (generation nil))
  "Record GENERATION (default: the current code generation) as tested green.

RUN-TEST {mode:\"image\"} calls this only after 0 failures; any later load or
definition clears it again, so \"installed but untested\" is observable."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (setf *platform-image-verified-generation*
          (or generation *platform-image-code-generation*))))

;;; ---------------------------------------------------------------------------
;;; 事务入口
;;; ---------------------------------------------------------------------------

(defun %image-change-finish (change)
  "Stamp the final code generation, keep CHANGE in the bounded history."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (setf (image-change-generation change) *platform-image-code-generation*)
    (push (image-change-plist change) *platform-image-changes*)
    (when (> (length *platform-image-changes*) *platform-image-changes-limit*)
      (setf *platform-image-changes*
            (subseq *platform-image-changes* 0 *platform-image-changes-limit*)))
    (image-change-plist change)))

(defun %image-change-bump (change)
  "A failed change that still moved the image (no note ran inside it)."
  (sb-thread:with-mutex (*platform-image-state-lock*)
    (incf *platform-image-code-generation*)
    (setf *platform-image-verified-generation* nil)
    (platform-invalidate-image-source-hash))
  (setf (image-change-bumped-p change) t))

(defun %image-change-failure-load-kind-p (kind)
  (member kind '(:load-file :load-form :load-system :compile-load) :test #'eq))

(defun %image-change-failure-effect (change kind source target condition)
  "Record a failed attempt that started executing (partial load)."
  (cond
    ((%image-change-failure-load-kind-p kind)
     (platform-note-image-load
      (if (eq kind :load-system) :system :file)
      (format nil "~a（失败）" (or source target ""))))
    ((eq kind :run-test)
     (platform-note-image-suspect
      (format nil "run-test 失败：~a" condition))))
  (unless (image-change-bumped-p change)
    (%image-change-bump change)))

(defun call-with-image-change (thunk &key kind source target failure-dirty-p)
  "Run THUNK as one live-image change; answer (VALUES VALUE CHANGE-PLIST).

Nested calls fold into the outer change: RUN-TEST's load-system and eval-batch
are one change, not four.  FAILURE-DIRTY-P is T or a predicate of the signalled
condition; when it says dirty, a failed attempt still moves CODE-GENERATION
(a half-finished load has already changed the image).  Structural refusals
(:REFUSED) leave the counters alone.

The caller still owns the image world write lock; this layer only serializes
the bookkeeping so frame/worker/socket writers cannot interleave change
records."
  (if *platform-image-change-context*
      (values (funcall thunk)
              (image-change-plist *platform-image-change-context*))
      (let ((change (%make-image-change
                     :index (%next-image-change-index)
                     :kind kind
                     :source source
                     :target target
                     :status :pending
                     :generation *platform-image-code-generation*
                     :at (get-universal-time))))
        (let ((*platform-image-change-context* change))
          (handler-case
              (let ((value (funcall thunk)))
                (setf (image-change-status change) :ok)
                (values value (%image-change-finish change)))
            (error (condition)
              (let ((dirty
                      (cond ((functionp failure-dirty-p)
                             (funcall failure-dirty-p condition))
                            (failure-dirty-p t)
                            (t nil))))
                (setf (image-change-status change)
                      (if dirty :failed :refused) ; REFUSED / FAILED
                      (image-change-condition change) (princ-to-string condition))
                (when dirty
                  (%image-change-failure-effect change kind source target condition))
                (%image-change-finish change)
                (error condition))))))))

(defmacro with-image-change ((&key kind source target failure-dirty-p) &body body)
  "CALL-WITH-IMAGE-CHANGE around BODY; answers (VALUES BODY-VALUE CHANGE)."
  `(call-with-image-change (lambda () ,@body)
                           :kind ,kind :source ,source :target ,target
                           :failure-dirty-p ,failure-dirty-p))

(defun %image-change-note-success (kind source target value)
  "Account the successful operation inside the in-flight change."
  (case kind
    ((:load-file :load-form :compile-load)
     (platform-note-image-load :file (or source target)))
    (:load-system
     (platform-note-image-load :system (or source target)))
    (:compile
     (platform-note-image-mutation :compile (or target source)))
    (:run-test
     (platform-note-image-drift :tests)
     (if (eq (getf value :status) :ok)
         (platform-image-mark-verified)
         (platform-note-image-suspect "run-test 失败")))
    (:revert
     (when (member (getf value :image) '(:reloaded :reload-required) :test #'eq)
       (platform-note-image-drift :reverted)
       ;; The source is back on disk but the image may still hold new
       ;; definitions (reload-required) or just changed (reloaded): either way
       ;; the previous test result no longer covers the source tree.
       (platform-image-clear-verified)))
    (t nil)))

(defun call-with-image-change-result (thunk &key kind source target failure-dirty-p)
  "Run THUNK as one change and patch its tool-result plist with :CHANGE / :IMAGE.

KIND decides the accounting: loads record a load, :COMPILE a mutation,
:RUN-TEST drift/verified, :REVERT drift when the result actually reloaded.
The patched plist also gets the current generation when it has none."
  (multiple-value-bind (value change)
      (call-with-image-change
       (lambda ()
         (let ((value (funcall thunk)))
           (%image-change-note-success kind source target value)
           value))
       :kind kind :source source :target target
       :failure-dirty-p failure-dirty-p)
    (when (and (consp value) (keywordp (first value)))
      (setf (getf value :change) change)
      (when (null (getf value :generation))
        (setf (getf value :generation)
              (if (%image-change-failure-load-kind-p kind)
                  (platform-image-load-generation)
                  (platform-image-code-generation))))
      ;; REVERT's result uses :IMAGE for its outcome keyword
      ;; (:reloaded / :reload-required / ...), not for the image identity.
      (unless (eq kind :revert)
        (setf (getf value :image) (image-identity))))
    value))

(defmacro with-image-change-result ((&key kind source target failure-dirty-p)
                                    &body body)
  "CALL-WITH-IMAGE-CHANGE-RESULT around BODY, patching BODY's result plist."
  `(call-with-image-change-result (lambda () ,@body)
                                  :kind ,kind :source ,source :target ,target
                                  :failure-dirty-p ,failure-dirty-p))

;;; ---------------------------------------------------------------------------
;;; EVAL 的入账（一个 eval = 一条 change）
;;; ---------------------------------------------------------------------------

(defun %image-note-eval-effect (effect)
  "Record the literal LOAD / COMPILE-FILE / LOAD-SYSTEM targets of one eval.

EFFECT is SCAN-EVAL-EFFECT's plist (built by EVAL.LISP, which owns the
definition-operator list).  A literal target records a real load; a non-literal
target cannot be accounted statically and becomes sticky SUSPECT.  Quoted
LOAD forms never reach here because the scanner skips QUOTE subtrees."
  (when effect
    (when (getf effect :dynamic-load-p)
      (platform-note-image-suspect
       "动态 LOAD/LOAD-SYSTEM target：静态扫描无法记账，按 suspect 处理"))
    (dolist (load (getf effect :loads))
      (platform-note-image-load :file (getf load :file)))
    (dolist (system (getf effect :systems))
      (platform-note-image-load :system system))))

(defun %image-note-eval-accounting (source name suspect &key effect)
  "Drift/mutation/suspect accounting shared by standalone and nested evals."
  (when suspect
    (platform-note-image-suspect suspect))
  (%image-note-eval-effect effect)
  (cond
    ((and (eq source :replay) name)
     (platform-note-image-mutation :eval name)
     (platform-note-image-drift :replay))
    ((eq source :replay)
     (platform-note-image-drift :replay))
    ((eq source :test)
     (platform-note-image-drift :tests))
    (name
     (platform-note-image-mutation :eval name))
    (t
     (platform-note-image-drift :evals))))

(defun image-note-eval (status source thread name &key suspect effect)
  "Record one live eval; answer its change plist (or NIL for a :CHILD result).

The caller (EVAL.LISP) keeps the type knowledge: it passes the mutation NAME
when the form defines something, and SUSPECT when the failure was a timeout,
cancel or partial load.  This function owns the history/drift/counter writes so
EVAL no longer calls PLATFORM-NOTE-IMAGE-* directly.  Inside an outer
transaction (RUN-TEST) the accounting folds into that change instead of opening
a second one."
  (unless (eq thread :child)
    (if *platform-image-change-context*
        (progn
          (%image-note-eval-accounting source name suspect :effect effect)
          (image-change-plist *platform-image-change-context*))
        (let ((change (%make-image-change
                       :index (%next-image-change-index)
                       :kind :eval
                       :source source
                       :target name
                       :status :pending
                       :generation *platform-image-code-generation*
                       :at (get-universal-time))))
          (let ((*platform-image-change-context* change))
            (%image-note-eval-accounting source name suspect :effect effect)
            (setf (image-change-status change)
                  (if (eq status :ok) :ok :failed))
            (%image-change-finish change))))))

;;; ---------------------------------------------------------------------------
;;; 跨仓/工作区的根谓词（IS1.5 的落点，先供工具使用）
;;; ---------------------------------------------------------------------------

(defun image-dev-roots ()
  "EIKONAL_DEV_ROOTS as a list of directory pathnames (default: empty).

Entries are separated by the platform path separator (path-separator).  A
missing/empty variable means \"checkout + workspace only\", the historical
scope."
  (let ((value (uiop:getenv "EIKONAL_DEV_ROOTS")))
    (when (and value (plusp (length value)))
      (loop for piece in (uiop:split-string value :separator
                                            (if (uiop:os-windows-p) '(#\;) '(#\:)))
            for trimmed = (string-trim '(#\Space #\Tab) piece)
            when (plusp (length trimmed))
              collect (uiop:ensure-directory-pathname
                       (uiop:parse-native-namestring trimmed))))))

(defun image-source-root-p (path)
  "True when PATH is under the eikonal checkout, the workspace, or a dev root.

IS1.5 will route LISP-LOAD / compile / LISP-SOURCE / revert through this one
predicate instead of each tool re-deriving its own root check."
  ; swallow-ok: 镜像源根探测/元数据回落；事务结果不受影响
  (let ((truename (ignore-errors (uiop:probe-file* path))))
    (when truename
      ; swallow-ok: 镜像源根探测/元数据回落；事务结果不受影响
      (let ((roots (append (list (ignore-errors (platform-eikonal-root))
                                 ; swallow-ok: 镜像源根探测/元数据回落；事务结果不受影响
                                 (ignore-errors (platform-workspace-root)))
                           ; swallow-ok: 镜像源根探测/元数据回落；事务结果不受影响
                           (ignore-errors (image-dev-roots)))))
        (some (lambda (root)
                (and root (uiop:subpathp truename root)))
              roots)))))
