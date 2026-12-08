;;; ISEARCH-REGEXP-SESSION --- regexp query replace on a document session.
;;;
;;; Split out of ISEARCH.LISP to keep it under the file-size ratchet.  Loaded after
;;; ISEARCH so it can use REGEXP-REPLACEMENT and %QUERY-REPLACE-SESSION-RANGE.
(cl:in-package #:eikonal.editor.base)

(defun %regexp-session-all (session pattern replacement start)
  "一次快照收集全部匹配，预计算位置，再从后往前替换（偏移不互相影响）。"
  (let* ((document (base:session-document session))
         (text (doc:document-plain-text document))
         (ranges '())
         (offset (max 0 (min start (length text)))))
    (loop (multiple-value-bind (match-start match-end)
              (scan-smart pattern text :start offset)
            (if (null match-start)
                (return)
                (progn
                  (push (list match-start match-end
                              (subseq text match-start match-end))
                        ranges)
                  (setf offset match-end)))))
    ;; RANGES 是逆序（最后命中在前）；先按原始文档算好位置，再反向替换。
    (let ((count 0))
      (dolist (range ranges)
        (destructuring-bind (match-start match-end matched) range
          (let* ((from (eikonal.editor.surface:document-surface-position-from-flat document match-start))
                 (to (eikonal.editor.surface:document-surface-position-from-flat document match-end))
                 (replacement-text
                   (regexp-replacement pattern replacement matched)))
            (base:session-edit
             session :replace-text
             :range (doc:make-document-range from to)
             :nodes replacement-text)
            (incf count))))
      count)))

(defun regexp-query-replace-session (session pattern replacement answer &key (start 0))
  "SESSION 文档上的正则查询替换；语义同 REGEXP-QUERY-REPLACE-BUFFER。"
  (let ((count 0)
        (offset start)
        (done nil))
    (loop while (not done)
          do (let* ((text (doc:document-plain-text
                           (base:session-document session)))
                    (match-start (and (<= offset (length text))
                                      (nth-value 0 (scan-smart
                                                    pattern text :start offset)))))
               (if (null match-start)
                   (setf done t)
                   (multiple-value-bind (ignored match-end)
                       (scan-smart pattern text :start offset)
                     (declare (ignore ignored))
                     (let* ((match-text (subseq text match-start match-end))
                            (decision (funcall answer match-text)))
                       (case decision
                         (:yes
                          (let ((replacement-text
                                  (regexp-replacement pattern replacement match-text)))
                            (%query-replace-session-range
                             session match-start match-end replacement-text)
                            (incf count)
                            (setf offset (+ match-start (length replacement-text)))))
                         (:all
                          (incf count
                                (%regexp-session-all
                                 session pattern replacement offset))
                          (setf done t))
                         (:quit (setf done t))
                         (t (setf offset match-end))))))))
    count))

(define-internal-command (com-query-replace-regexp
                 :name "Query replace regexp" :command-table global-table) ()
  (let ((session (handler-case (eikonal.editor.surface:current-document-session) (error () nil)))
        (buffer (eikonal.clim.esa.frame:current-buffer)))
    (when (or session buffer)
      (let ((pattern (eikonal.editor.chat:read-minibuffer-line
                      (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                      "Regexp query replace: ")))
        (when (and pattern (plusp (length pattern)))
          (let ((to (eikonal.editor.chat:read-minibuffer-line
                     (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                     (format nil "Replace ~s with: " pattern))))
            (when to
              (let* ((answer
                       (lambda (match)
                         (let ((answer (eikonal.editor.chat:read-minibuffer-line
                                        (eikonal.clim:frame-standard-input
                                         eikonal.clim:*application-frame*)
                                        (format nil "Replace ~s? (y/n/!/q) " match))))
                           (cond ((null answer) :quit)
                                 ((string-equal answer "!") :all)
                                 ((string-equal answer "q") :quit)
                                 ((string-equal answer "y") :yes)
                                 (t :no)))))
                     (count (if session
                                (regexp-query-replace-session
                                 session pattern to answer
                                 :start (%query-replace-session-start session))
                                (regexp-query-replace-buffer
                                 buffer pattern to answer
                                 :start (buffer-text-offset buffer)))))
                (when session
                  (handler-case
                      (eikonal.editor.surface:document-surface-refresh eikonal.clim:*application-frame*)
                    (error () nil)))
                (display-message "替换了 ~d 处" count)))))))))

