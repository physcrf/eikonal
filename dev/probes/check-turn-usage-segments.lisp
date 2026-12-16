;;; check-turn-usage-segments.lisp --- budget continuation is included in the turn's metrics.
;;;
;;;   sbcl --non-interactive --disable-debugger --load dev/probes/check-turn-usage-segments.lisp
;;;
;;; A budget-exhausted turn is followed by automatic continuation segments.  The
;;; status line must add the steps and the four provider buckets over all segments,
;;; and a final budget stop must leave a reportable note rather than a silent normal
;;; answer.  No model, no network.
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun text-block (text)
  (list :type :text :text text))

(defun append-turn (session turn usage reason)
  (eikonal.harness.native.session:session-append
   session :turn/start (list :turn turn))
  (eikonal.harness.native.session:session-append
   session :step/start (list :turn turn :step 1))
  (eikonal.harness.native.session:session-append
   session :assistant/message
   (list :turn turn :step 1 :usage usage
         :message (eikonal.harness.native.llm:create-assistant-message
                   (vector (text-block "ok")) "probe" "probe"))
   :surface-op :append)
  (eikonal.harness.native.session:session-append
   session :step/end (list :turn turn :step 1))
  (eikonal.harness.native.session:session-append
   session :turn/end (list :turn turn :reason reason)))

(let* ((harness-session (eikonal.harness.native.session:session-create "usage-segments"))
       (chat-session (eikonal.chat:make-chat-session)))
  (append-turn harness-session 1
               (list :input-tokens 10 :output-tokens 5 :total-tokens 15
                     :cache-read-tokens 0 :cache-write-tokens 0)
               (list :kind :budget :budget :max-steps :limit 40))
  (append-turn harness-session 2
               (list :input-tokens 20 :output-tokens 7 :total-tokens 28
                     :cache-read-tokens 1 :cache-write-tokens 0)
               (list :kind :completed))
  (eikonal.chat.harness::note-turn-usage chat-session harness-session 0)
  (let ((usage (eikonal.chat:chat-session-turn-usage chat-session)))
    (check "两段输入相加" (= 30 (getf usage :uncached-input-tokens))
           (format nil "usage=~s" usage))
    (check "两段输出相加" (= 12 (getf usage :output-tokens)))
    (check "两段 cache-read 相加" (= 1 (getf usage :cache-read-tokens)))
    (check "两段合计相加" (= 43 (getf usage :total-tokens)))
    (check "步数按两段相加" (= 2 (eikonal.chat:chat-session-turn-steps chat-session))))
  (let ((note (eikonal.chat.harness::budget-stop-note
               (list :kind :budget :budget :max-steps :limit 40))))
    (check "预算停手说明点名 max-steps" (and (search "max-steps" note) t))
    (check "预算停手说明给出续跑路径" (and (search "继续" note) t))))

(format t "~&@@@ TURN-USAGE-SEGMENTS checks=~d failures=~d~%" *checks* *failures*)
(uiop:quit (if (zerop *failures*) 0 1))
