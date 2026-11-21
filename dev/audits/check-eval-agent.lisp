;;; 审计：DL1 后续——AI 开发面（编译诊断 / 内省 / 会话 / 客户端）。
;;;
;;;   sbcl --non-interactive --load check-eval-agent.lisp
;;;
;;; 回答的问题：AI 改完文件能不能看到编译警告与定义、能不能问镜像要
;;; describe/apropos/macroexpand/definition/disassembly、session 能不能把
;;; package 和 history 带过下一次一次性客户端调用。全部 headless，不需要窗口。
(cl:in-package #:cl-user)

(require :sb-bsd-sockets)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring (merge-pathnames "eikonal-eval-agent-state/"
                                   (uiop:temporary-directory))))
(ensure-directories-exist (uiop:getenv "EIKONAL_STATE_DIR"))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *socket-path*
  (merge-pathnames "eikonal-eval-agent.sock" (uiop:temporary-directory)))
(defparameter *source-path*
  ;; 必须在 eikonal checkout 里：镜像内 :lisp-compile-file 只允许编译仓库文件。
  (merge-pathnames "eikonal-dl1-agent-probe.lisp"
                   (uiop:pathname-directory-pathname *load-truename*)))
(defparameter *forbidden-path*
  (merge-pathnames "eikonal-dl1-forbidden.lisp"
                   (uiop:pathname-directory-pathname *load-truename*)))
(sb-posix:setenv "EIKONAL_AGENT_RUNTIME_WRITE" "1" 1)

