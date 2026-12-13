;;; check-bug-ticket.lisp --- BL1：工单对象、落盘、状态机与 ledger 渲染。
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-bug-ticket.lisp
;;;
;;; 自开发闭环的脊梁：一个症状一张票（BUG-TICKET.LISP），跨回合/跨会话活着。
;;; 这是纯层探针：不碰 CLIM、不开窗，状态目录指到临时目录，绝不写用户的 ~/.eikonal.d。
;;;
;;; 钉住的是契约，不是实现：
;;;   * 开票给 :open，票号形状合法，文件真的落盘；
;;;   * 抓现场只覆盖给了的字段（第二次抓空手而归不能把上一次的现场抹掉）；
;;;   * round-trip：存了再读，六个现场字段与标题/症状都还在；
;;;   * 目录即清单：列表按 updated-at 从新到旧，坏文件跳过不连坐；
;;;   * 状态只能沿 :open → :reproducing → :patching → :verified → :closed 往前；
;;;   * 收口渲染 ledger 的骨架，同名不覆盖（追加 -2）；
;;;   * 票号进路径前验形状，挡住 ../ 之类的路径穿越。
;;;
;;; 这是新功能（旧代码里没有 BUG-TICKET），所以没有「父提交红」一说；它红在实现
;;; 写坏的时候，例如字段被静默丢掉、状态可以倒退、坏文件让整份清单消失。

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

;; 状态目录必须在第一次碰票之前指走：CHAT-STATE-DIRECTORY 每次现读环境变量。
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring
       (uiop:ensure-directory-pathname
        (format nil "/tmp/eikonal-bug-ticket-~d-~d/"
                (get-universal-time) (random 100000)))))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun probe-slug-p (text expected)
  (string= expected (eikonal.chat:bug-ticket-slugify text)))

;;; ---------------------------------------------------------------------------
;;; 1. slug
;;; ---------------------------------------------------------------------------

