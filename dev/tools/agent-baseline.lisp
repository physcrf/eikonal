;;;; agent-baseline.lisp — agent 指标基线（可选诊断，不属于路线图判据）。
;;;;
;;;;   sbcl --non-interactive --load dev/tools/agent-baseline.lisp [-- --chat-dir DIR]
;;;;
;;;; 输入是 eikonal 自己的聊天会话文件（默认 ~/.eikonal.d/chats/<workspace>/<id>.sexp，
;;;; 版本 2）。每个会话当一个“任务”：
;;;;   * 回合数 = assistant 的 text/tool-call 消息数（不含 reasoning）；
;;;;   * 墙钟 = 最后一条消息时间 - 第一条 user 消息时间（秒）；
;;;;   * 工具错误率 = :ERROR-P 的 tool-result / 全部 tool-result；
;;;;   * 人工干预次数 = user 消息数 - 1（同一会话里追加/纠正的次数）。
;;;; 输出 markdown 到 stdout；不写盘。
(cl:in-package #:cl-user)

(defun %arg-after (flag default)
  (let ((args (cdr sb-ext:*posix-argv*)))
    (or (let ((tail (member flag args :test #'string=)))
          (and tail (second tail)))
        default)))

(defun %read-session (path)
  (handler-case
      (with-open-file (in path :external-format :utf-8)
        (let ((*read-eval* nil)
              (*package* (find-package :cl-user)))
          (read in nil nil)))
    (error () nil)))

(defun %session-messages (form)
  (let ((session (and (consp form) (getf form :session))))
    (and session (getf session :messages))))

(defun %median (values)
  (let* ((sorted (sort (copy-list values) #'<))
         (count (length sorted)))
    (cond ((zerop count) 0)
          ((oddp count) (nth (floor count 2) sorted))
          (t (/ (+ (nth (1- (floor count 2)) sorted)
                   (nth (floor count 2) sorted))
                2.0)))))

(defun %assistant-step-p (message)
  (member (getf message :kind) '(:text :tool-call) :test #'eq))

(defun %message-time (message)
  (or (getf message :timestamp) 0))

(defun %split-tasks (messages)
  "按 user 消息切成任务；每个任务是 (USER . MESSAGES-AFTER)。"
  (let ((tasks '())
        (current nil))
    (dolist (message messages)
      (if (eq (getf message :role) :user)
          (progn (when current (push (nreverse current) tasks))
                 (setf current (list message)))
          (when current (push message current))))
    (when current (push (nreverse current) tasks))
    (nreverse tasks)))

(defun %assistant-step-p (message)
  (member (getf message :kind) '(:text :tool-call) :test #'eq))

(defun %measure-task (task)
  (let* ((user (first task))
         (body (rest task))
         (assistants (remove-if-not (lambda (m) (eq (getf m :role) :assistant)) body))
         (results (remove-if-not (lambda (m) (eq (getf m :kind) :tool-result)) body))
         (errors (count-if (lambda (m) (getf m :error-p)) results))
         (times (remove 0 (mapcar #'%message-time body)))
         (final-p (some (lambda (m) (and (eq (getf m :role) :assistant)
                                         (getf m :final-p)))
                        body))
         (wallclock (if times
                        (- (reduce #'max times) (%message-time user))
                        0)))
    (list :steps (count-if #'%assistant-step-p assistants)
          :wallclock (max 0 wallclock)
          :tool-results (length results)
          :tool-errors errors
          :final-p (not (null final-p)))))

(defun %measure-session (path)
  (let* ((messages (%session-messages (%read-session path)))
         (tasks (and messages (%split-tasks messages)))
         (rows '())
         (previous-final-p t))
    (dolist (task tasks)
      (let ((row (%measure-task task)))
        ;; 前一个任务没有正式回答就又被 user 打断，算一次人工干预。
        (setf (getf row :intervention) (not previous-final-p))
        (setf previous-final-p (getf row :final-p))
        (push row rows)))
    (when rows
      (list :path (namestring path) :rows (nreverse rows)))))

(defun %session-files (directory)
  (let ((result '()))
    (dolist (workspace (uiop:subdirectories directory))
      (dolist (file (uiop:directory-files workspace "*.sexp"))
        (unless (string= (file-namestring file) "workspace.sexp")
          (push file result))))
    (sort result #'string< :key #'namestring)))

(let* ((directory (probe-file (%arg-after "--chat-dir"
                                          (namestring
                                           (merge-pathnames
                                            "~/.eikonal.d/chats/")))))
       (files (and directory (%session-files directory)))
       (sessions (remove nil (mapcar #'%measure-session files)))
       (rows (loop for session in sessions
                   append (getf session :rows))))
  (format t "~&# agent baseline（tasks = user messages）~%")
  (format t "~&chat dir: ~a~%" (or (and directory (namestring directory)) "N/A"))
  (format t "~&sessions: ~d；tasks: ~d~%" (length sessions) (length rows))
  (when rows
    (format t "~%| session | tasks | median steps | median wallclock s | tool results | tool errors | interventions |~%")
    (format t "| --- | ---: | ---: | ---: | ---: | ---: | ---: |~%")
    (dolist (session sessions)
      (let ((session-rows (getf session :rows)))
        (format t "| ~a | ~d | ~a | ~,1f | ~d | ~d | ~d |~%"
                (file-namestring (getf session :path))
                (length session-rows)
                (%median (mapcar (lambda (r) (getf r :steps)) session-rows))
                (%median (mapcar (lambda (r) (getf r :wallclock)) session-rows))
                (reduce #'+ session-rows :key (lambda (r) (getf r :tool-results)))
                (reduce #'+ session-rows :key (lambda (r) (getf r :tool-errors)))
                (count-if (lambda (r) (getf r :intervention)) session-rows))))
    (let* ((results (reduce #'+ rows :key (lambda (row) (getf row :tool-results))))
           (errors (reduce #'+ rows :key (lambda (row) (getf row :tool-errors)))))
      (format t "~%**median steps / task:** ~a~%"
              (%median (mapcar (lambda (r) (getf r :steps)) rows)))
      (format t "~%**median wallclock / task:** ~,1f s~%"
              (%median (mapcar (lambda (r) (getf r :wallclock)) rows)))
      (format t "~%**tool error rate:** ~,2f%（~d / ~d）~%"
              (if (plusp results) (* 100.0 (/ errors results)) 0.0)
              errors results)
      (format t "~%**interventions (tasks without a prior final answer):** ~d / ~d~%"
              (count-if (lambda (r) (getf r :intervention)) rows)
              (length rows))))
  (finish-output))
