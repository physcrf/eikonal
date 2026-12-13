;;; check-repair-close.lisp --- BL1.4: `repair-verify close:true` 一次收口。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --disable-debugger \
;;;     --load dev/probes/check-repair-close.lisp
;;;
;;; 收口以前靠自觉：repair-verify PASS 只回一句 NEXT「去写 ledger 并 commit」，
;;; commit 与证据是两条独立的路，模型可以只走一条。这一片把「证据门 ACCEPTED →
;;; 票 :closed + 探针登记 + commit 记录 + ledger 落盘」合成一次调用。
;;;
;;; 这个探针验证的是**工具本身**，不是某个用户 bug：
;;;   - 票的选取：给了票号就用它；否则唯一一张未收口的票；一张没有就是一句人话，
;;;     不报错、也不现开一张；两张以上不猜，要求传票号；
;;;   - 证据门没过就**不关票**（CLOSE: not closed），票还是 :open；
;;;   - 过了就 :closed、:probe 记上探针、commits 里记上 commit、ledger 写进
;;;     documentation/tasks/bugs/；
;;;   - `%repair-finish-text` 的 NEXT 改成「写 ledger 并 commit，或 close:true 一次
;;;     收口」，close 时不再让人手写 ledger。
;;;
;;; 状态目录指到临时目录（票走 CHAT-STATE-DIRECTORY），ledger 仍写进 checkout 的
;;; 真目录 —— 探针收尾会把那一份删掉，不在 documentation/tasks/bugs/ 留垃圾。
;;;
;;; 手动探针，不进 `make test`。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defparameter *ledger-directory*
  (merge-pathnames "documentation/tasks/bugs/"
                   (merge-pathnames "../../"
                                    (uiop:pathname-directory-pathname *load-truename*))))

;; 票的状态目录指到临时目录；CHAT-STATE-DIRECTORY 每次现读环境变量。
(setf (uiop:getenv "EIKONAL_STATE_DIR")
      (namestring
       (uiop:ensure-directory-pathname
        (format nil "/tmp/eikonal-repair-close-~d-~d/"
                (get-universal-time) (random 100000)))))

(defun close-args (ticket-id &key commit)
  "构造 `%repair-close-text' 吃的 JSON 参数形状（字符串键，缺省是空串）。"
  (list "bug" (or ticket-id "")
        "commit" (or commit "")))

;; ledger 写进 checkout 的真目录（收口就是这么做的），所以收尾按「跑之前的文件集」
;; 做差集删掉本次新增的那些：中途崩了也不该在 documentation/tasks/bugs/ 里留账本。
(defun ledger-files ()
  (and (uiop:directory-exists-p *ledger-directory*)
       (directory (merge-pathnames "*.md" *ledger-directory*))))

(defparameter *pre-existing-ledgers* (ledger-files))

(let ()
  (unwind-protect
       (progn
         ;;; --- 1. 没有 open 票：一句话，不报错、不开票 -----------------------
         (let ((text (eikonal.chat.harness::%repair-close-text
                      (close-args nil) "check-repair-close.lisp" t)))
           (check "没有 open 票时只回一句话"
                  (search "没有 open 票，未写 ledger" text)
                  (format nil "~s" text))
           (check "没有 open 票时不现开一张"
                  (null (eikonal.chat:bug-ticket-list))))

         ;;; --- 2. 两张未收口的票：不猜，要求传票号 --------------------------
         (let ((a (eikonal.chat:make-bug-ticket :title "第一张" :symptom "甲"))
               (b (eikonal.chat:make-bug-ticket :title "第二张" :symptom "乙")))
           (declare (ignore b))
           (let ((text (eikonal.chat.harness::%repair-close-text
                        (close-args nil) "check-repair-close.lisp" t)))
             (check "两张 open 票时不猜"
                    (and (search "不知道该收哪一张" text)
                         (search (eikonal.chat:bug-ticket-id a) text))
                    (format nil "~s" text)))
           (check "不猜的时候票还是 :open"
                  (eq :open (eikonal.chat:bug-ticket-status
                             (eikonal.chat:bug-ticket-load
                              (eikonal.chat:bug-ticket-id a)))))

           ;;; --- 3. 证据门没过：不关票 ------------------------------------
           (eikonal.chat:bug-ticket-set-status b :closed)
           (let ((text (eikonal.chat.harness::%repair-close-text
                        (close-args nil) "check-repair-close.lisp" nil)))
             (check "证据门没过就不关票"
                    (search "CLOSE: not closed" text)
                    (format nil "~s" text)))
           (check "没过门时票还是 :open"
                  (eq :open (eikonal.chat:bug-ticket-status
                             (eikonal.chat:bug-ticket-load
                              (eikonal.chat:bug-ticket-id a)))))

           ;;; --- 4. 唯一一张 open 票 + ACCEPTED：一次收口 ------------------
           (let* ((text (eikonal.chat.harness::%repair-close-text
                         (close-args nil :commit "deadbee")
                         "check-repair-close.lisp" t))
                  (ticket (eikonal.chat:bug-ticket-load
                           (eikonal.chat:bug-ticket-id a))))
             (check "收口文本里有票号与 ledger 路径"
                    (and (search "CLOSE: ticket" text)
                         (search "ledger: " text)
                         (search "documentation/tasks/bugs/" text))
                    (format nil "~s" text))
             (check "票变成 :closed"
                    (eq :closed (eikonal.chat:bug-ticket-status ticket)))
             (check "票记上了探针（:probe）"
                    (string= "check-repair-close.lisp"
                             (or (eikonal.chat:bug-ticket-probe ticket) "")))
             (check "票的 commits 里有那个 commit"
                    (member "deadbee" (eikonal.chat:bug-ticket-commits ticket)
                            :test #'string=))
             (let* ((date (multiple-value-bind (s m h day month year)
                              (decode-universal-time
                               (or (eikonal.chat:bug-ticket-updated-at ticket)
                                   (get-universal-time)))
                            (declare (ignore s m h))
                            (format nil "~4,'0d-~2,'0d-~2,'0d"
                                    year month day)))
                    (paths (and (uiop:directory-exists-p *ledger-directory*)
                                (directory
                                 (merge-pathnames
                                  (format nil "~a-*.md" date)
                                  *ledger-directory*))))
                    (ledgers (sort (copy-list paths) #'>
                                   :key (lambda (path) (or (file-write-date path) 0))))
                    (latest (first ledgers))
                    (body (and latest (uiop:read-file-string latest))))
               (check "ledger 写进了 documentation/tasks/bugs/"
                      (and latest
                           (search (eikonal.chat:bug-ticket-slug ticket)
                                   (namestring latest)))
                      (format nil "~a" (and latest (file-namestring latest))))
               (check "ledger 里记着票号与 commit"
                      (and body
                           (search (eikonal.chat:bug-ticket-id ticket) body)
                           (search "deadbee" body)))))

         ;;; --- 5. 收过口的票再收一次：不报错，但不重复写 ledger ----------
         (let ((text (eikonal.chat.harness::%repair-close-text
                      (close-args nil) "check-repair-close.lisp" t)))
           (check "没有 open 票时第二次收口仍只回一句话"
                  (search "没有 open 票" text)
                  (format nil "~s" text)))))

    ;; 收尾：删掉本次新增的 ledger（票在临时状态目录里，随进程作废）。
    (dolist (ledger (set-difference (ledger-files) *pre-existing-ledgers*
                                    :test #'equalp))
      (ignore-errors (delete-file ledger)))))

(format t "~&@@@ 检查：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(sb-ext:quit :unix-status (if (zerop *failures*) 0 1))