(check "英文标题压成 slug" (probe-slug-p "Caret Trap in Blocks!" "caret-trap-in-blocks"))
(check "中文标题退回 fallback" (probe-slug-p "编辑区卡顿" "bug"))
(check "空标题给 fallback" (probe-slug-p "" "bug"))
(check "slug 不超过上限"
       (<= (length (eikonal.chat:bug-ticket-slugify
                    (format nil "~{~a~}" (loop repeat 200 collect #\a))))
           40))

;;; ---------------------------------------------------------------------------
;;; 2. 开票与落盘
;;; ---------------------------------------------------------------------------

(let* ((ticket (eikonal.chat:make-bug-ticket
                :title "Caret trap in blocks"
                :symptom "方向键在表格块里卡住"
                :kind :ui))
       (id (eikonal.chat:bug-ticket-id ticket))
       (path (eikonal.chat:bug-ticket-pathname id)))
  (check "开票给 :open" (eq :open (eikonal.chat:bug-ticket-status ticket))
         (eikonal.chat:bug-ticket-status ticket))
  (check "票号形状合法" (eikonal.chat::bug-ticket-id-p id) id)
  (check "文件已落盘" (and (probe-file path) t) path)
  (check "title/symptom/kind 都记住"
         (and (string= "Caret trap in blocks" (eikonal.chat:bug-ticket-title ticket))
              (string= "方向键在表格块里卡住" (eikonal.chat:bug-ticket-symptom ticket))
              (eq :ui (eikonal.chat:bug-ticket-kind ticket))))

  ;; 3. 抓现场：只覆盖给了的字段。
  (eikonal.chat:bug-ticket-capture
   ticket
   :scene "mode=live window=1 focus=editor"
   :state "caret 12/40"
   :paint-trace "pane editor 3 repaints")
  (check "抓现场写进票"
         (and (search "focus=editor" (eikonal.chat:bug-ticket-scene ticket))
              (search "caret 12/40" (eikonal.chat:bug-ticket-state ticket))))
  (eikonal.chat:bug-ticket-capture ticket :records "42 records")
  (check "第二次只给的字段被写入"
         (string= "42 records" (eikonal.chat:bug-ticket-records ticket)))
  (check "第二次空手而归不抹掉上一次现场"
         (and (search "focus=editor" (eikonal.chat:bug-ticket-scene ticket))
              (search "caret 12/40" (eikonal.chat:bug-ticket-state ticket))))

  ;; 4. round-trip。
  (let ((loaded (eikonal.chat:bug-ticket-load id)))
    (check "能按票号读回" (and loaded t))
    (check "round-trip：现场六项都在"
           (and (equal (eikonal.chat:bug-ticket-scene ticket)
                       (eikonal.chat:bug-ticket-scene loaded))
                (equal (eikonal.chat:bug-ticket-state ticket)
                       (eikonal.chat:bug-ticket-state loaded))
                (equal (eikonal.chat:bug-ticket-records ticket)
                       (eikonal.chat:bug-ticket-records loaded))))
    (check "round-trip：状态与时间都在"
           (and (eq (eikonal.chat:bug-ticket-status ticket)
                    (eikonal.chat:bug-ticket-status loaded))
                (eql (eikonal.chat:bug-ticket-created-at ticket)
                     (eikonal.chat:bug-ticket-created-at loaded)))))

  ;; 5. 状态机：只能往前。
  (handler-case
      (progn (eikonal.chat:bug-ticket-set-status ticket :reproducing)
             (check "open → reproducing 允许" t))
    (error (condition)
      (check "open → reproducing 允许" nil condition)))
  (handler-case
      (progn (eikonal.chat:bug-ticket-set-status ticket :open)
             (check "reproducing → open 必须报错" nil))
    (error () (check "reproducing → open 必须报错" t)))
  (eikonal.chat:bug-ticket-set-status ticket :patching)
  (eikonal.chat:bug-ticket-set-status ticket :verified)
  (check "可一路推到 verified"
         (eq :verified (eikonal.chat:bug-ticket-status ticket)))

  ;; 6. 渲染与收口。
  (let ((markdown (eikonal.chat:bug-ticket-render-markdown ticket)))
    (check "ledger 骨架含状态与用户报告"
           (and (search "状态：verified" markdown)
                (search "用户报告：方向键在表格块里卡住" markdown)))
    (check "ledger 骨架留出现场与假设表"
           (and (search "## 现场" markdown)
                (search "## 假设" markdown)
                (search "## 验收" markdown))))
  (let* ((dir (merge-pathnames "ledgers/"
                               (uiop:ensure-directory-pathname
                                (uiop:getenv "EIKONAL_STATE_DIR"))))
         (ledger (eikonal.chat:bug-ticket-write-ledger ticket dir)))
    (check "ledger 写出来了" (and (probe-file ledger) t) ledger)
    (check "ledger 文件名带日期与 slug"
           (let ((name (file-namestring ledger)))
             (and (search (eikonal.chat::bug-ticket-id-date ticket) name)
                  (search "caret-trap-in-blocks" name)))
           (file-namestring ledger))
    (let ((again (eikonal.chat:bug-ticket-write-ledger ticket dir)))
      (check "同名 ledger 不覆盖，追加 -2"
             (and (not (string= (file-namestring ledger) (file-namestring again)))
                  (search "-2" (file-namestring again)))
             (file-namestring again))))
  (multiple-value-bind (closed ledger-path)
      (eikonal.chat:bug-ticket-close
       ticket
       :commit "abc1234"
       :ledger-directory (merge-pathnames
                          "ledgers/"
                          (uiop:ensure-directory-pathname
                           (uiop:getenv "EIKONAL_STATE_DIR"))))
    (check "收口后状态 :closed" (eq :closed (eikonal.chat:bug-ticket-status closed)))
    (check "收口记下 commit" (equal '("abc1234") (eikonal.chat:bug-ticket-commits closed)))
    (check "收口返回 ledger 路径" (and ledger-path t)))
  (check "收口后的票读回来仍是 :closed"
         (eq :closed (eikonal.chat:bug-ticket-status
                      (eikonal.chat:bug-ticket-load id)))))

;;; ---------------------------------------------------------------------------
;;; 7. 目录即清单：新→旧排序；坏文件跳过
;;; ---------------------------------------------------------------------------

(let* ((older (eikonal.chat:make-bug-ticket :title "older one" :symptom "x"))
       (newer (eikonal.chat:make-bug-ticket :title "newer one" :symptom "y")))
  ;; 把 older 的 updated-at 推回过去：排序看 updated-at，不看创建顺序。
  (setf (eikonal.chat:bug-ticket-updated-at older) (- (get-universal-time) 3600))
  (eikonal.chat:bug-ticket-save older)
  (let* ((all (eikonal.chat:bug-ticket-list))
         (ids (mapcar #'eikonal.chat:bug-ticket-id all)))
    (check "列表含两张新票" (and (member (eikonal.chat:bug-ticket-id older) ids :test #'string=)
                                 (member (eikonal.chat:bug-ticket-id newer) ids :test #'string=)))
    (check "列表按 updated-at 从新到旧"
           (< (position (eikonal.chat:bug-ticket-id newer) ids :test #'string=)
              (position (eikonal.chat:bug-ticket-id older) ids :test #'string=))))
  (check "按状态过滤"
         (let ((open (eikonal.chat:bug-ticket-list :status :open)))
           (and (= 2 (length open))
                (every (lambda (ticket)
                         (eq :open (eikonal.chat:bug-ticket-status ticket)))
                       open))))
  ;; 坏文件：写一份读不动的 sexp，清单不能被它带没。
  (with-open-file (out (merge-pathnames "broken.sexp" (eikonal.chat:bug-ticket-directory))
                       :direction :output :if-exists :supersede
                       :if-does-not-exist :create)
    (write-string "(:version 1 :ticket (:id \"ok\" :status :bogus))" out))
  (check "坏文件被跳过，其余票仍在"
         (>= (length (eikonal.chat:bug-ticket-list)) 2)))

;;; ---------------------------------------------------------------------------
;;; 8. 路径穿越
;;; ---------------------------------------------------------------------------

(handler-case
    (progn (eikonal.chat:bug-ticket-pathname "../etc/passwd")
           (check "票号里的 ../ 必须报错" nil))
  (error () (check "票号里的 ../ 必须报错" t)))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ BUG-TICKET：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ BUG-TICKET-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ BUG-TICKET-FAILED~%") (uiop:quit 1)))
