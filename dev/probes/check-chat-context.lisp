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

;; 下面两段是 2026-12-05 加的：改动后只附 diff。

;; 改动之后：只附 diff，不重发整页（2026-12-05，上下文预算）。
(let* ((session (eikonal.chat:make-chat-session))
       (page (format nil "line one~%line two~%line three~%line four~%line five"))
       (changed (format nil "line one~%line two~%line THREE CHANGED~%line four~%line five")))
  (eikonal.chat:chat-attach-context session "PROMPT" page "demo.eikon")
  (let ((payload (eikonal.chat:chat-attach-context session "PROMPT" changed "demo.eikon")))
    (format t "~&diff payload:~%~a~%" payload)
    (assert (search "UNTRUSTED PAGE DATA" payload))
    (assert (search "自上次附上后的改动" payload))
    ;; 改动行成对出现；未改的行只作为上下文出现，不再整页重发。
    (assert (search "- line three" payload))
    (assert (search "+ line THREE CHANGED" payload))
    ;; 同一份改动再问一次：不再附。
    (assert (string= "PROMPT"
                     (eikonal.chat:chat-attach-context session "PROMPT" changed "demo.eikon")))))

;; 大页面改一行：diff 必须远小于整页，未改的行只带上下文。
(let* ((session (eikonal.chat:make-chat-session))
       (lines (loop for index from 1 to 400
                    collect (format nil "line ~3,'0d of the page" index)))
       (page (format nil "~{~a~%~}" lines)))
  (eikonal.chat:chat-attach-context session "PROMPT" page "big.eikon")
  (setf (nth 199 lines) "line 200 CHANGED")
  (let* ((changed (format nil "~{~a~%~}" lines))
         (payload (eikonal.chat:chat-attach-context session "PROMPT" changed "big.eikon")))
    (assert (search "200 CHANGED" payload))
    (assert (< (length payload) 2000))
    (assert (< (length payload) (length page)))
    ;; 远处未改的行不在载荷里。
    (assert (not (search "line 050 of the page" payload)))
    (assert (not (search "line 350 of the page" payload)))))

;; 单行超长页面改一个字：diff 也必须被上限截住，不能把整行重发。
(let* ((session (eikonal.chat:make-chat-session))
       (long (make-string 30000 :initial-element #\y))
       (changed (concatenate 'string (subseq long 0 15000) "Z" (subseq long 15001))))
  (eikonal.chat:chat-attach-context session "PROMPT" long "huge.eikon")
  (let ((payload (eikonal.chat:chat-attach-context session "PROMPT" changed "huge.eikon")))
    (assert (< (length payload) 5000))
    (assert (search "省略" payload))))

(format t "~&@@@ B8-CONTEXT-PROBE-OK~%")
(format t "~&@@@ B8-CONTEXT-DIFF-OK~%")
