;;; 变异自检的驱动器：注入已知 bug，跑对应审计，要求它变红（Q1-A2）。
;;;
;;;   sbcl --non-interactive --load dev/audits/mutation-check.lisp
;;;
;;; 正常由 dev/mutation-check.sh 在 `git worktree` 副本里调用。直接在本 checkout
;;; 跑也行，但会临时改动被跟踪的文件（每颗种子跑完立刻还原，unwind-protect 兜住
;;; 中断；真被 SIGKILL 打断就 `git checkout -- <file>`）。
;;;
;;; 种子在 mutation-seeds.sexp，每条是：
;;;
;;;   (:id "事务不前进 revision"
;;;    :audit "document-transaction"
;;;    :file "code/document/simple-document.lisp"
;;;    :find "  (incf (document-revision document))"
;;;    :replace "  (document-revision document)"
;;;    :why "revision 断言必须红")
;;;
;;; 判定口径：
;;;   * 审计进程非零退出，且输出里有 `@@@` 行 -> RED（断言真的抓到了）；
;;;   * 非零退出但没有 `@@@` 行 -> ERROR（编译/加载就挂了，不算证据）；
;;;   * 零退出 -> GREEN（审计没抓到，回去补断言）。
;;;
;;; 环境变量：
;;;   MUTATION_ONLY=id1,id2     只跑指定种子（默认全部）
;;;   MUTATION_TIMEOUT=300      单个审计的超时秒数
;;;   MUTATION_RESULTS=<path>   结果 JSONL 的落盘路径
;;;   MUTATION_RED_TARGET=0.9   变红率下限，低于它整体非零退出
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defparameter *seeds-file* (merge-pathnames "mutation-seeds.sexp" *load-truename*))
(defparameter *results-file*
  (let ((override (uiop:getenv "MUTATION_RESULTS")))
    (if (and override (plusp (length override)))
        (uiop:ensure-pathname override)
        (merge-pathnames "mutation-results.jsonl" *load-truename*))))
(defparameter *timeout* (or (ignore-errors
                             (parse-integer (uiop:getenv "MUTATION_TIMEOUT")))
                            300))
(defparameter *red-target*
  (or (ignore-errors (read-from-string (uiop:getenv "MUTATION_RED_TARGET")))
      0.9))

