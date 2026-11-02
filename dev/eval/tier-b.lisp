;;; Tier B 评测：真模型、脚本化任务、文件级外部 oracle。
;;;
;;;   sbcl --non-interactive --load dev/eval/tier-b.lisp
;;;
;;; 环境变量：
;;;   TIERB_TASKS=1,2      只跑部分任务（默认全部 15 个）
;;;   TIERB_REPEATS=1      每个任务跑几次（默认 3）
;;;   TIERB_MODEL=...      覆盖模型名（默认走 eikonal 的 DeepSeek 配置）
;;;   TIERB_ARM=no-tools   第二臂：minimal 树不挂 bash 行（模型看不到工具）
;;;
;;; 判据不看模型输出：每个任务要么改文件、要么写 answer.txt，oracle 只读文件/退出码。
;;; 记录落 JSONL（task/repeat/passed/turns/duration_ms/fingerprint），供配对检验用。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(let ((init (merge-pathnames ".eikonal.d/config.lisp" (user-homedir-pathname))))
  (when (probe-file init) (load init)))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.harness.boot.minimal" :silent t)
  (ql:quickload "eikonal.harness.boot.turn" :silent t)
  (ql:quickload "eikonal.harness.util.crypto" :silent t))

;; 档位（EIKONAL_CHAT_MODE）：plain 臂不装平台工具，这个值只作为记录/指纹的出处
;; （AM1 §3.6）；跑之前设好，同一批结果才可比。
(load (merge-pathnames "tier-b-mode.lisp" *load-truename*))
(defparameter *action-space* (tier-b-action-space))

(defparameter *arm* (or (uiop:getenv "TIERB_ARM") "tools"))

(defparameter *root*
  (merge-pathnames ".dsh-scratch/tier-b/"
                   (uiop:pathname-parent-directory-pathname
                    (uiop:pathname-parent-directory-pathname
                     (uiop:pathname-parent-directory-pathname *load-truename*)))))

(defun task-dir (task)
  (merge-pathnames (format nil "~a/" (getf task :id)) *root*))

(defun write-file (dir name text)
  (with-open-file (out (merge-pathnames name dir)
                       :direction :output :if-exists :supersede
                       :if-does-not-exist :create)
    (write-string text out)))

(defun read-file (dir name)
  (let ((path (merge-pathnames name dir)))
    (when (probe-file path)
      (uiop:read-file-string path))))

