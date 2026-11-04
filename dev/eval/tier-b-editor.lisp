;;; Tier B「editor-* vs 仅 bash」臂。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/eval/tier-b-editor.lisp
;;;
;;; 两臂共用同一批编辑器问题与 oracle（answer.txt 精确匹配），区别只在是否装
;;; editor-* 工具；bash 两臂都有，所以这是「平台工具 vs 仅文件」的对照。
;;; TIERB_ARM=platform|file 选择一臂；TIERB_REPEATS 默认 1。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(let ((init (merge-pathnames ".eikonal.d/config.lisp" (user-homedir-pathname))))
  (when (probe-file init) (load init)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t)
  (ql:quickload "eikonal.harness.boot.minimal" :silent t)
  (ql:quickload "eikonal.harness.boot.turn" :silent t)
  (ql:quickload "eikonal.harness.util.crypto" :silent t))

(defparameter *arm* (or (uiop:getenv "TIERB_ARM") "platform"))
;; 档位（EIKONAL_CHAT_MODE）：记录与指纹都带它（AM1 §3.6）。
(defparameter *action-space*
  (eikonal.chat.harness::action-space-from-environment))
(defparameter *root*
  (merge-pathnames ".dsh-scratch/tier-b-editor/"
                   (uiop:pathname-parent-directory-pathname
                    (uiop:pathname-parent-directory-pathname
                     (uiop:pathname-parent-directory-pathname *load-truename*)))))

;;; 一个离屏 frame + 桥：editor-* 工具只认这个。
(defparameter *frame* nil)
;; 干跑只看 mode/指纹，不需要 frame：省掉 SDL 与窗口线程，退出也干净。
(unless (uiop:getenv "TIERB_DRY_RUN")
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "tier-b-editor-frame")
  (loop repeat 3000 until (and *frame* (eq (ignore-errors (eikonal.clim:frame-state *frame*)) :enabled))
        do (sleep 0.01))
  (setf eikonal.chat:*editor-bridge*
        (eikonal.editor.base::editor-bridge-for-frame *frame*)))

(defun write-file (dir name text)
  (with-open-file (out (merge-pathnames name dir) :direction :output
                       :if-exists :supersede :if-does-not-exist :create)
    (write-string text out)))
(defun read-file (dir name)
  (let ((path (merge-pathnames name dir)))
    (when (probe-file path) (uiop:read-file-string path))))
