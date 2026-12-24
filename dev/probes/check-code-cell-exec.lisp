;;; NB1.2: executable code-cell runner -- semantics, streams, timeout,
;;; cancellation, package state, queueing and result transactions.
;;;
;;;   sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-code-cell-exec.lisp
;;;
;;; Manual probe (not part of make test).  It uses the real runner and dispatch
;;; path but a captured delivery callback instead of a GUI frame; the GUI command
;;; and key path is covered by check-code-cell-frame.lisp.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.eikon" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun make-document (sources)
  (eikonal.document:make-simple-document
   :nodes (loop for source in sources
                for index from 0
                collect (eikonal.code-cell:make-code-cell-block
                         source :language "lisp" :session "default"
                         :id (format nil "c-~d" (1+ index))))))

(defun make-session (document)
  (eikonal.base:make-document-session
   document :backend :tree
   :mode (eikonal.base:find-mode 'eikonal.eikon:eikon-mode)))

(defun make-job (document session id source &key timeout (language "lisp"))
  (eikonal.editor.surface::make-code-cell-job
   :document document :session session :id id :source source
   :language language :session-name "default" :timeout timeout))

(defun make-output-document (source old-text)
  (let* ((cell (eikonal.code-cell:make-code-cell-block
                source :language "lisp" :session "default" :id "c-1"))
         (source-node (eikonal.code-cell:code-cell-source-node cell))
         (new-cell (eikonal.document:make-block
                    :code-cell
                    (list source-node
                          (eikonal.code-cell:make-code-output-block
                           old-text :stream :result))
                    :attributes (eikonal.document:node-attributes cell))))
    (eikonal.document:make-simple-document :nodes (list new-cell))))

(defun wait-status (document id)
  (loop repeat 10000
        do (multiple-value-bind (status running)
               (eikonal.editor.surface::code-cell-run-status document id)
             (declare (ignore running))
             (unless (member status '(:queued :running nil))
               (return status)))
           (sleep 0.002)
        finally (return :wait-timeout)))

(defun render-blocks (blocks)
  (mapcar (lambda (block)
            (list (getf (eikonal.document:node-attributes block) :stream)
                  (eikonal.document:node-plain-text block)))
          blocks))

(defun run-on (document session id source &key timeout)
  "Queue one job; answer (values status job blocks message)."
  (let* ((job (make-job document session id source :timeout timeout))
         (delivered nil))
    (setf (eikonal.editor.surface::code-cell-job-delivery-function job)
          (lambda (job blocks status message)
            (declare (ignore job))
            (setf delivered (list :blocks blocks :message message :status status))))
    (eikonal.editor.surface::%enqueue-code-cell-job job)
    (let ((status (wait-status document id)))
      (loop repeat 2000 until delivered do (sleep 0.002))
      (values status job
              (and delivered (getf delivered :blocks))
              (and delivered (getf delivered :message))))))

(defun run-source (source &key timeout)
  (let* ((document (make-document (list source)))
         (session (make-session document)))
    (run-on document session "c-1" source :timeout timeout)))

;;; 1. Basic value/forms/output behavior.

(multiple-value-bind (status job blocks message)
    (run-source "(+ 1 2)")
  (declare (ignore message))
  (check "单格 (+ 1 2) 的运行状态" (eq status :done))
  (check "单格结果是 3" (equal '((:result "3")) (render-blocks blocks)))
  (check "运行不先写 document"
         (and (= 0 (eikonal.document:document-undo-depth
                    (eikonal.editor.surface::code-cell-job-document job)))
              (null (eikonal.code-cell:code-cell-output-nodes
                     (eikonal.document:document-node-at
                      (eikonal.editor.surface::code-cell-job-document job) 0))))))

(multiple-value-bind (status job blocks)
    (run-source "(+ 1 2) (+ 3 4)")
  (declare (ignore status job))
  (check "多个形式只显示最后形式的值" (equal '((:result "7")) (render-blocks blocks))))

(multiple-value-bind (status job blocks)
    (run-source "(print \"out\") (format *error-output* \"err\") (format *trace-output* \"trace\") (+ 4 5)")
  (declare (ignore status job))
  (let ((texts (mapcar (lambda (b) (list (getf (eikonal.document:node-attributes b) :stream)
                                         (eikonal.document:node-plain-text b)))
                       blocks)))
    (check "stdout 捕获包含 print 文本"
           (some (lambda (entry)
                   (and (eq :stdout (first entry))
                        (search "\"out\"" (second entry))))
                 texts))
    (check "stderr 捕获包含格式输出"
           (some (lambda (entry)
                   (and (eq :stderr (first entry))
                        (search "err" (second entry))))
                 texts))
    (check "trace 捕获包含 trace 输出"
           (some (lambda (entry)
                   (and (eq :trace (first entry))
                        (search "trace" (second entry))))
                 texts))
    (check "最后形式的值是 9"
           (some (lambda (entry)
                   (and (eq :result (first entry))
                        (equal "9" (second entry))))
                 texts))))

(multiple-value-bind (status job blocks)
    (run-source "(print \"before\") (error \"boom\") (print \"after\")")
  (declare (ignore job))
  (let ((texts (mapcar (lambda (b) (list (getf (eikonal.document:node-attributes b) :stream)
                                         (eikonal.document:node-plain-text b)))
                       blocks)))
    (check "运行时错误使状态为 error" (eq status :error))
    (check "错误前输出保留、错误后形式不跑"
           (and (some (lambda (e)
                        (and (eq :stdout (first e))
                             (search "\"before\"" (second e))
                             (not (search "\"after\"" (second e)))))
                      texts)
                (some (lambda (e)
                        (and (eq :error (first e))
                             (search "boom" (second e))))
                      texts)))
    (check "错误格没有 :result 块"
           (not (find :result texts :key #'first)))
    (check "错误输出带 :face :error"
           (some (lambda (block)
                   (and (eq :error
                            (getf (eikonal.document:node-attributes block)
                                  :stream))
                        (some (lambda (child)
                                (eq :error
                                    (getf (eikonal.document:node-attributes
                                           child)
                                          :face)))
                              (eikonal.document:node-children block))))
                 blocks))))

(multiple-value-bind (status job blocks)
    (run-source "(+ 1 2) (")
  (declare (ignore job))
  (let ((texts (render-blocks blocks)))
    (check "读入错误使整格不求值"
           (and (eq status :error)
                (not (some (lambda (e) (and (eq :result (first e))
                                            (equal "3" (second e))))
                           texts))))
    (check "读入错误写入 :error 输出"
           (some (lambda (e) (eq :error (first e))) texts))))

;;; 1b. A read-only session rejects the execution capability before queueing.

(let* ((document (make-document (list "(+ 1 2)")))
       (session (eikonal.base:make-document-session
                 document :backend :tree
                 :mode (eikonal.base:find-mode 'eikonal.eikon:eikon-mode)
                 :read-only t))
       (cell (eikonal.document:document-node-at document 0)))
  (check "只读 session 拒绝运行代码格"
         (handler-case
             (progn
               (eikonal.base:ensure-document-operation
                session :execute-code-cell :node cell)
               nil)
           (error () t))))

;;; 2. Output limits and value formatting.

(multiple-value-bind (status job blocks)
    (run-source "(dotimes (i 300000) (write-char #\\x))")
  (declare (ignore status job))
  (let* ((rendered (render-blocks blocks))
         (stdout (second (find :stdout rendered :key #'first)))
         (marker (second (find :error rendered :key #'first))))
    (check "输出在捕获流上截断到每格上限"
           (eql 262144 (length stdout)))
    (check "截断有明确标记"
           (and marker (search "已截断" marker)))))

(multiple-value-bind (status job blocks)
    (run-source "(values 1 2 3)")
  (declare (ignore status job))
  (check "最后形式的多值逐个显示"
         (equal '((:result "1
2
3"))
                (render-blocks blocks))))

(multiple-value-bind (status job blocks)
    (run-source "(values)")
  (declare (ignore status job))
  (check "没有输出时没有空输出块" (null blocks)))

;;; 3. Timeout / interrupt.

(multiple-value-bind (status job blocks)
    (run-source "(sleep 2)" :timeout 1)
  (declare (ignore job))
  (check "格超时状态为 error" (eq status :error))
  (check "超时输出明确"
         (some (lambda (e) (and (eq :error (first e))
                                (search "超时" (second e))))
               (render-blocks blocks))))

(let* ((document (make-document (list "(loop)")))
       (session (make-session document))
       (job (make-job document session "c-1" "(loop)"))
       (delivered nil))
  (setf (eikonal.editor.surface::code-cell-job-delivery-function job)
        (lambda (job blocks status message)
          (declare (ignore job blocks message))
          (setf delivered status)))
  (eikonal.editor.surface::%enqueue-code-cell-job job)
  (loop repeat 1000 until (plusp (eikonal.editor.platform:active-worker-eval-count))
        do (sleep 0.002))
  (check "正在运行的格登记为 worker"
         (plusp (eikonal.editor.platform:active-worker-eval-count)))
  (check "全局 Stop 取消 1 个 worker"
         (= 1 (eikonal.editor.platform:cancel-active-worker-evals)))
  (let ((status (wait-status document "c-1")))
    (loop repeat 1000 until delivered do (sleep 0.002))
    (check "全局 Stop 让格进入 cancelled" (eq status :cancelled))
    (check "取消结果写入输出"
           (eq :cancelled delivered))))

;;; 4. Per-document close/cancel drops both queued and running work.

(let* ((document (make-document (list "(loop)")))
       (session (make-session document))
       (job (make-job document session "c-1" "(loop)"))
       (delivered nil))
  (setf (eikonal.editor.surface::code-cell-job-delivery-function job)
        (lambda (job blocks status message)
          (declare (ignore job blocks status message))
          (setf delivered t)))
  (eikonal.editor.surface::%enqueue-code-cell-job job)
  (loop repeat 1000 until (plusp (eikonal.editor.platform:active-worker-eval-count))
        do (sleep 0.002))
  (eikonal.editor.surface::%cancel-code-cell-document document)
  (let ((status (wait-status document "c-1")))
    (sleep 0.1)
    (check "文档取消让运行中的格进入 cancelled" (eq status :cancelled))
    (check "被取消的文档结果不再交付" (null delivered))))

;;; 5. Per-document FIFO order and cross-document serialization.

(defvar *nb1-order* nil)
(let* ((document (make-document
                  (list "(progn (sleep 0.2) (setf *nb1-order* (append *nb1-order* (list :a))))"
                        "(setf *nb1-order* (append *nb1-order* (list :b)))")))
       (session (make-session document)))
  (eikonal.editor.surface::%enqueue-code-cell-job
   (make-job document session "c-1"
             "(progn (sleep 0.2) (setf *nb1-order* (append *nb1-order* (list :a))))"))
  (eikonal.editor.surface::%enqueue-code-cell-job
   (make-job document session "c-2"
             "(setf *nb1-order* (append *nb1-order* (list :b)))"))
  (wait-status document "c-1")
  (wait-status document "c-2")
  (check "同文档 FIFO 按入队顺序执行" (equal '(:a :b) *nb1-order*)))

(let* ((document (make-document
                  (list "(setf *nb1-order* (append *nb1-order* (list :one)))"
                        "(setf *nb1-order* (append *nb1-order* (list :two)))")))
       (session (make-session document))
       (confirmed nil))
  (setf *nb1-order* nil)
  (let ((queued (eikonal.editor.surface::%run-all-code-cells
                 nil nil session
                 (lambda (frame count)
                   (declare (ignore frame))
                   (setf confirmed count)
                   t))))
    (check "run-all 多于一个格时确认一次"
           (and (= 2 queued) (= 2 confirmed)))
    (wait-status document "c-1")
    (wait-status document "c-2")
    (check "run-all 按文档顺序执行"
           (equal '(:one :two) *nb1-order*))))

(let* ((document (make-document
                  (list "(setf *nb1-order* (append *nb1-order* (list :cancelled)))"
                        "(setf *nb1-order* (append *nb1-order* (list :cancelled-2)))")))
       (session (make-session document))
       (confirmed nil))
  (setf *nb1-order* nil)
  (let ((queued (eikonal.editor.surface::%run-all-code-cells
                 nil nil session
                 (lambda (frame count)
                   (declare (ignore frame))
                   (setf confirmed count)
                   nil))))
    (sleep 0.05)
    (check "run-all 确认取消时不入队"
           (and (eq :cancelled queued)
                (= 2 confirmed)
                (null *nb1-order*)))))

(defvar *nb1-active* 0)
(defvar *nb1-max-active* 0)
(let* ((source "(progn (incf *nb1-active*) (setf *nb1-max-active* (max *nb1-max-active* *nb1-active*)) (sleep 0.2) (decf *nb1-active*))")
       (doc-a (make-document (list source)))
       (doc-b (make-document (list source)))
       (sess-a (make-session doc-a))
       (sess-b (make-session doc-b)))
  (eikonal.editor.surface::%enqueue-code-cell-job
   (make-job doc-a sess-a "c-1" source))
  (eikonal.editor.surface::%enqueue-code-cell-job
   (make-job doc-b sess-b "c-1" source))
  (wait-status doc-a "c-1")
  (wait-status doc-b "c-1")
  (check "跨文档的 live-image 求值串行，不出现重叠"
         (and (= 1 *nb1-max-active*) (= 0 *nb1-active*))))

(defvar *nb1-other-finished* nil)
(let* ((doc-a (make-document (list "(sleep 5)")))
       (doc-b (make-document (list "(setf *nb1-other-finished* t)")))
       (sess-a (make-session doc-a))
       (sess-b (make-session doc-b)))
  (setf *nb1-other-finished* nil)
  (eikonal.editor.surface::%enqueue-code-cell-job
   (make-job doc-a sess-a "c-1" "(sleep 5)"))
  (loop repeat 1000
        until (eq :running
                  (eikonal.editor.surface::code-cell-run-status doc-a "c-1"))
        do (sleep 0.002))
  (eikonal.editor.surface::%enqueue-code-cell-job
   (make-job doc-b sess-b "c-1" "(setf *nb1-other-finished* t)"))
  (eikonal.editor.surface::%cancel-code-cell-document doc-a)
  (let ((status-a (wait-status doc-a "c-1"))
        (status-b (wait-status doc-b "c-1")))
    (check "取消一份文档不影响另一文档队列"
           (and (eq :cancelled status-a)
                (eq :done status-b)
                *nb1-other-finished*))))

;;; 6. Session package and definitions.

(or (find-package "NB1-CODE-CELL-TEST")
    (make-package "NB1-CODE-CELL-TEST" :use '(:cl)))
(let* ((document (make-document (list "(in-package :nb1-code-cell-test)")))
       (session (make-session document)))
  (run-on document session "c-1" "(in-package :nb1-code-cell-test)")
  (multiple-value-bind (status job blocks)
      (run-on document session "c-1" "(defun shared () 41) (shared)")
    (declare (ignore status job))
    (check "in-package 改变会话后续格的包"
           (equal "41"
                  (second (assoc :result (render-blocks blocks)))))
    (check "两个格共享镜像里的定义"
           (let ((symbol (find-symbol "SHARED" "NB1-CODE-CELL-TEST")))
             (and symbol (fboundp symbol))))))

(or (find-package "NB1-SAME-CELL") (make-package "NB1-SAME-CELL" :use '(:cl)))
(let* ((document (make-document
                  (list "(in-package :nb1-same-cell) (defun same-cell-fn () :h)")))
       (session (make-session document))
       (result (run-on document session "c-1"
                       "(in-package :nb1-same-cell) (defun same-cell-fn () :h)")))
  (declare (ignore result))
  (check "整格预读：同格 in-package 不改变后续 form 的读取包"
         (and (null (find-symbol "SAME-CELL-FN" "NB1-SAME-CELL"))
              (not (null (find-symbol "SAME-CELL-FN" "CL-USER"))))))

;;; 7. Result replacement is one transaction and is undoable.

(let* ((document (make-document (list "(+ 1 2)")))
       (session (make-session document))
       (job (make-job document session "c-1" "(+ 1 2)"))
       (blocks nil))
  (setf (eikonal.editor.surface::code-cell-job-delivery-function job)
        (lambda (job blocks* status message)
          (declare (ignore job status message))
          (setf blocks blocks*)))
  (eikonal.editor.surface::%enqueue-code-cell-job job)
  (wait-status document "c-1")
  (loop repeat 1000 until blocks do (sleep 0.002))
  (check "运行开始不改 document、不建撤销"
         (= 0 (eikonal.document:document-undo-depth document)))
  (eikonal.editor.surface::%apply-code-cell-output job blocks)
  (check "输出替换是一次事务"
         (= 1 (eikonal.document:document-undo-depth document)))
  (let ((outputs (eikonal.code-cell:code-cell-output-nodes
                  (eikonal.document:document-node-at document 0))))
    (check "输出落到 code-cell 下"
           (and (= 1 (length outputs))
                (equal "3" (eikonal.document:node-plain-text (first outputs))))))
  (eikonal.base:session-undo session)
  (check "撤销恢复旧输出"
         (null (eikonal.code-cell:code-cell-output-nodes
                (eikonal.document:document-node-at document 0)))))

;;; 7b. Structured result nodes (NB2.1): generic runner protocol.

(defun structured-test-runner
    (&key source package session timeout stdout stderr trace package-updated)
  (declare (ignore source package session timeout stdout stderr trace
                   package-updated))
  (list :status :ok :printed "must-not-appear" :package "CL-USER"
        :result-nodes (list (eikonal.document:make-text-run
                             "structured result"))))

(defun invalid-test-runner
    (&key source package session timeout stdout stderr trace package-updated)
  (declare (ignore source package session timeout stdout stderr trace
                   package-updated))
  (list :status :ok :printed "" :package "CL-USER"
        :result-nodes
        (list (eikonal.code-cell:make-code-cell-block
               "nested" :language "lisp" :session "default"
               :id "nested-cell"))))

(eikonal.code-cell:register-code-cell-runner "nb1-structured"
                                             #'structured-test-runner)
(eikonal.code-cell:register-code-cell-runner "nb1-invalid"
                                             #'invalid-test-runner)

(let* ((document (make-output-document "(+ 1 2)" "old result"))
       (session (make-session document))
       (job (make-job document session "c-1" "(+ 1 2)"
                      :language "nb1-structured"))
       (blocks nil))
  (setf (eikonal.editor.surface::code-cell-job-delivery-function job)
        (lambda (job blocks* status message)
          (declare (ignore job status message))
          (setf blocks blocks*)))
  (eikonal.editor.surface::%enqueue-code-cell-job job)
  (let ((status (wait-status document "c-1")))
    (loop repeat 2000 until blocks do (sleep 0.002))
    (check "结构化结果 runner 完成"
           (eq status :done))
    (check "结果节点写成 :code-output :result 块"
           (and (= 1 (length blocks))
                (eq :result
                    (getf (eikonal.document:node-attributes
                           (first blocks))
                          :stream))
                (equal "structured result"
                       (eikonal.document:node-plain-text (first blocks)))
                (not (search "must-not-appear"
                             (eikonal.document:node-plain-text
                              (first blocks))))))
    (check "带 :result-nodes 时忽略 :printed 文本结果"
           (not (some (lambda (block)
                        (search "must-not-appear"
                                (eikonal.document:node-plain-text block)))
                      blocks)))
    (eikonal.editor.surface::%apply-code-cell-output job blocks)
    (let ((outputs (eikonal.code-cell:code-cell-output-nodes
                    (eikonal.document:document-node-at document 0))))
      (check "重跑替换旧输出为结构化结果"
             (and (= 1 (length outputs))
                  (equal "structured result"
                         (eikonal.document:node-plain-text
                          (first outputs))))))
    (eikonal.base:session-undo session)
    (let ((outputs (eikonal.code-cell:code-cell-output-nodes
                    (eikonal.document:document-node-at document 0))))
      (check "撤销恢复旧结果"
             (and (= 1 (length outputs))
                  (equal "old result"
                         (eikonal.document:node-plain-text
                          (first outputs))))))))

(let* ((document (make-output-document "(+ 1 2)" "old result"))
       (session (make-session document))
       (job (make-job document session "c-1" "(+ 1 2)" :language "nb1-invalid"))
       (delivered nil)
       (blocks nil))
  (setf (eikonal.editor.surface::code-cell-job-delivery-function job)
        (lambda (job blocks* status message)
          (declare (ignore job status message))
          (setf delivered t blocks blocks*)))
  (eikonal.editor.surface::%enqueue-code-cell-job job)
  (let ((status (wait-status document "c-1")))
    (sleep 0.05)
    (check "非法结果节点使格进入 error"
           (eq status :error))
    (check "非法结果节点不交付、旧输出不变"
           (and (null delivered)
                (null blocks)
                (= 1 (length (eikonal.code-cell:code-cell-output-nodes
                              (eikonal.document:document-node-at document 0))))
                (equal "old result"
                       (eikonal.document:node-plain-text
                        (first (eikonal.code-cell:code-cell-output-nodes
                                (eikonal.document:document-node-at
                                 document 0)))))))))

;;; 8. A deleted cell's result is dropped.

(let* ((document (make-document (list "(sleep 0.2) (+ 1 2)")))
       (session (make-session document))
       (job (make-job document session "c-1" "(sleep 0.2) (+ 1 2)"))
       (blocks nil))
  (setf (eikonal.editor.surface::code-cell-job-delivery-function job)
        (lambda (job blocks* status message)
          (declare (ignore job status message))
          (setf blocks blocks*)))
  (eikonal.editor.surface::%enqueue-code-cell-job job)
  (eikonal.document:document-delete
   document
   (eikonal.document:make-document-range
    (eikonal.document:make-document-position 0 0)
    (eikonal.document:make-document-position 1 0)))
  (wait-status document "c-1")
  (loop repeat 1000 until blocks do (sleep 0.002))
  (check "删除后的格结果丢弃"
         (null (eikonal.editor.surface::%apply-code-cell-output job blocks))))

;;; 9. No default 15-second watchdog.

(multiple-value-bind (status job blocks)
    (run-source "(progn (sleep 16) 42)")
  (declare (ignore job))
  (check "未设 :timeout 的长格不被 15 秒 watchdog 打断"
         (and (eq status :done)
              (equal '((:result "42")) (render-blocks blocks)))))

(format t "~&@@@ code-cell exec：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
