;;; ISEARCH-REGEXP-SESSION --- regexp query replace on a document session.
;;;
;;; Split out of ISEARCH.LISP to keep it under the file-size ratchet.  Loaded after
;;; ISEARCH so it can use REGEXP-REPLACEMENT and %QUERY-REPLACE-SESSION-RANGE.
(cl:in-package #:eikonal.editor.base)

(defun regexp-query-replace-session (session pattern replacement answer &key (start 0))
  "SESSION 文档上的正则查询替换；语义同 REGEXP-QUERY-REPLACE-BUFFER。"
  (let ((count 0)
        (offset start)
        (done nil))
    (loop while (not done)
          do (let* ((text (eikonal.document:document-plain-text
                           (eikonal.base:session-document session)))
                    (match-start (and (<= offset (length text))
                                      (nth-value 0 (cl-ppcre:scan
                                                    pattern text :start offset)))))
               (if (null match-start)
                   (setf done t)
                   (multiple-value-bind (ignored match-end)
                       (cl-ppcre:scan pattern text :start offset)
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
                          (loop for (next-start next-end)
                                  = (multiple-value-list
                                     (cl-ppcre:scan
                                      pattern
                                      (eikonal.document:document-plain-text
                                       (eikonal.base:session-document session))
                                      :start offset))
                                while next-start
                                do (let* ((current-text
                                            (eikonal.document:document-plain-text
                                             (eikonal.base:session-document session)))
                                          (matched (subseq current-text next-start next-end))
                                          (replacement-text
                                            (regexp-replacement pattern replacement matched)))
                                     (%query-replace-session-range
                                      session next-start next-end replacement-text)
                                     (incf count)
                                     (setf offset (+ next-start
                                                     (length replacement-text))))))
                         (:quit (setf done t))
                         (t (setf offset match-end))))))))
    count))

(define-internal-command (com-query-replace-regexp
                 :name "Query replace regexp" :command-table global-table) ()
  (let ((session (handler-case (current-document-session) (error () nil)))
        (buffer (frame:current-buffer)))
    (when (or session buffer)
      (let ((pattern (read-minibuffer-line
                      (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                      "Regexp query replace: ")))
        (when (and pattern (plusp (length pattern)))
          (let ((to (read-minibuffer-line
                     (eikonal.clim:frame-standard-input eikonal.clim:*application-frame*)
                     (format nil "Replace ~s with: " pattern))))
            (when to
              (let* ((answer
                       (lambda (match)
                         (let ((answer (read-minibuffer-line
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
                      (document-surface-refresh eikonal.clim:*application-frame*)
                    (error () nil)))
                (mini:display-message "替换了 ~d 处" count)))))))))

