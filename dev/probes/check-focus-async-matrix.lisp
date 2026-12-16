;;; check-focus-async-matrix.lisp --- DF1.3a: async generation / stale-result matrix.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-focus-async-matrix.lisp
;;;
;;; 纯层探针。验证统一 ASYNC-SESSION 的 pending/timeout/cancel/generation：
;;; 退出源先到者改 state，后到者看到非 pending 就丢弃；旧 generation 的异步回调
;;; 不得写 result。再验证 completion-session 的 token 派生自同一个 generation。
;;; 各真实表面的关闭源映射见 documentation/focus-model.md §5.8。

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t)
  (ql:quickload "eikonal.base" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defun fresh-session ()
  (make-instance 'eikonal.focus:async-session))

;;; 1. generation 丢弃旧回调；cancel/timeout/settle 后不再写结果。
(let* ((session (fresh-session))
       (gen1 (eikonal.focus:async-session-begin session :timeout-seconds 10 :now 0)))
  (check "begin 后 pending" (eikonal.focus:async-session-pending-p session))
  (check "旧 generation 回调被丢弃"
         (eq :stale (eikonal.focus:async-session-accept-result
                     session (1- gen1) :late :now 1)))
  (check "丢弃旧回调不改 state/result"
         (and (eikonal.focus:async-session-pending-p session)
              (null (eikonal.focus:async-session-result session))))
  (check "cancel 先到：后续结果 stale"
         (and (eq :cancelled (eikonal.focus:async-session-cancel session))
              (eq :stale (eikonal.focus:async-session-accept-result
                          session gen1 :late :now 1))))
  (check "cancel 后 timeout 不覆盖"
         (and (eq :cancelled (eikonal.focus:async-session-timeout session))
              (eq :cancelled (eikonal.focus:async-session-state session)))))

(let* ((session (fresh-session))
       (gen (eikonal.focus:async-session-begin session :timeout-seconds 10 :now 0)))
  (check "超时先到：accept 返回 timed-out"
         (and (eikonal.focus:async-session-timeout-p session :now 11)
              (eq :timed-out (eikonal.focus:async-session-accept-result
                              session gen :late :now 11))
              (null (eikonal.focus:async-session-result session))))
  (check "超时后不接受的再次 settle/timeout"
         (and (eq :timed-out (eikonal.focus:async-session-settle session :late))
              (eq :timed-out (eikonal.focus:async-session-cancel session)))))

(let* ((session (fresh-session))
       (gen (eikonal.focus:async-session-begin session :timeout-seconds 10 :now 0)))
  (check "settle 后结果只写一次"
         (and (eikonal.focus:async-session-settle session :first)
              (eq :first (eikonal.focus:async-session-result session))
              (eq :done (eikonal.focus:async-session-settle session :second))
              (eq :first (eikonal.focus:async-session-result session))))
  (check "settle 后旧 generation 仍被丢弃"
         (eq :stale (eikonal.focus:async-session-accept-result
                     session gen :late :now 1))))

;;; 2. 重新 begin 递增 generation；前一轮回调不写新请求。
(let* ((session (fresh-session))
       (old (eikonal.focus:async-session-begin session :timeout-seconds 10 :now 0))
       (new (eikonal.focus:async-session-begin session :timeout-seconds 10 :now 0)))
  (check "begin 递增 generation" (= (1+ old) new))
  (check "旧一轮结果 stale，且新一轮仍 pending"
         (and (eq :stale (eikonal.focus:async-session-accept-result
                          session old :old :now 1))
              (eikonal.focus:async-session-pending-p session)))
  (check "新一轮结果被接受"
         (and (eq :accepted (eikonal.focus:async-session-accept-result
                             session new :new :now 1))
              (eq :new (eikonal.focus:async-session-result session)))))

;;; 3. completion token 是 async-session generation 的派生值。
(let* ((session (eikonal.base:make-completion-session :pending t))
       (async (eikonal.base:completion-session-async session))
       (old-token (eikonal.base:completion-session-token session)))
  (check "completion pending 建出 async-session"
         (and async (eikonal.base:completion-session-pending session)))
  (check "completion token = async generation"
         (= old-token (eikonal.focus:async-session-generation async)))
  (let ((new-token (eikonal.focus:async-session-begin async)))
    (check "completion 新一轮 token 前进"
           (> new-token old-token))
    (check "旧 completion token 回调 stale"
           (eq :stale (eikonal.focus:async-session-accept-result
                       async old-token '("old") :now 1)))
    (check "新 token 回调 accepted 后 pending 清零"
           (and (eq :accepted (eikonal.focus:async-session-accept-result
                               async new-token '("new") :now 1))
                (null (eikonal.base:completion-session-pending session))))))

(format t "~&@@@ 异步会话矩阵探针：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ FOCUS-ASYNC-MATRIX-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ FOCUS-ASYNC-MATRIX-FAILED~%") (uiop:quit 1)))