(defun socket-request (request)
  (let ((socket (make-instance 'sb-bsd-sockets:local-socket :type :stream)))
    (sb-bsd-sockets:socket-connect socket (namestring *socket-path*))
    (let ((stream (sb-bsd-sockets:socket-make-stream
                   socket :input t :output t :buffering :full
                   :external-format :utf-8)))
      (unwind-protect
           (let ((*read-eval* nil))
             (write request :stream stream)
             (terpri stream)
             (force-output stream)
             (read stream nil :eof))
        (close stream)
        (sb-bsd-sockets:socket-close socket)))))

(with-open-file (out *source-path* :direction :output :if-exists :supersede
                                :external-format :utf-8)
  (write-string "(defun dl1-agent-probe (x)
  (+ x *dl1-agent-undefined*))
" out))

(defun run-client (&rest arguments)
  (sb-posix:setenv "EIKONAL_REPL_SOCKET_PATH" (namestring *socket-path*) 1)
  (uiop:run-program (cons (namestring
                           (merge-pathnames "../../dev/repl.sh" *load-truename*))
                          arguments)
                    :output :string :error-output :string
                    :ignore-error-status t))

(unwind-protect
     (progn
       (eikonal.editor.base::start-eval-socket :path *socket-path*)

       ;; 1. 编译诊断 + 定义扫描 + load
       (let ((row (socket-request
                   (list :op :compile-file :path (namestring *source-path*)
                         :load t :session "audit"))))
         (check "compile-file 成功并 load"
                (and (eq (getf row :status) :ok)
                     (getf row :loaded)
                     (fboundp 'dl1-agent-probe)))
         (check "compile-file 回报编译警告"
                (plusp (length (getf row :warnings))))
         (check "compile-file 回报定义与行号"
                (let ((definition (find "DL1-AGENT-PROBE" (getf row :definitions)
                                        :key (lambda (item) (getf item :name))
                                        :test #'string=)))
                  (and definition
                       (eq (getf definition :type) :defun)
                       (eql 1 (getf definition :line))))))

       ;; 1.6 --compile-load 与 --load 共用顶层算子白名单：类/结构不能借
       ;; :compile-file :load 钻进活镜像（2026-11-21）。
       (with-open-file (out *forbidden-path* :direction :output
                                          :if-exists :supersede
                                          :external-format :utf-8)
         (write-string "(defclass dl1-forbidden () ())" out))
       (let ((row (socket-request
                   (list :op :compile-file :path (namestring *forbidden-path*)
                         :load t :session "audit"))))
         (check "compile-load 拒绝白名单外的顶层算子"
                (and (eq (getf row :status) :failed)
                     (search "RUNTIME_COMPILE_REFUSED" (getf row :error)))
                (format nil "~s" row))
         (check "被拒绝的类没有被定义"
                (not (find-class 'dl1-forbidden nil))))

       ;; 1.5 镜像内平台查询：与 socket 共用 EVAL-AGENT 核心
       (check "platform :lisp-compile-file 返回警告/定义"
              (let ((row (eikonal.editor.base::platform-query
                          :lisp-compile-file
                          (list :file (namestring *source-path*)))))
                (and (eq (getf row :status) :ok)
                     (plusp (length (getf row :warnings)))
                     (find "DL1-AGENT-PROBE" (getf row :definitions)
                           :key (lambda (item) (getf item :name))
                           :test #'string=))))
       (check "platform :lisp-apropos / :lisp-find-definition / :lisp-disassemble"
              (and (find "MACROEXPAND"
                         (getf (eikonal.editor.base::platform-query
                                :lisp-apropos
                                (list :pattern "macroexpand" :package "CL"))
                               :symbols)
                         :key (lambda (item) (getf item :name))
                         :test #'string=)
                   (search "eval.lisp"
                           (getf (eikonal.editor.base::platform-query
                                  :lisp-find-definition
                                  (list :name "eikonal.editor.base:eval-string"))
                                 :path))
                   (plusp (length
                           (getf (eikonal.editor.base::platform-query
                                  :lisp-disassemble
                                  (list :name "eikonal.editor.base:eval-result-summary"))
                                 :text)))))
       (let ((saved (uiop:getenv "EIKONAL_AGENT_RUNTIME_WRITE")))
         (unwind-protect
              (progn
                (sb-posix:setenv "EIKONAL_AGENT_RUNTIME_WRITE" "1" 1)
                (check "镜像内 %platform-lisp-eval 支持 package"
                       (let ((row (eikonal.editor.base::%platform-lisp-eval
                                   "(package-name *package*)" nil
                                   :package "CL" :approval :none)))
                         (and (eq (getf row :status) :ok)
                              (search "COMMON-LISP" (getf row :printed))))))
           (sb-posix:setenv "EIKONAL_AGENT_RUNTIME_WRITE" (or saved "") 1)))

       (check "空列表时 EDITOR-BUFFERS 补当前页"
              (let ((eikonal.chat:*editor-bridge*
                      (eikonal.chat:make-editor-bridge
                       :list-buffers (lambda () nil)
                       :current-buffer (lambda ()
                                         (list :name "*scratch*" :current t)))))
                (equal '((:name "*scratch*" :current t))
                       (eikonal.chat:editor-buffers))))

       ;; 2. describe / apropos / macroexpand / find-definition / disassemble
       (check ":describe 给出 CAR 的文档"
              (let ((row (socket-request '(:op :describe :name "car" :package "CL"))))
                (and (eq (getf row :status) :ok)
                     (search "CAR" (getf row :text))
                     (eq (getf row :kind) :function))))
       (check ":apropos 找到 MACROEXPAND"
              (let ((row (socket-request '(:op :apropos :pattern "macroexpand"
                                           :package "CL"))))
                (and (eq (getf row :status) :ok)
                     (find "MACROEXPAND" (getf row :symbols)
                           :key (lambda (item) (getf item :name))
                           :test #'string=))))
       (check ":macroexpand 展开 WHEN"
              (let ((row (socket-request '(:op :macroexpand
                                           :form "(when t 1)" :package "CL"))))
                (and (eq (getf row :status) :ok)
                     (getf row :expanded-p)
                     (search "IF" (getf row :expanded)))))
       (check ":find-definition 定位 eval-string 的源文件"
              (let ((row (socket-request
                          '(:op :find-definition
                            :name "eikonal.editor.base:eval-string"))))
                (and (eq (getf row :status) :ok)
                     (search "eval.lisp" (getf row :path))
                     (integerp (getf row :character-offset)))))
       (check ":disassemble 返回函数机器码"
              (let ((row (socket-request
                          '(:op :disassemble
                            :name "eikonal.editor.base:eval-result-summary"))))
                (and (eq (getf row :status) :ok)
                     (plusp (length (getf row :text))))))

       ;; 3. session：package 跨调用保留，history 可回看
       (let ((saved (uiop:getenv "EIKONAL_REPL_LIVE")))
         (unwind-protect
              (progn
                (sb-posix:setenv "EIKONAL_REPL_LIVE" "1" 1)
                (check ":eval-live 把 package 存进 session"
                       (let ((row (socket-request
                                   '(:op :eval-live :session "audit"
                                     :package "CL"
                                     :form "(package-name *package*)"))))
                         (and (eq (getf row :status) :ok)
                              (search "COMMON-LISP" (getf row :printed)))))
                (check "同一 session 的下一次调用沿用 package"
                       (let ((row (socket-request
                                   '(:op :eval-live :session "audit"
                                     :form "(package-name *package*)"))))
                         (and (eq (getf row :status) :ok)
                              (search "COMMON-LISP" (getf row :printed)))))
                (check ":history 返回该 session 的 eval"
                       (let* ((row (socket-request
                                    '(:op :history :session "audit" :limit 5)))
                              (entries (getf row :entries)))
                         (and (eq (getf row :status) :ok)
                              (listp entries)
                              (plusp (length entries)))))
                (check ":session 显示持久化的 package"
                       (let ((row (socket-request
                                   '(:op :session :session "audit"))))
                         (and (eq (getf row :status) :ok)
                              (equal "COMMON-LISP" (getf row :package))))))
           (sb-posix:setenv "EIKONAL_REPL_LIVE" (or saved "") 1)))

       ;; 4. 客户端：--compile --json、--describe
       (multiple-value-bind (out err code)
           (run-client "--compile" (namestring *source-path*) "--json")
         (check "dev/repl.sh --compile --json 输出结构化结果"
                (and (eql 0 code)
                     (search "\"status\"" out)
                     (search "\"definitions\"" out)
                     (search "\"warnings\"" out))
                (format nil "exit=~a err=~s" code err)))
       (multiple-value-bind (out err code)
           (run-client "--describe" "car")
         (check "dev/repl.sh --describe 输出 CAR"
                (and (eql 0 code)
                     (search "CAR" out))
                (format nil "exit=~a err=~s" code err)))
       (multiple-value-bind (out err code)
           (run-client "--macroexpand" "(when t 1)" "--package" "CL")
         (check "dev/repl.sh --macroexpand 输出展开"
                (and (eql 0 code)
                     (search "IF" out))
                (format nil "exit=~a err=~s" code err)))
       (multiple-value-bind (out err code)
           (run-client "--find-definition" "eikonal.editor.base:eval-string")
         (check "dev/repl.sh --find-definition 输出源文件"
                (and (eql 0 code)
                     (search "eval.lisp" out))
                (format nil "exit=~a err=~s" code err)))
       (multiple-value-bind (out err code)
           (run-client "--history" "5" "--session" "audit")
         (check "dev/repl.sh --history 输出 session 记录"
                (and (eql 0 code)
                     (search "session audit" out))
                (format nil "exit=~a err=~s" code err)))
       (multiple-value-bind (out err code)
           (run-client "--json" "--show-session" "--session" "audit")
         (check "dev/repl.sh --json 输出 JSON"
                (and (eql 0 code)
                     (search "\"package\"" out)
                     (search "COMMON-LISP" out))
                (format nil "exit=~a err=~s" code err))))
  (eikonal.editor.base::stop-eval-socket)
  (when (probe-file *source-path*)
    (ignore-errors (delete-file *source-path*)))
  (when (probe-file *forbidden-path*)
    (ignore-errors (delete-file *forbidden-path*))))

(check "stop 之后 socket 文件被删掉" (not (probe-file *socket-path*)))

(unless (report-audit :label "eval agent 检查")
  (uiop:quit 1))
(format t "~&@@@ EVAL-AGENT-OK~%")
(finish-output)
(uiop:quit 0)
