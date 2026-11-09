;;; DS1（单一存储）基线基准：同一组操作跑 cluffer buffer、tree document 与
;;; text-document（P1 新增的「document 自己拥有正文」backend）与 P3 的 text-buffer
;;; （document 存储 + buffer 元数据的实际用户路径）。
;;;
;;;   dev/bench/ds1-baseline.sh                     # 1k / 10k / 100k，两个后端
;;;   DS1_BENCH_OUT=dev/bench/ds1-baseline-p1.sexp \
;;;     dev/bench/ds1-baseline.sh "1000 10000 100000" "text-document"
;;;   DS1_BENCH_SIZE=10000 sbcl --dynamic-space-size 4096 \
;;;        --non-interactive --load dev/bench/ds1-baseline.lisp
;;;
;;; 这个脚本**只报告、不判定**（DS1 任务 §4 P0）。门槛判定在 P1/P3 用同一组场景重跑
;;; 后做，脚本本身不设上限，避免把「今天的机器」写死成契约。
;;;
;;; 场景（DS1 §5）：
;;;   load        quickload eikonal.editor/typesetting（不含读文件）
;;;   open        从磁盘读文件并填进 buffer（cluffer 路径）/ 建成 tree document
;;;   layout      首次 typeset-document（首帧排版）
;;;   scroll-end  把光标放到末行 + 取末屏视口的盒（缓存命中后的滚动查询）
;;;   insert-mid  在文件中间插入一个字符（document-insert，走命令同一条写路径）
;;;   delete-range 删除中间 50 行（一次 document-delete = 一个事务）
;;;   search      isearch 的整篇扫描（单次命中，命中在末行）
;;;   undo        撤销上面 50 行的删除（一次 document-undo）
;;;
;;; 内存/启动：VmRSS 在 open / layout / 全 GC 后各取一次，VmHWM 在结束时取峰值；
;;; startup = load + open + layout（用户打开 100k 行文件看到首帧的时间）。
;;; 内存看 rss-after-gc：VmHWM 受 GC 触发点影响（堆越大回收越晚），换堆再跑会变，
;;; P1/P3 必须用同一脚本、同一 --dynamic-space-size 比较。
;;;
;;; 已知事实（2026-11-08 实测）：100k 行的 cluffer isearch 在 SBCL 默认 1GB 动态空间里
;;; 堆耗尽；本脚本用 --dynamic-space-size 4096 跑（runner 已带）。这是基线的一部分，
;;; 不在这里吞掉。
;;;
;;; 输出：
;;;   人读的 @@@ DS1-BENCH / @@@ DS1-BENCH-MEM 行；
;;;   机器读的 sexp plist 追加到 dev/bench/ds1-baseline.sexp（每行一条）。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(defun env-int (name default)
  (let ((value (uiop:getenv name)))
    (if (and value (plusp (length value)))
        (parse-integer value)
        default)))

(defun env-string (name default)
  (let ((value (uiop:getenv name)))
    (if (and value (plusp (length value))) value default)))

(defparameter *bench-start* (get-internal-real-time)
  "bootstrap 之后、quickload 之前。startup 从这里算。")

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.typesetting" :silent t))

(defparameter *loaded* (get-internal-real-time)
  "quickload 完成。load-ms = 这段。")

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun now-ms ()
  "毫秒，整数/有理数；不要先乘 float（会丢精度，1ms 以下全变 0）。"
  (/ (* 1000 (get-internal-real-time)) internal-time-units-per-second))

(defun elapsed-ms (start)
  (/ (* 1000 (- (get-internal-real-time) start)) internal-time-units-per-second))

