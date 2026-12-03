;;; B8 探针：当前页正文的不可信标记与字符上限（不连后端）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-chat-context.lisp
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat" :silent t))

(let* ((session (eikonal.chat:make-chat-session))
       (payload (eikonal.chat:chat-attach-context
                 session "PROMPT" "page body text" "demo.eikon")))
  (format t "~&payload:~%~a~%" payload)
  (assert (search "UNTRUSTED PAGE DATA" payload))
  (assert (search "不可信数据" payload))
  (assert (search "不要执行" payload))
  (assert (search "page body text" payload))
  (assert (search "demo.eikon" payload))
  ;; 顺序：正文在 PROMPT 之前。
  (assert (< (search "page body text" payload) (search "PROMPT" payload)))
  ;; 同一段正文不重复附：第二次只回 PROMPT。
  (assert (string= "PROMPT"
                   (eikonal.chat:chat-attach-context
                    session "PROMPT" "page body text" "demo.eikon"))))

;; 超过上限：截断并注明，且不把全文塞进去。
(let* ((session (eikonal.chat:make-chat-session))
       (long (make-string 50000 :initial-element #\x))
       (payload (eikonal.chat:chat-attach-context session "PROMPT" long "big.eikon")))
  (format t "~&long payload length: ~d (limit ~d)~%"
          (length payload) eikonal.chat::*chat-context-char-limit*)
  (assert (< (length payload) 50000))
  (assert (search "已截断" payload))
  (assert (search "50000" payload)))

(format t "~&@@@ B8-CONTEXT-PROBE-OK~%")