(defun trim (x) (and x (string-trim '(#\Space #\Tab #\Return #\Newline) x)))
(defun answer= (dir expected) (let ((x (trim (read-file dir "answer.txt"))))
                                (and x (string= x (trim expected)))))
(defun prose (&rest parts)
  "把超过 120 列的长提示拆到多行源码里；段与段之间补一个空格。"
  (format nil "~{~a~^ ~}" parts))

(defparameter *tasks*
  (list (list :id "E1-display-name"
              :prompt "Answer with the M-x display name of the command find-file."
              :check (lambda (dir) (answer= dir "Find file")))
        (list :id "E2-save-keys"
              :prompt "Answer with the key sequence that invokes save-buffer."
              :check (lambda (dir) (answer= dir "C-x C-s")))
        (list :id "E3-source-file"
              :prompt (prose "Answer with the file name (basename only) that defines the"
                             "function help-find-symbol.")
              :check (lambda (dir) (answer= dir "help-data.lisp")))
        (list :id "E4-callable"
              :prompt (prose "Answer yes or no: can an agent call the command find-file"
                             "through editor-call-command?")
              :check (lambda (dir) (answer= dir "no")))
        (list :id "E5-approval"
              :prompt (prose "Answer with the approval mode (never or ask) of the command"
                             "revert-buffer.")
              :check (lambda (dir) (answer= dir "ask")))
        (list :id "E6-whereis"
              :prompt "Answer with the command invoked by the key sequence C-x C-f."
              :check (lambda (dir) (answer= dir "find-file")))))

(defun fingerprint (config)
  (eikonal.harness.util.crypto:sha256-hex
   (format nil "tier=B-editor;arm=~a;mode=~a;model=~a;provider=~a;tasks=~{~a~^,~};prompt=v1;tools=~a"
           *arm*
           (eikonal.chat.harness::action-space-name *action-space*)
           (getf config :model) (getf config :provider)
           (mapcar (lambda (task) (getf task :id)) *tasks*)
           (if (string= *arm* "platform") "editor" "bash"))))

(defun run-task (task repeat)
  (let* ((dir (merge-pathnames (format nil "~a/r~a/" (getf task :id) repeat) *root*)))
    (ensure-directories-exist dir)
    (let* ((config (eikonal.harness.boot.minimal:resolve-config (list :workspace (namestring dir))))
           (fp (fingerprint config))
           (start (get-internal-real-time))
           (timed-out-p nil))
      (multiple-value-bind (ctx tree-path)
          (eikonal.harness.boot.minimal:boot-tree config)
        (unwind-protect
             (progn
               (when (string= *arm* "platform")
                 (eikonal.chat.harness::%install-editor-tools ctx))
               (multiple-value-bind (agent id dispose)
                   (eikonal.harness.boot.turn:create-agent ctx config (namestring dir))
                 (declare (ignore id))
                 (unwind-protect
                      (multiple-value-bind (session end)
                          (eikonal.harness.boot.turn:run-turn
                           agent
                           (format nil
                                   (concatenate
                                    'string
                                    "~a Always write the final answer to answer.txt in the"
                                    " current directory; do not put the answer only in your"
                                    " reply.~%")
                                   (getf task :prompt)))
                        (declare (ignore end session)))
                   (when dispose (ignore-errors (funcall dispose)))))
          (ignore-errors (eikonal.harness.boot.minimal:dispose-tree ctx tree-path)))
        (let* ((ms (round (* 1000 (- (get-internal-real-time) start))
                          internal-time-units-per-second))
               (passed (funcall (getf task :check) dir)))
          (format t "~&RESULT|~a|~a|~a|~a|~a~%"
                  *arm* (getf task :id) repeat
                  (cond (timed-out-p "TIMEOUT") (passed "PASS") (t "FAIL")) ms)
          (with-open-file (out (merge-pathnames "results.jsonl" *root*)
                               :direction :output :if-exists :append
                               :if-does-not-exist :create)
            (format out
                    (concatenate
                     'string
                     "{\"tier\":\"B-editor\",\"arm\":\"~a\",\"mode\":\"~a\",\"task\":\"~a\","
                     "\"repeat\":~a,\"passed\":~a,\"timeout\":~a,\"duration_ms\":~a,"
                     "\"fingerprint\":\"~a\"}~%")
                    *arm* (eikonal.chat.harness::action-space-name *action-space*)
                    (getf task :id) repeat
                    (if (and passed (not timed-out-p)) "true" "false")
                    (if timed-out-p "true" "false") ms fp))
          (finish-output)))))))

(defun main ()
  (ensure-directories-exist *root*)
  ;; TIERB_DRY_RUN=1：只解析配置、打印 mode 与指纹，不建 frame 也不调模型（冒烟用）。
  (when (uiop:getenv "TIERB_DRY_RUN")
    (let ((config (eikonal.harness.boot.minimal:resolve-config
                   (list :workspace (namestring *root*)))))
      (format t "~&DRY-RUN: arm=~a mode=~a~%fingerprint=~a~%"
              *arm* (eikonal.chat.harness::action-space-name *action-space*)
              (fingerprint config))
      (finish-output)
      (uiop:quit 0)))
  (let ((repeats (let ((v (uiop:getenv "TIERB_REPEATS"))) (if v (parse-integer v) 1))))
    (format t "~&TIER-B-EDITOR: arm=~a tasks=~d repeats=~d~%" *arm* (length *tasks*) repeats)
    (finish-output)
    (let ((only (uiop:getenv "TIERB_ONLY"))
          (repeat (uiop:getenv "TIERB_REPEAT"))
          (tasks *tasks*))
      (when (and only (plusp (length only)))
        (setf tasks (remove-if-not (lambda (task) (string= (getf task :id) only))
                                   tasks)))
      (if (and repeat (plusp (length repeat)))
          (dolist (task tasks) (run-task task (parse-integer repeat)))
          (dolist (task tasks)
            (dotimes (i repeats) (run-task task (1+ i))))))
    (format t "~&DONE~%")
    (finish-output)
    (uiop:quit 0)))

(main)
