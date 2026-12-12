;;; check-completion-focus.lisp --- FM1.4：补全会话的选中项是 list cursor。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-completion-focus.lisp
;;;
;;; 不跑 GUI 补全：只验 completion-session 的 items/index 已收进
;;; eikonal.focus:list-cursor，派生访问器、空表 -1、重建/移动语义。

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(let* ((session (eikonal.base:make-completion-session
                 :items '("alpha" "beta" "gamma")
                 :index 1)))
  (check "构造后 index 是 1" (= 1 (eikonal.base:completion-session-index session)))
  (let* ((cursor (eikonal.base::completion-session-cursor session))
         (location (eikonal.focus:cursor-location cursor)))
    (check "cursor 位置是 1"
           (= 1 (eikonal.focus:location-position location)))
    (check "派生 navigable 有 3 行"
           (= 3 (length (eikonal.focus:list-navigable-rows
                         (eikonal.focus:location-navigable location)))))
    (check "第一行 label 是 alpha"
           (string= "alpha"
                    (eikonal.focus:list-row-label
                     (eikonal.focus:navigable-item-at
                      (eikonal.focus:location-navigable location) 0)))))
  (setf (eikonal.base:completion-session-index session) 2)
  (check "setf index 2 后派生值仍是 2"
         (= 2 (eikonal.base:completion-session-index session)))
  ;; 换候选：重建 navigable，默认 0；调用方随后 setf -1。
  (setf (eikonal.base:completion-session-items session) '("one" "two"))
  (check "换候选后默认选中 0"
         (= 0 (eikonal.base:completion-session-index session)))
  (setf (eikonal.base:completion-session-index session) -1)
  (check "setf -1 表示没有选中"
         (= -1 (eikonal.base:completion-session-index session)))
  ;; 空候选：显式 -1，cursor 仍在（detached position）。
  (setf (eikonal.base:completion-session-items session) '())
  (check "空候选时 index 是 -1"
         (= -1 (eikonal.base:completion-session-index session)))
  (let* ((cursor (eikonal.base::completion-session-cursor session))
         (location (eikonal.focus:cursor-location cursor)))
    (check "空候选时 cursor position 是 -1"
           (= -1 (eikonal.focus:location-position location)))
    (setf (eikonal.base:completion-session-items session) '("a" "b" "c"))
    (setf (eikonal.base:completion-session-index session) 0)
    (eikonal.focus:cursor-move
     cursor
     (eikonal.focus:make-move-operation :unit :item :direction :prev))
    (check "从 0 往上一项 wrap 到 2"
           (= 2 (eikonal.base:completion-session-index session)))
    (eikonal.focus:cursor-move
     cursor
     (eikonal.focus:make-move-operation :unit :item :direction :next))
    (check "从 2 往下一项 wrap 回 0"
           (= 0 (eikonal.base:completion-session-index session)))))

(let ((session (eikonal.base:make-completion-session :pending t)))
  (check "pending 会话有 async-session"
         (typep (eikonal.base:completion-session-async session)
                'eikonal.focus:async-session))
  (check "pending 派生自 async-session"
         (eikonal.base:completion-session-pending session))
  (check "token 是 async generation"
         (= 1 (eikonal.base:completion-session-token session)))
  (let ((async (eikonal.base:completion-session-async session)))
    (eikonal.focus:async-session-settle async '("x"))
    (check "settle 后 pending 变 NIL"
           (null (eikonal.base:completion-session-pending session)))
    (check "settle 后 token/generation 不变"
           (= 1 (eikonal.base:completion-session-token session)))))

(format t "~&@@@ COMPLETION-FOCUS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ COMPLETION-FOCUS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ COMPLETION-FOCUS-FAILED~%") (uiop:quit 1)))
