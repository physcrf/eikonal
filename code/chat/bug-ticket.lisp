;;; BUG-TICKET --- 自开发闭环的工单：一个症状一张票，跨回合、跨会话活着。
;;;
;;; 为什么要有它：修复环路的工具面已经齐了（repair-verify / finish / verifier），但
;;; 「哪个 bug、查到哪一步、现场是什么」只活在一轮对话的上下文里。回合结束、编辑器
;;; 卡死重启、或者换一个会话，这些就只剩 ledger 里一段散文。LEDGER 是给人读的投影，
;;; 这张票是**机器状态**：症状、现场快照、探针、父提交、证据、commits、状态。
;;;
;;; 存哪儿：`<状态目录>/bugs/<id>.sexp`（状态目录见 WORKSPACE.LISP 的
;;; CHAT-STATE-DIRECTORY）。一个目录就是清单，不另写索引 —— 抄一份列表就会有过期
;;; 的第二真相，和 CHATS/ 那边同一条约定。写盘复用 CHAT-STORE-WRITE-VALUE：同目录
;;; 临时文件 + rename，写一半崩掉不会留半截票。
;;;
;;; 状态机（闭集，见 +BUG-TICKET-STATUSES+）：
;;;
;;;   :open → :reproducing → :patching → :verified → :closed
;;;
;;; 只允许沿这条链往前走（另外允许任意状态直接 :closed：用户说算了也是收口）。不做
;;; 更细的门禁：本仓不设门禁，票的状态是给下一个会话看的路标，不是提交关卡。
;;;
;;; 和 ledger 的关系：CLOSE 时把票渲染成 `documentation/tasks/bugs/<日期>-<slug>.md`
;;; 的骨架（现场 / 验收 / 备注），模型再补假设表。两份不是重复真源：票是状态，ledger
;;; 是叙事；票里没有的东西（假设、排除过程）只写在 ledger 里。
;;;
;;; 纯层（不依赖 CLIM / harness），所以探针可以在离屏进程里直接跑。
(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; 形状与常量
;;; ---------------------------------------------------------------------------

(defparameter +bug-ticket-version+ 1
  "落盘格式版本；读的时候不认识就不读（宁可不接，也不要读错半截）。")

(defparameter +bug-ticket-directory-name+ "bugs"
  "状态目录下放票的目录名。一个目录就是清单。")

(defparameter +bug-ticket-slug-limit+ 40
  "ledger 文件名里 slug 的最大字符数；日期前缀由调用方拼。")

(defparameter +bug-ticket-statuses+ '(:open :reproducing :patching :verified :closed)
  "票的状态闭集；顺带定义了推进顺序。")

(defparameter +bug-ticket-status-label+
  '((:open . "open")
    (:reproducing . "reproducing")
    (:patching . "patching")
    (:verified . "verified")
    (:closed . "closed"))
  "状态在文本里怎么写：和 BUG LEDGER 模板的词汇一致。")

(defparameter +bug-ticket-kind-hints+
  '(:ui :layer :startup :data :perf :other)
  "症状种类：只用来给 repair-verify 挑回归探针（P0-3），现在不参与判定。")

(defstruct (bug-ticket (:constructor %make-bug-ticket))
  id
  slug
  title
  symptom
  kind
  status
  created-at
  updated-at
  ;; 现场：报症状那一刻抓的字符串（scene / editor state / records / paint-trace /
  ;; error-inbox / 最近一条 crash log）。可以为 NIL —— 抓不到不该挡住开票。
  scene
  state
  records
  paint-trace
  error-inbox
  crash-log
  ;; 验收：探针名、父提交、证据 id、commits。
  probe
  parent-rev
  evidence-id
  commits
  ;; 自由文本：假设、排除过的路、下一步。ledger 的源料。
  notes)

;;; ---------------------------------------------------------------------------
;;; 名字与路径
;;; ---------------------------------------------------------------------------

(defun bug-ticket-status-keyword (status)
  "把 STATUS（关键字/字符串/符号）规范成关键字；不认识就报错，不静默回退。"
  (let ((name (cond ((keywordp status) status)
                    ((stringp status) (intern (string-upcase status) :keyword))
                    ((symbolp status) (intern (string-upcase (symbol-name status)) :keyword))
                    (t (error "bug ticket status 必须是关键字或字符串：~s" status)))))
    (unless (member name +bug-ticket-statuses+)
      (error "未知的 bug ticket status：~s（可选 ~s）" status +bug-ticket-statuses+))
    name))