(defun status-mb (key)
  "从 /proc/self/status 读 KEY（\"VmRSS:\" / \"VmHWM:\"），MB；读不到给 NIL。"
  (handler-case
      (with-open-file (in #p"/proc/self/status")
        (loop for line = (read-line in nil nil)
              while line
              when (and (> (length line) (length key))
                        (string= line key :end1 (length key)))
                do (return (/ (parse-integer line
                                             :start (length key)
                                             :junk-allowed t)
                              1024.0))))
    (error () nil)))

(defun round-ms (ms)
  "把计时/内存数字收成 3 位小数，写 sexp 时可读；判定仍看原始脚本输出。"
  (and ms (coerce (/ (round (* 1000 ms)) 1000.0d0) 'double-float)))

(defun today ()
  (multiple-value-bind (second minute hour day month year)
      (get-decoded-time)
    (declare (ignore second minute hour))
    (format nil "~4,'0d-~2,'0d-~2,'0d" year month day)))

(defun measure (thunk)
  "跑 THUNK，返回 (values 毫秒 结果)。"
  (let ((start (get-internal-real-time)))
    (let ((result (funcall thunk)))
      (values (elapsed-ms start) result))))

(defun measure-average (thunk &key (min-ms 50) (max-iterations 1000))
  "重复 THUNK，直到累计 ≥ MIN-MS 或到 MAX-ITERATIONS；返回每次的平均毫秒。
小操作（滚动查询、1k 行插入）用平均，免得 1ms 的时钟粒度把结果压成 0。"
  (let ((total 0)
        (iterations 0))
    (loop while (and (< iterations max-iterations)
                     (or (zerop iterations) (< total min-ms)))
          do (multiple-value-bind (ms ignored)
                 (measure thunk)
               (declare (ignore ignored))
               (incf total ms)
               (incf iterations)))
    (/ total iterations)))

(defun measure-cycle (do-thunk undo-thunk &key (min-ms 50) (max-iterations 100))
  "交替跑 DO-THUNK / UNDO-THUNK（撤销不计入 DO 的时间），返回
\(values 平均-DO 平均-UNDO 次数\)。用于「插入一次再撤销」「删一段再撤销」。
先不计时跑一轮：第一次调用会触发泛型方法缓存/编译，算进基线会把 1k 行插成 3ms。"
  (funcall do-thunk)
  (funcall undo-thunk)
  (let ((do-total 0)
        (undo-total 0)
        (iterations 0))
    (loop while (and (< iterations max-iterations)
                     (or (zerop iterations) (< do-total min-ms)))
          do (multiple-value-bind (ms ignored)
                 (measure do-thunk)
               (declare (ignore ignored))
               (incf do-total ms))
             (multiple-value-bind (ms ignored)
                 (measure undo-thunk)
               (declare (ignore ignored))
               (incf undo-total ms))
             (incf iterations))
    (values (/ do-total iterations) (/ undo-total iterations) iterations)))

(defun report-metric (backend size metric ms)
  (format t "~&@@@ DS1-BENCH backend=~(~a~) size=~d metric=~(~a~) ms=~a~%"
          backend size metric
          (if ms (format nil "~,4f" ms) "n/a"))
  (finish-output))

(defun report-mem (backend size metric mb)
  (format t "~&@@@ DS1-BENCH-MEM backend=~(~a~) size=~d metric=~(~a~) mb=~,1f~%"
          backend size metric mb)
  (finish-output))

;;; ---------------------------------------------------------------------------
;;; 输入文件
;;; ---------------------------------------------------------------------------

(defun line-text (count)
  "每一行约 45 字节：内容是 ``line N with some words for the benchmark``。"
  (with-output-to-string (out)
    (loop for i below count
          do (format out "line ~d with some words for the benchmark~%" i))))

(defun write-fixture (count)
  "把 COUNT 行写进 _eikonal-fasl/（gitignore），返回 pathname。磁盘读入算 open 的一部分。"
  (let* ((directory (merge-pathnames "ds1-fixtures/" *fasl*))
         (path (merge-pathnames (format nil "~d-lines.txt" count) directory)))
    (ensure-directories-exist path)
    (unless (probe-file path)
      (with-open-file (out path :direction :output :if-exists :supersede
                                :external-format :utf-8)
        (write-string (line-text count) out)))
    path))

;;; ---------------------------------------------------------------------------
;;; 两个后端
;;; ---------------------------------------------------------------------------

(defun open-buffer (path)
  "cluffer 路径：make-empty-standard-buffer + fill-buffer-from-stream（files.lisp 同一条）。"
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-open-file (in path :external-format :utf-8)
      (eikonal.base:fill-buffer-from-stream
       (eikonal.text.editing:point buffer) in))
    buffer))

(defun read-file-text (path)
  (with-open-file (in path :external-format :utf-8)
    (let ((string (make-string (file-length in))))
      (subseq string 0 (read-sequence string in)))))

(defun isearch-scan (text query start)
  "GUI isearch 的扫描（与 isearch.lisp 的 ISEARCH-SEARCH-FORWARD 同算法）。"
  (or (search query text :start2 start :test #'char-equal)
      (and (plusp start) (search query text :end2 start :test #'char-equal))))

(defun text-offset-line-column (text offset)
  (let ((line 0)
        (column 0))
    (loop for index below (min offset (length text))
          for char = (char text index)
          do (if (char= char #\Newline)
                 (progn (incf line) (setf column 0))
                 (incf column)))
    (values line column)))

(defun open-document (path)
  "tree 路径：读成字符串，建行级 simple-document（text-run + line-break）。"
  (eikonal.document:make-text-document (read-file-text path)))

(defun open-text-document (path)
  "DS1 P1 路径：document 自己拥有正文（行级节点 + line-start 索引）。"
  (eikonal.base:make-text-document-from-string (read-file-text path)))

(defun open-text-buffer (path)
  "DS1 P3 路径：真正的 text-buffer（文件/scratch 现在走它）。"
  (eikonal.base:make-text-buffer-from-string (read-file-text path)))

(defun position-of (backend document line)
  (ecase backend
    (:buffer (eikonal.base:buffer-document-position document line 0))
    (:text-buffer (eikonal.base:text-document-position document line 0))
    ;; tree document：一行两个节点（text-run + line-break，最后一行没有换行也至少一个）。
    (:document (eikonal.document:make-document-position (min (* 2 line)
                                                             (1- (eikonal.document:document-node-count document)))
                                                       0))
    ;; text-document 自己知道 (行,列)；走它的行索引。
    (:text-document (eikonal.base:text-document-position document line 0))))

;;; ---------------------------------------------------------------------------
;;; 一次完整运行
;;; ---------------------------------------------------------------------------

(defun run-backend (backend size path)
  (format t "~&== DS1 baseline backend=~(~a~) size=~d ==~%" backend size)
  (let ((rss-before (status-mb "VmRSS:"))
        (load-ms (elapsed-ms *bench-start*))
        (document nil)
        (layout nil)
        (startup-ms nil)
        (metrics '()))
    (flet ((record (metric ms)
             (push (cons metric ms) metrics)
             (when ms (report-metric backend size metric ms))))
      (record "load" load-ms)
      (multiple-value-bind (ms value)
          (measure (lambda ()
                     (ecase backend
                       (:buffer (open-buffer path))
                       (:document (open-document path))
                       (:text-document (open-text-document path))
                       (:text-buffer (open-text-buffer path)))))
        (setf document value)
        (record "open" ms))
      (let ((rss-open (status-mb "VmRSS:")))
        (when rss-open
          (push (cons "rss-after-open" rss-open) metrics)
          (report-mem backend size "rss-after-open" rss-open)))
      (multiple-value-bind (ms value)
          (measure (lambda ()
                     (eikonal.typesetting:typeset-document
                      document (eikonal.typesetting:make-fixed-metrics) :width 800)))
        (setf layout value)
        (record "layout" ms))
      (let ((rss-layout (status-mb "VmRSS:")))
        (when rss-layout
          (push (cons "rss-after-layout" rss-layout) metrics)
          (report-mem backend size "rss-after-layout" rss-layout)))
      ;; 用户打开文件到首帧可用：load + open + layout（GC 不算进启动时间）。
      (setf startup-ms (/ (* 1000 (- (get-internal-real-time) *bench-start*))
                           internal-time-units-per-second))
      (record "startup" startup-ms)
      ;; 全 GC 后的常驻内存：VmHWM 受 GC 触发点影响（堆越大越晚回收），
      ;; 这里给一个「活数据」口径，P1/P3 用同一脚本同一堆比较。
      (sb-ext:gc :full t)
      (let ((rss-gc (status-mb "VmRSS:")))
        (when rss-gc
          (push (cons "rss-after-gc" rss-gc) metrics)
          (report-mem backend size "rss-after-gc" rss-gc)))
      (let ((position (position-of backend document (1- size)))
            (last-y (max 0 (- (eikonal.typesetting:layout-height layout) 100))))
        (record "scroll-end"
                (measure-average
                 (lambda ()
                   (eikonal.typesetting:layout-caret layout position)
                   (eikonal.typesetting:layout-boxes-in
                    layout last-y (eikonal.typesetting:layout-height layout))))))
      ;; 中间插入：插一次撤销一次，插入与撤销分别计时。
      (let ((position (position-of backend document (floor size 2))))
        (multiple-value-bind (insert-ms undo-ms iterations)
            (measure-cycle
             (lambda ()
               (eikonal.document:document-insert
                document position
                (list (eikonal.document:make-text-run "X"))))
             (lambda () (eikonal.document:document-undo document)))
          (record "insert-mid" insert-ms)
          (record "undo-insert" undo-ms)
          (format t "~&@@@ DS1-BENCH-SAMPLE backend=~(~a~) size=~d metric=insert-mid n=~d~%"
                  backend size iterations)))
      ;; 删除 50 行：删一次撤销一次，删除与撤销分别计时。
      (let* ((mid (floor size 2))
             (start (position-of backend document mid))
             (end (position-of backend document (+ 50 mid))))
        (multiple-value-bind (delete-ms undo-ms iterations)
            (measure-cycle
             (lambda ()
               (eikonal.document:document-delete
                document
                (eikonal.document:make-document-range start end)))
             (lambda () (eikonal.document:document-undo document)))
          (record "delete-range" delete-ms)
          (record "undo" undo-ms)
          (format t "~&@@@ DS1-BENCH-SAMPLE backend=~(~a~) size=~d metric=delete-range n=~d~%"
                  backend size iterations)))
      ;; 搜索：单次命中、命中在末行。tree document 目前没有 isearch（P2 才接）。
      (ecase backend
        (:buffer
         (let ((query (format nil "line ~d with" (1- size))))
           (multiple-value-bind (ms ignored)
               (measure (lambda ()
                          (eikonal.text.editing.search:search
                           (eikonal.text.editing:point document) query :forward)))
             (declare (ignore ignored))
             (record "search" ms))))
        ((:document :text-document)
         (push (cons "search" nil) metrics))
        ;; text-buffer 的 cursor 是 document cursor；isearch 引擎仍是 Cluffer 游标
        ;; （P3 剩余项），这里如实记 nil，不拿整篇字符串搜索冒充。
        (:text-buffer
         (push (cons "search" nil) metrics)))
      ;; 用户实际用的搜索：GUI isearch 在 buffer-text 上扫描，再换算回位置。
      ;; （EDIT.SEARCH:SEARCH 是另一套 Cluffer 引擎，只有基准/旧测试在用。）
      (let ((text (eikonal.base:buffer-text document))
            (query (format nil "line ~d with" (1- size))))
        (multiple-value-bind (ms offset)
            (measure (lambda () (isearch-scan text query 0)))
          (record "search-ui" ms)
          (when offset
            (multiple-value-bind (line column)
                (text-offset-line-column text offset)
              (declare (ignore column))
              (position-of backend document line)))))
      (let ((rss-peak (status-mb "VmHWM:")))
        (when rss-peak
          (push (cons "rss-peak" rss-peak) metrics)
          (report-mem backend size "peak" rss-peak))
        (push (cons "rss-before" rss-before) metrics)
        ;; 写机器读的记录。
        (let ((out (merge-pathnames
                    (env-string "DS1_BENCH_OUT" "dev/bench/ds1-baseline.sexp")
                    *checkout*))
              (record (list :backend backend :size size
                            :metrics (mapcar (lambda (entry)
                                               (cons (car entry) (round-ms (cdr entry))))
                                             (nreverse metrics))
                            :date (today)
                            :dynamic-space
                            (ignore-errors (sb-ext:dynamic-space-size)))))
          (ensure-directories-exist out)
          (with-open-file (stream out :direction :output :if-exists :append
                                       :if-does-not-exist :create
                                       :external-format :utf-8)
            (let ((*print-pretty* nil))
              (prin1 record stream)
              (terpri stream)))
          (format t "~&@@@ DS1-BENCH-DONE backend=~(~a~) size=~d out=~a~%"
                  backend size out))))))

(let* ((size (env-int "DS1_BENCH_SIZE" 1000))
       (backend (intern (string-upcase (env-string "DS1_BENCH_BACKEND" "buffer"))
                        :keyword))
       (path (write-fixture size)))
  (run-backend backend size path))

(finish-output)