(defun split-commas (text)
  (when (and text (plusp (length text)))
    (mapcar (lambda (item) (string-trim '(#\Space #\Tab) item))
            (uiop:split-string text :separator ","))))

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

(defun git-head ()
  (string-trim '(#\Space #\Tab #\Newline)
               (uiop:run-program '("git" "rev-parse" "HEAD") :directory *checkout*
                                 :output :string :error-output :string
                                 :ignore-error-status t)))

(defun read-seeds ()
  "读种子表；坏数据在读到时就报出是哪一条，不留到跑的时候。"
  (with-open-file (in *seeds-file* :external-format :utf-8)
    (let ((*read-eval* nil)
          (*package* (find-package '#:cl-user)))
      (let ((seeds (read in)))
        (unless (listp seeds)
          (error "~a: 顶层应当是种子列表" *seeds-file*))
        (dolist (seed seeds)
          (dolist (key '(:id :audit :file :find :replace :why))
            (unless (getf seed key)
              (error "种子缺 ~a：~s" key seed)))
          (unless (probe-file (merge-pathnames (getf seed :file) *checkout*))
            (error "种子 ~a 的文件不存在：~a" (getf seed :id) (getf seed :file))))
        seeds))))

(defun selected-seeds ()
  (let ((only (split-commas (uiop:getenv "MUTATION_ONLY"))))
    (if only
        (let ((picked (remove-if-not (lambda (seed)
                                       (member (getf seed :id) only :test #'string=))
                                     (read-seeds))))
          (dolist (id only)
            (unless (find id picked :key (lambda (seed) (getf seed :id))
                          :test #'string=)
              (error "MUTATION_ONLY 里的 ~a 不在种子表里" id)))
          picked)
        (read-seeds))))

(defun count-occurrences (needle haystack)
  (loop with start = 0
        for at = (search needle haystack :start2 start)
        while at
        count 1
        do (setf start (+ at (length needle)))))

(defun patch-text (text seed)
  "把 TEXT 里唯一一处 :FIND 换成 :REPLACE；不唯一就报错（种子会漂）。"
  (let ((find (getf seed :find))
        (replace (getf seed :replace)))
    (let ((occurrences (count-occurrences find text)))
      (unless (= occurrences 1)
        (error "种子 ~a：:find 在 ~a 里出现 ~d 次（要求恰好 1 次，种子可能漂了）"
               (getf seed :id) (getf seed :file) occurrences))
      (concatenate 'string
                   (subseq text 0 (search find text))
                   replace
                   (subseq text (+ (search find text) (length find)))))))

(defun audit-command (audit)
  (list "sh" "-c"
        (format nil "timeout ~d sbcl --non-interactive --load check-~a.lisp 2>&1"
                *timeout* audit)))

(defun run-audit (audit)
  "跑一个审计，返回 (VALUES 合并输出 退出码)。"
  (let ((output ""))
    (multiple-value-bind (out err code)
        (uiop:run-program (audit-command audit)
                          :directory (merge-pathnames "dev/audits/" *checkout*)
                          :output :string :ignore-error-status t)
      (declare (ignore err))
      (setf output out)
      (values output code))))

(defun audit-failed-lines (output)
  "从输出里挑出「哪条断言红了」，给报告留证据。"
  (let ((lines '()))
    (with-input-from-string (in output)
      (loop for line = (read-line in nil nil)
            while line
            when (or (search "@@@ 失败" line)
                     (search "失败数 = " line)
                     (search "@@@ 出错" line))
              do (push (string-trim '(#\Space #\Tab) line) lines)))
    (subseq (nreverse lines) 0 (min 3 (length lines)))))

(defun touch-forward (path &optional (seconds 2))
  "把 PATH 的 mtime 推到将来几秒。

为什么要这一步：ASDF 判断 fasl 是否新鲜用的是文件 mtime（秒级）。同一颗种子跑完、
下一颗种子在**同一秒内**改写源码时，旧 fasl 看起来仍然「不旧」，审计就会跑没被改过
的代码 —— 2026-11-04 全量跑出过一颗假绿（同一条种子单独跑是红的）。"
  (uiop:run-program (list "touch" "-m" "-d" (format nil "+~d seconds" seconds)
                          (namestring path))
                    :ignore-error-status t))

(defun run-seed (seed)
  "跑一颗种子，返回一个 plist 结果；无论如何都把文件还原。"
  (let* ((path (merge-pathnames (getf seed :file) *checkout*))
         (original (uiop:read-file-string path :external-format :utf-8))
         (start (get-internal-real-time))
         (output "")
         (code nil)
         (problem nil))
    (unwind-protect
         (handler-case
             (progn
               (with-open-file (out path :direction :output :if-exists :supersede
                                         :if-does-not-exist :create
                                         :external-format :utf-8)
                 (write-string (patch-text original seed) out))
               (touch-forward path)
               (multiple-value-setq (output code) (run-audit (getf seed :audit))))
           (error (condition)
             (setf problem (princ-to-string condition))))
      (with-open-file (out path :direction :output :if-exists :supersede
                                :if-does-not-exist :create
                                :external-format :utf-8)
        (write-string original out))
      (touch-forward path))
    (let* ((ms (round (* 1000 (- (get-internal-real-time) start))
                      internal-time-units-per-second))
           (status (cond (problem :error)
                         ((null code) :error)
                         ((zerop code) :green)
                         ((search "@@@" output) :red)
                         (t :error))))
      (list :id (getf seed :id) :audit (getf seed :audit) :file (getf seed :file)
            :status status :exit code :duration_ms ms
            :why (getf seed :why)
            :evidence (if (eq status :red) (audit-failed-lines output) nil)
            :problem problem
            :stderr (unless (search "@@@" output) (subseq output 0 (min 400 (length output))))))))

(defun write-result (result)
  (with-open-file (out *results-file* :direction :output :if-exists :append
                                     :if-does-not-exist :create
                                     :external-format :utf-8)
    (format out
            (concatenate
             'string
             "{\"tier\":\"mutation\",\"commit\":\"~a\",\"id\":\"~a\",\"audit\":\"~a\","
             "\"file\":\"~a\",\"status\":\"~a\",\"exit\":~a,\"duration_ms\":~a,"
             "\"why\":\"~a\",\"evidence\":\"~a\",\"problem\":\"~a\"}~%")
            (git-head) (getf result :id) (getf result :audit)
            (getf result :file) (string-downcase (symbol-name (getf result :status)))
            (or (getf result :exit) 0) (getf result :duration_ms)
            (json-escape (getf result :why))
            (json-escape (format nil "~{~a~^ | ~}" (getf result :evidence)))
            (json-escape (or (getf result :problem) "")))))

(defparameter *report-file*
  (let ((override (uiop:getenv "MUTATION_REPORT")))
    (if (and override (plusp (length override)))
        (uiop:ensure-pathname override)
        (merge-pathnames "mutation-report.md" *load-truename*)))
  "人读的报告（入库）：最近一次运行的种子、结果与抓到的断言。")

(defun local-time-string ()
  (multiple-value-bind (second minute hour day month year)
      (decode-universal-time (get-universal-time))
    (format nil "~d-~2,'0d-~2,'0d ~2,'0d:~2,'0d:~2,'0d"
            year month day hour minute second)))

(defun escape-pipes (text)
  (with-output-to-string (out)
    (loop for char across (or text "")
          do (write-char (if (char= char #\|) #\/ char) out))))

(defun write-report (results red total)
  "把最近一次运行写成 Markdown；逐条结果留在 JSONL 里（gitignore）。"
  (with-open-file (out *report-file* :direction :output :if-exists :supersede
                                      :if-does-not-exist :create
                                      :external-format :utf-8)
    (format out "# 变异自检报告（最近一次）~%~%")
    (format out "- 时间：~a~%" (local-time-string))
    (format out "- HEAD：`~a`~%" (git-head))
    (format out "- 结果：**~d/~d 变红**（~,1f%%）；没变红 ~d，跑不起来 ~d。~%"
            red total (* 100 (/ red (max 1 total)))
            (count :green results :key (lambda (result) (getf result :status)))
            (count :error results :key (lambda (result) (getf result :status))))
    (format out "~%| 种子 | 审计 | 结果 | 耗时 | 抓到的断言 | 为什么 |~%")
    (format out "| --- | --- | --- | --- | --- | --- |~%")
    (dolist (result results)
      (format out "| `~a` | `~a` | ~a | ~,1fs | ~a | ~a |~%"
              (getf result :id) (getf result :audit)
              (ecase (getf result :status)
                (:red "红")
                (:green "**没红**")
                (:error "**跑不起来**"))
              (/ (getf result :duration_ms) 1000.0)
              (escape-pipes
               (or (first (getf result :evidence))
                   (getf result :problem)
                   ""))
              (escape-pipes (getf result :why))))
    (format out "~%判定口径见 `dev/audits/mutation-check.lisp` 文件头：审计非零退出且输出里有 ~
`@@@` 行才算变红；编译/加载就挂了（没有 `@@@` 行）算跑不起来，不算证据。~%")))

(defun main ()
  (let* ((seeds (selected-seeds))
         (red 0)
         (green '())
         (errors '())
         (results '()))
    (format t "~&MUTATION: seeds=~d timeout=~ds~%" (length seeds) *timeout*)
    (finish-output)
    (ensure-directories-exist *results-file*)
    (dolist (seed seeds)
      (let ((result (run-seed seed)))
        (write-result result)
        (push result results)
        (ecase (getf result :status)
          (:red (incf red))
          (:green (push (getf result :id) green))
          (:error (push (getf result :id) errors)))
        (format t "~&MUTATION|~a|~a|~a|~a|~ams~%"
                (getf result :id) (getf result :audit)
                (string-upcase (symbol-name (getf result :status)))
                (or (getf result :exit) "-") (getf result :duration_ms))
        (finish-output)))
    (setf results (nreverse results))
    (let* ((total (length seeds))
           (rate (if (zerop total) 0.0 (/ red total))))
      (write-report results red total)
      (format t "~&MUTATION-SUMMARY: red=~d/~d (~,1f%) green=~d error=~d~%"
              red total (* 100 rate) (length green) (length errors))
      (when green
        (format t "~&  没变红（回去补断言）：~{~a~^, ~}~%" (nreverse green)))
      (when errors
        (format t "~&  跑不起来（不算变红）：~{~a~^, ~}~%" (nreverse errors)))
      (format t "~&MUTATION-RESULTS: ~a~%" (namestring *results-file*))
      (format t "~&MUTATION-REPORT: ~a~%" (namestring *report-file*))
      (finish-output)
      (uiop:quit (if (and (zerop (length errors)) (>= rate *red-target*)) 0 1)))))

(main)