(defun bug-ticket-status-label (status)
  "状态在文本里的写法；不认识给 NIL（只在渲染/摘要里用，不校验）。"
  (cdr (assoc status +bug-ticket-status-label+)))

(defun bug-ticket-slugify (text &optional (fallback "bug"))
  "把标题压成 ledger 文件名可用的 slug：小写 ASCII、非字母数字折成 `-`。

中文标题压不出东西，就退回 FALLBACK；这里是给人看的文件名，不要求唯一（日期前缀
已经够区分）。
"
  (let* ((down (string-downcase (or text "")))
         (out (make-string-output-stream))
         (pending-dash nil))
    (flet ((flush-dash ()
             (when pending-dash
               (write-char #\- out)
               (setf pending-dash nil))))
      (loop for ch across down
            do (cond ((or (char<= #\a ch #\z) (char<= #\0 ch #\9))
                      (flush-dash)
                      (write-char ch out))
                     ((or (char= ch #\Space) (char= ch #\-) (char= ch #\_)
                          (char= ch #\.) (char= ch #\/))
                      (setf pending-dash t))))
      (let* ((raw (string-trim "-" (get-output-stream-string out)))
             (limited (if (> (length raw) +bug-ticket-slug-limit+)
                          (string-right-trim
                           "-" (subseq raw 0 +bug-ticket-slug-limit+))
                          raw)))
        (if (plusp (length limited)) limited fallback)))))

(defun bug-ticket-directory ()
  "票放在哪个目录：`<状态目录>/bugs/`（带尾斜杠）。"
  (merge-pathnames
   (make-pathname :directory (list :relative +bug-ticket-directory-name+))
   (chat-state-directory)))

(defun bug-ticket-id-p (id)
  "ID 是不是本模块产出的形状：数字/字母/短横，1..64 字符。

LOAD 用它挡住 `../` 之类的路径穿越；票是本地文件，但读之前先验形状比事后解释便宜。
"
  (and (stringp id)
       (plusp (length id))
       (<= (length id) 64)
       (every (lambda (ch)
                (or (char<= #\0 ch #\9)
                    (char<= #\a ch #\z)
                    (char<= #\A ch #\Z)
                    (char= ch #\-)))
              id)))

(defun bug-ticket-pathname (id)
  "一张票的文件路径；ID 不合格时报错（别拿外部字符串拼路径）。"
  (unless (bug-ticket-id-p id)
    (error "bug ticket id 形状不对：~s" id))
  (merge-pathnames (make-pathname :name id :type "sexp") (bug-ticket-directory)))

(defun bug-ticket-new-id (&optional (now (get-universal-time)))
  "新的票号：`YYYYMMDD-HHMMSS-<4位随机>`，按文件名排序就是按时间排序。"
  (multiple-value-bind (second minute hour date month year)
      (decode-universal-time now)
    (format nil "~4,'0d~2,'0d~2,'0d-~2,'0d~2,'0d~2,'0d-~4,'0d"
            year month date hour minute second (random 10000))))

(defun bug-ticket-id-date (ticket)
  "票号的日期部分（`YYYY-MM-DD`），ledger 文件名和标题用。"
  (let ((id (bug-ticket-id ticket)))
    (unless (and (stringp id) (>= (length id) 8))
      (return-from bug-ticket-id-date ""))
    (format nil "~a-~a-~a" (subseq id 0 4) (subseq id 4 6) (subseq id 6 8))))

;;; ---------------------------------------------------------------------------
;;; 落盘
;;; ---------------------------------------------------------------------------

(defvar *bug-ticket-store-lock* (bt:make-lock "eikonal bug tickets")
  "票的读写锁：写走 CHAT-STORE-WRITE-VALUE 自己的锁，这里只串「读-改-写」的整段。")

(defun bug-ticket-plist (ticket)
  "票 → Lisp 可读 plist（落盘格式的 `:ticket` 一栏）。"
  (list :id (bug-ticket-id ticket)
        :slug (bug-ticket-slug ticket)
        :title (bug-ticket-title ticket)
        :symptom (bug-ticket-symptom ticket)
        :kind (bug-ticket-kind ticket)
        :status (bug-ticket-status ticket)
        :created-at (bug-ticket-created-at ticket)
        :updated-at (bug-ticket-updated-at ticket)
        :scene (bug-ticket-scene ticket)
        :state (bug-ticket-state ticket)
        :records (bug-ticket-records ticket)
        :paint-trace (bug-ticket-paint-trace ticket)
        :error-inbox (bug-ticket-error-inbox ticket)
        :crash-log (bug-ticket-crash-log ticket)
        :probe (bug-ticket-probe ticket)
        :parent-rev (bug-ticket-parent-rev ticket)
        :evidence-id (bug-ticket-evidence-id ticket)
        :commits (bug-ticket-commits ticket)
        :notes (bug-ticket-notes ticket)))

(defun bug-ticket-from-plist (plist)
  "plist → 票；缺项按 NIL，状态缺省 :open。坏数据只让这一张票作废，不连坐。"
  (let ((id (getf plist :id)))
    (unless (bug-ticket-id-p id)
      (error "票的 :id 不合格：~s" id))
    (%make-bug-ticket
     :id id
     :slug (or (getf plist :slug) (bug-ticket-slugify (getf plist :title)))
     :title (getf plist :title)
     :symptom (getf plist :symptom)
     :kind (let ((kind (getf plist :kind)))
             (cond ((null kind) nil)
                   ((keywordp kind) kind)
                   (t (intern (string-upcase (string kind)) :keyword))))
     :status (bug-ticket-status-keyword (or (getf plist :status) :open))
     :created-at (getf plist :created-at)
     :updated-at (getf plist :updated-at)
     :scene (getf plist :scene)
     :state (getf plist :state)
     :records (getf plist :records)
     :paint-trace (getf plist :paint-trace)
     :error-inbox (getf plist :error-inbox)
     :crash-log (getf plist :crash-log)
     :probe (getf plist :probe)
     :parent-rev (getf plist :parent-rev)
     :evidence-id (getf plist :evidence-id)
     :commits (getf plist :commits)
     :notes (getf plist :notes))))

(defun bug-ticket-save (ticket)
  "把 TICKET 原子地写进它自己的文件；返回路径（写失败时 NIL，与聊天落盘同一套语义）。"
  (setf (bug-ticket-updated-at ticket) (get-universal-time))
  (bt:with-lock-held (*bug-ticket-store-lock*)
    (let ((path (bug-ticket-pathname (bug-ticket-id ticket))))
      (when (chat-store-write-value
             (list :version +bug-ticket-version+
                   :ticket (bug-ticket-plist ticket))
             path)
        path))))

(defun bug-ticket-read-file (path)
  "读一张票；坏文件/版本不认识给 NIL 并 warning，不冒泡。"
  (handler-case
      (with-open-file (in path :direction :input :external-format :utf-8)
        (let* ((*read-eval* nil)
               (value (read in nil nil)))
          (cond ((null value) nil)
                ((not (equal (getf value :version) +bug-ticket-version+))
                 (warn "跳过版本不认识的 bug 票 ~a" path)
                 nil)
                (t (bug-ticket-from-plist (getf value :ticket))))))
    (error (condition)
      (warn "读不了 bug 票 ~a：~a" path condition)
      nil)))

(defun bug-ticket-load (id)
  "按票号读；没有给 NIL。"
  (let ((path (bug-ticket-pathname id)))
    (when (probe-file path)
      (bug-ticket-read-file path))))

(defun bug-ticket-list (&key status)
  "现有的票，按 updated-at 从新到旧；STATUS 给了就只留那一档。

目录即清单：不另存索引。坏文件跳过（warning），不能让一张坏票挡住其他票。
"
  (let* ((dir (bug-ticket-directory))
         (files (and (uiop:directory-exists-p dir)
                     (directory (merge-pathnames "*.sexp" dir))))
         (wanted (and status (bug-ticket-status-keyword status)))
         (tickets (loop for file in files
                        for ticket = (bug-ticket-read-file file)
                        when (and ticket (or (null wanted)
                                             (eq wanted (bug-ticket-status ticket))))
                          collect ticket)))
    (sort tickets #'> :key (lambda (ticket)
                             (or (bug-ticket-updated-at ticket) 0)))))

;;; ---------------------------------------------------------------------------
;;; 开工、抓现场、推进、收口
;;; ---------------------------------------------------------------------------

(defun make-bug-ticket (&key title symptom kind)
  "开一张票（status :open）并落盘；TITLE 与 SYMPTOM 至少给一个。"
  (unless (or (and title (plusp (length (string title))))
              (and symptom (plusp (length (string symptom)))))
    (error "开票至少要有 title 或 symptom。"))
  (let* ((now (get-universal-time))
         (id (bug-ticket-new-id now))
         (ticket (%make-bug-ticket
                  :id id
                  :slug (bug-ticket-slugify (or title symptom))
                  :title (or title symptom)
                  :symptom symptom
                  :kind (and kind
                             (if (keywordp kind)
                                 kind
                                 (intern (string-upcase (string kind)) :keyword)))
                  :status :open
                  :created-at now
                  :updated-at now)))
    (bug-ticket-save ticket)
    ticket))

(defun bug-ticket-capture (ticket &key scene state records paint-trace
                                   error-inbox crash-log)
  "报症状那一刻抓到的现场写进票；只覆盖给了的字段，其余保留。

抓不到（NIL）不该抹掉上一次抓到的现场:重试抓拍很常见，第二次空手而归不该让票变瞎。
"
  (macrolet ((set-if (place value)
               `(when ,value (setf ,place ,value))))
    (set-if (bug-ticket-scene ticket) scene)
    (set-if (bug-ticket-state ticket) state)
    (set-if (bug-ticket-records ticket) records)
    (set-if (bug-ticket-paint-trace ticket) paint-trace)
    (set-if (bug-ticket-error-inbox ticket) error-inbox)
    (set-if (bug-ticket-crash-log ticket) crash-log))
  (bug-ticket-save ticket)
  ticket)

(defun bug-ticket-set-status (ticket status)
  "推进状态；只允许沿 +BUG-TICKET-STATUSES+ 往前（或任意状态直接 :closed）。"
  (let* ((new (bug-ticket-status-keyword status))
         (old (bug-ticket-status ticket))
         (old-index (position old +bug-ticket-statuses+))
         (new-index (position new +bug-ticket-statuses+)))
    (unless (or (eq new :closed)
                (> new-index old-index))
      (error "bug 票状态只能往前：~a → ~a" old new))
    (setf (bug-ticket-status ticket) new)
    (bug-ticket-save ticket)
    ticket))

(defun bug-ticket-note (ticket text)
  "往票的 notes 追加一段（换行分隔），落盘。"
  (when (and text (plusp (length text)))
    (setf (bug-ticket-notes ticket)
          (if (bug-ticket-notes ticket)
              (format nil "~a~%~a" (bug-ticket-notes ticket) text)
              text)))
  (bug-ticket-save ticket)
  ticket)

(defun bug-ticket-one-line (ticket)
  "上下文里一行摘要：票号、状态、标题、探针。"
  (format nil "~a [~a] ~a~@[  probe=~a~]"
          (bug-ticket-id ticket)
          (or (bug-ticket-status-label (bug-ticket-status ticket))
              (string-downcase (string (bug-ticket-status ticket))))
          (or (bug-ticket-title ticket) "")
          (bug-ticket-probe ticket)))

;;; ---------------------------------------------------------------------------
;;; 渲染成 ledger（给人读的投影）
;;; ---------------------------------------------------------------------------

(defun %bug-ticket-render-section (title text)
  "TEXT 非空时渲染一节；空节不写，免得 ledger 里全是空标题。"
  (when (and text (plusp (length text)))
    (format nil "~%## ~a~%~%~a~%" title text)))

(defun bug-ticket-render-markdown (ticket)
  "把票渲染成 BUG LEDGER 的骨架（状态/用户报告/现场/验收/备注）。

假设表、排除过程这些叙事不在票里：模型收口时往 `## 假设` 下面补。
"
  (with-output-to-string (out)
    (format out "# ~@[~a ~]~a~%~%"
            (bug-ticket-id-date ticket)
            (or (bug-ticket-title ticket)
                (bug-ticket-symptom ticket)
                "未命名 bug"))
    (format out "- 状态：~a（ticket `~a`）~%"
            (or (bug-ticket-status-label (bug-ticket-status ticket))
                (string-downcase (string (bug-ticket-status ticket))))
            (bug-ticket-id ticket))
    (format out "- 用户报告：~a~%" (or (bug-ticket-symptom ticket) "（未记录）"))
    (when (bug-ticket-kind ticket)
      (format out "- 种类：~a~%" (string-downcase (string (bug-ticket-kind ticket)))))
    (write-string
     (or (%bug-ticket-render-section "现场" (bug-ticket-scene ticket)) "")
     out)
    (write-string
     (or (%bug-ticket-render-section "现场：editor state" (bug-ticket-state ticket)) "")
     out)
    (write-string
     (or (%bug-ticket-render-section "现场：records" (bug-ticket-records ticket)) "")
     out)
    (write-string
     (or (%bug-ticket-render-section "现场：paint-trace" (bug-ticket-paint-trace ticket)) "")
     out)
    (write-string
     (or (%bug-ticket-render-section "现场：error-inbox" (bug-ticket-error-inbox ticket)) "")
     out)
    (write-string
     (or (%bug-ticket-render-section "现场：crash log" (bug-ticket-crash-log ticket)) "")
     out)
    (fresh-line out)
    (write-string "## 假设" out)
    (terpri out)
    (terpri out)
    (write-string "| # | 假设 | 验证 | 结果 | 下一步 |" out)
    (terpri out)
    (write-string "| - | --- | --- | --- | --- |" out)
    (terpri out)
    (write-string "| 1 |  |  |  |  |" out)
    (terpri out)
    (write-string "## 验收" out)
    (terpri out)
    (terpri out)
    (format out "- probe：~a~%" (or (bug-ticket-probe ticket) "（未登记）"))
    (format out "- 父提交：~a~%" (or (bug-ticket-parent-rev ticket) "（未登记）"))
    (format out "- 证据：~a~%" (or (bug-ticket-evidence-id ticket) "（未登记）"))
    (format out "- commits：~a~%"
            (if (bug-ticket-commits ticket)
                (format nil "~{~a~^, ~}" (bug-ticket-commits ticket))
                "（未提交）"))
    (write-string
     (or (%bug-ticket-render-section "备注" (bug-ticket-notes ticket)) "")
     out)))

(defun bug-ticket-write-ledger (ticket directory)
  "把票写成 `DOCUMENTATION/TASKS/BUGS/<日期>-<slug>.md`；返回路径。

DIRECTORY 由调用方给（工具层用 PROJECT-ROOT 拼），纯层不猜仓库根。
已有同名文件时不覆盖：追加 `-2`、`-3` 后缀 —— ledger 里可能有上一张票的现场。
"
  (ensure-directories-exist (merge-pathnames "placeholder" directory))
  (let* ((stem (format nil "~a-~a" (bug-ticket-id-date ticket)
                       (or (bug-ticket-slug ticket) "bug")))
         (path (loop for index from 0
                     for candidate = (merge-pathnames
                                      (format nil "~a~@[-~d~].md" stem
                                              (and (plusp index) (1+ index)))
                                      directory)
                     unless (probe-file candidate)
                       return candidate)))
    (with-open-file (out path :direction :output :if-exists :error
                              :if-does-not-exist :create
                              :external-format :utf-8)
      (write-string (bug-ticket-render-markdown ticket) out))
    path))

(defun bug-ticket-close (ticket &key ledger-directory commit)
  "收口：状态置 :closed、可选的 commit 记进票、可选地把 ledger 写出来。

返回 `(values ticket ledger-path)`。写 ledger 失败不改变票已收口的事实，但会冒泡 ——
收口本来就该看得见失败（这和聊天落盘的 fail-soft 口径不同：那是运行路径，这是收尾）。
"
  (setf (bug-ticket-status ticket) :closed)
  (when (and commit (plusp (length commit)))
    (pushnew commit (bug-ticket-commits ticket) :test #'string=))
  (bug-ticket-save ticket)
  (values ticket (and ledger-directory
                      (bug-ticket-write-ledger ticket ledger-directory))))