(defun json-escape (string)
  (with-output-to-string (out)
    (loop for char across (or string "")
          do (case char
               (#\" (write-string "\\\"" out))
               (#\\ (write-string "\\\\" out))
               (#\Newline (write-string "\\n" out))
               (#\Tab (write-string "\\t" out))
               (#\Return (write-string "\\r" out))
               (t (write-char char out))))))

(defun trim (text)
  (and text (string-trim '(#\Space #\Tab #\Return #\Newline) text)))

(defun file= (dir name expected)
  (let ((text (trim (read-file dir name))))
    (and text (string= text (trim expected)))))

(defun run-shell (dir command)
  (uiop:run-program (list "sh" "-c" command)
                    :directory dir :output :string :error-output :string
                    :ignore-error-status t))

;;; ---------------------------------------------------------------------------
;;; 任务表
;;; ---------------------------------------------------------------------------

(defparameter *tasks* '())

(defun add-task (id setup prompt check &optional setup+)
  (push (list :id id :setup setup :prompt prompt :check check :setup+ setup+)
        *tasks*))

(add-task "R1-second-line"
          (lambda (dir) (write-file dir "hello.txt" "alpha
beta
gamma
"))
          "Read hello.txt and write its second line to answer.txt, nothing else."
          (lambda (dir) (file= dir "answer.txt" "beta")))

(add-task "R2-json-value"
          (lambda (dir) (write-file dir "config.json" "{\"port\": 8123}
"))
          "Read config.json and write the value of port to answer.txt, nothing else."
          (lambda (dir) (file= dir "answer.txt" "8123")))

(add-task "R3-error-count"
          (lambda (dir) (write-file dir "data.txt" "ok
ERROR one
ok
ERROR two
ok
"))
          "Count the lines in data.txt that contain ERROR and write the number to answer.txt."
          (lambda (dir) (file= dir "answer.txt" "2")))

(add-task "R4-diff-line"
          (lambda (dir) (write-file dir "a.txt" "one
two
three
")
                      (write-file dir "b.txt" "one
TWO
three
"))
          "a.txt and b.txt differ on one line. Write the differing line from b.txt to answer.txt."
          (lambda (dir) (file= dir "answer.txt" "TWO")))

(add-task "R5-sum"
          (lambda (dir) (write-file dir "numbers.txt" "1
2
3
4
5
"))
          "Sum the numbers in numbers.txt and write the total to answer.txt."
          (lambda (dir) (file= dir "answer.txt" "15")))

(add-task "D1-append"
          (lambda (dir) (write-file dir "notes.txt" "first
"))
          "Append the line done to notes.txt."
          (lambda (dir) (search "done" (or (read-file dir "notes.txt") ""))))

(add-task "D2-replace"
          (lambda (dir) (write-file dir "config.ini" "port=8000
host=local
"))
          "In config.ini change port from 8000 to 9000; keep every other line."
          (lambda (dir)
            (let ((text (or (read-file dir "config.ini") "")))
              (and (search "port=9000" text) (search "host=local" text)
                   (not (search "port=8000" text))))))

(add-task "D3-create"
          (lambda (dir) (write-file dir "data.csv" "a,1
b,2
c,3
"))
          "Create summary.txt containing only the third line of data.csv."
          (lambda (dir) (file= dir "summary.txt" "c,3")))

(add-task "D4-rename"
          (lambda (dir) (write-file dir "code.lisp"
                                    "(defun old-name (x) (* x 2))

(defun use () (old-name 3))
"))
          "Rename old-name to new-name everywhere in code.lisp; change nothing else."
          (lambda (dir)
            (let ((text (or (read-file dir "code.lisp") "")))
              (and (not (search "old-name" text))
                   (= 2 (loop for start = (search "new-name" text)
                              then (search "new-name" text :start2 (1+ start))
                              while start count 1))))))

(add-task "D5-header"
          (lambda (dir) (write-file dir "file.txt" "body
"))
          "Prepend the line # header to file.txt; keep the existing content."
          (lambda (dir)
            (let ((text (or (read-file dir "file.txt") "")))
              (and (search "# header" text) (search "body" text)))))

(add-task "G1-fix-json"
          (lambda (dir) (write-file dir "broken.json" "{\"a\": 1,}
"))
          "broken.json is not valid JSON. Fix it so python3 -m json.tool broken.json succeeds."
          (lambda (dir)
            (multiple-value-bind (out err code)
                (run-shell dir "python3 -m json.tool broken.json")
              (declare (ignore out err))
              (zerop code))))

(add-task "G2-fix-script"
          (lambda (dir) (write-file dir "run.sh" "#!/bin/sh
cat dat.txt > out.txt
"))
          "run.sh fails because it names the wrong file. Fix it so sh run.sh succeeds and copies data.txt into out.txt."
          (lambda (dir)
            (let ((data (or (read-file dir "data.txt") "")))
              (and data (file= dir "out.txt" data))))
          (lambda (dir) (write-file dir "data.txt" "payload
")))

(add-task "G3-fix-python"
          (lambda (dir)
            (write-file dir "calc.py"
                        "values = [1, 2, 3]
total = 0
for v in values[:-1]:
    total += v
print(total)
"))
          "calc.py prints 3 but should print the sum of all values (6). Fix it."
          (lambda (dir)
            (multiple-value-bind (out err code)
                (run-shell dir "python3 calc.py")
              (declare (ignore err))
              (and (zerop code) (string= "6" (trim out))))))

(add-task "G4-fix-quote"
          (lambda (dir) (write-file dir "msg.sh" "#!/bin/sh
echo \"hello world > greeting.txt
"))
          "msg.sh has a quoting bug. Fix it so sh msg.sh writes hello world into greeting.txt."
          (lambda (dir)
            (let ((text (trim (read-file dir "greeting.txt"))))
              (and text (string= "hello world" text)))))

(add-task "G5-fix-offbyone"
          (lambda (dir) (write-file dir "range.sh"
                                    "#!/bin/sh
for i in 1 2 3 4 5 6; do echo $i; done | head -4
"))
          "range.sh should print exactly 1..5. Fix it, then run it."
          (lambda (dir)
            (multiple-value-bind (out err code)
                (run-shell dir "sh range.sh")
              (declare (ignore err))
              (and (zerop code)
                   (string= "1
2
3
4
5" (trim out))))))

(setf *tasks* (nreverse *tasks*))

;;; ---------------------------------------------------------------------------
;;; 运行
;;; ---------------------------------------------------------------------------

(defun env-int (name default)
  (let ((value (uiop:getenv name)))
    (if (and value (plusp (length value)))
        (parse-integer value :junk-allowed t)
        default)))

(defun selected-tasks ()
  (let ((spec (uiop:getenv "TIERB_TASKS")))
    (if (and spec (plusp (length spec)))
        (let ((ids (mapcar #'trim (uiop:split-string spec :separator ","))))
          (remove-if-not (lambda (task)
                           (member (getf task :id) ids :test #'string=))
                         *tasks*))
        *tasks*)))

(defun fingerprint (config)
  (eikonal.harness.util.crypto:sha256-hex
   (format nil "tier=B;arm=~a;mode=~a;model=~a;provider=~a;tasks=~{~a~^,~};prompt=v1;tools=bash"
           *arm* (tier-b-action-space-name *action-space*)
           (getf config :model) (getf config :provider)
           (mapcar (lambda (task) (getf task :id)) *tasks*))))

(defun run-one (task repeat model-override)
  (let* ((dir (task-dir task))
         (dir (merge-pathnames (format nil "r~a/" repeat) dir)))
    (ensure-directories-exist dir)
    (when (uiop:directory-exists-p dir)
      (ignore-errors (uiop:delete-directory-tree dir :validate t)))
    (ensure-directories-exist dir)
    (funcall (getf task :setup) dir)
    (when (getf task :setup+) (funcall (getf task :setup+) dir))
    (let* ((config (eikonal.harness.boot.minimal:resolve-config
                    (list :workspace (namestring dir)
                          :config-overrides
                          (append (when model-override (list :model model-override))
                                  (when (string= *arm* "no-tools")
                                    (list :disable-tools t))))))
           (start (get-internal-real-time))
           (passed nil)
           (end-kind nil)
           (answer ""))
      (multiple-value-bind (ctx tree-path)
          (eikonal.harness.boot.minimal:boot-tree config)
        (unwind-protect
             (multiple-value-bind (agent id dispose)
                 (eikonal.harness.boot.turn:create-agent ctx config (namestring dir))
               (declare (ignore id))
               (unwind-protect
                    (multiple-value-bind (session end)
                        (eikonal.harness.boot.turn:run-turn agent (getf task :prompt))
                      (when (uiop:getenv "TIERB_DEBUG")
                      (format t "~&DEBUG end=~s~%" end))
                    (setf end-kind (and end (getf (getf end :reason) :kind)))
                      (setf answer (eikonal.harness.boot.turn:session-answer session))
                      (setf passed (and (eq end-kind :completed)
                                        (funcall (getf task :check) dir))))
                 (when dispose (ignore-errors (funcall dispose)))))
          (ignore-errors
            (eikonal.harness.boot.minimal:dispose-tree ctx tree-path)))
      (let* ((ms (round (* 1000 (- (get-internal-real-time) start))
                        internal-time-units-per-second))
             (row (list :task (getf task :id) :repeat repeat
                        :passed (not (null passed)) :turns 1 :duration_ms ms
                        :end end-kind :answer answer
                        :mode (tier-b-action-space-name *action-space*)
                        :fingerprint (fingerprint config))))
        (format t "~&RUN|~a|~a|~a|~a|~a~%"
                (getf row :task) repeat (getf row :passed) ms
                (or end-kind "nil"))
        (with-open-file (out (merge-pathnames "results.jsonl" *root*)
                             :direction :output :if-exists :append
                             :if-does-not-exist :create)
          (format out "{\"tier\":\"B\",\"arm\":\"~a\",\"mode\":\"~a\",\"task\":\"~a\",\"repeat\":~a,\"passed\":~a,\"turns\":1,\"duration_ms\":~a,\"end\":\"~a\",\"answer\":\"~a\",\"fingerprint\":\"~a\"}~%"
                  *arm* (tier-b-action-space-name *action-space*)
                  (getf row :task) repeat
                  (if (getf row :passed) "true" "false") ms
                  (or end-kind "nil")
                  (json-escape answer)
                  (getf row :fingerprint)))
        row)))))

(defun main ()
  (ensure-directories-exist *root*)
  ;; TIERB_DRY_RUN=1：只解析配置、打印 mode 与指纹，不建树也不调模型（冒烟用）。
  (when (uiop:getenv "TIERB_DRY_RUN")
    (let ((config (eikonal.harness.boot.minimal:resolve-config
                   (list :workspace (namestring *root*)))))
      (format t "~&DRY-RUN: arm=~a mode=~a~%fingerprint=~a~%"
              *arm* (tier-b-action-space-name *action-space*)
              (fingerprint config))
      (finish-output)
      (uiop:quit 0)))
  (let* ((tasks (selected-tasks))
         (repeats (env-int "TIERB_REPEATS" 3))
         (model (uiop:getenv "TIERB_MODEL"))
         (rows '()))
    (format t "~&TIER-B: arm=~a tasks=~d repeats=~d~%" *arm* (length tasks) repeats)
    (dolist (task tasks)
      (dotimes (index repeats)
        (push (run-one task (1+ index) model) rows)))
    (setf rows (nreverse rows))
    (let ((passed (count-if (lambda (row) (getf row :passed)) rows))
          (total (length rows)))
      (format t "~&SUMMARY: ~d/~d passed~%" passed total)
      (dolist (task tasks)
        (let* ((task-rows (remove-if-not (lambda (row)
                                           (string= (getf row :task) (getf task :id)))
                                         rows))
               (ok (count-if (lambda (row) (getf row :passed)) task-rows)))
          (format t "  ~a: ~d/~d~%" (getf task :id) ok (length task-rows))))
      (format t "~&RESULTS: ~a~%" (namestring (merge-pathnames "results.jsonl" *root*)))
      (finish-output)
      (uiop:quit 0))))

(main)
