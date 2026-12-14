;;;; EIKON 包测试的 check/report：只有一份，来自 core 的 dev/checks/support.lisp。
;;;; 包仓测试本来就要同级 eikonal checkout，不再本地复制计数器和格式化。
(load (merge-pathnames "../../../dev/checks/support.lisp" *load-truename*))

(defun modern-page-text (text)
  "把测试里的旧 `;;;` 页头转成 `(preamble …)`（PF1.5 后读路径只认新格式）。

测试关心的是页面内容与读写行为，不是页头语法；只有专门测旧头拒绝的用例
（check-eikon-format 的「没有页头」）才保留原文。已经是新格式/没有页头的
TEXT 原样返回。"
  (let ((start 0)
        (lines '()))
    (loop
      (let* ((end (position #\Newline text :start start))
             (line (subseq text start (or end (length text)))))
        (if (and (>= (length line) 3) (string= ";;;" line :end2 3))
            (progn
              (push line lines)
              (if end (setf start (1+ end)) (return)))
            (return))))
    (when (null lines)
      (return-from modern-page-text text))
    (let ((version nil) (requires '()) (style nil) (title nil)
          (read-only nil) (extra '()) (comments '()))
      (dolist (line (nreverse lines))
        (let* ((body (subseq line 3))
               (colon (position #\: body)))
          (if (null colon)
              (push line comments)
              (let ((key (string-downcase
                          (string-trim '(#\Space #\Tab) (subseq body 0 colon))))
                    (value (string-trim '(#\Space #\Tab)
                                        (subseq body (1+ colon)))))
                (cond ((string= key "eikonal-version") (setf version value))
                      ((string= key "eikonal-requires")
                       (setf requires
                             (if (zerop (length value))
                                 '()
                                 (uiop:split-string value
                                                    :separator '(#\Space #\Tab)))))
                      ((string= key "eikonal-use") nil)
                      ((string= key "eikonal-style") (setf style value))
                      ((string= key "eikonal-title") (setf title value))
                      ((string= key "eikonal-read-only") (setf read-only value))
                      ((and (> (length key) 8) (string= "eikonal-" key :end2 8))
                       (push (cons (subseq key 8) value) extra))
                      (t (push line comments)))))))
      (unless version
        (return-from modern-page-text text))
      (with-output-to-string (out)
        (format out "(preamble :version ~a :requires (~{~s~^ ~})"
                version requires)
        (when style
          (format out " :style :~a" (string-downcase style)))
        (when title
          (format out " :title ~s" title))
        (when (and read-only
                   (member (string-downcase read-only)
                           '("t" "true" "yes" "1") :test #'string=))
          (format out " :read-only t"))
        (dolist (entry extra)
          (format out " :~a ~s" (car entry) (cdr entry)))
        (format out ")~%")
        (dolist (line (nreverse comments))
          (format out "~a~%" line))
        (write-string (subseq text start) out)))))
