;;; 顶层形式扫描：把 .eikon 原文按形式抄下来，供缺包占位读取使用。
;;; 调用者见 FILE-IO-READ.LISP 与 FILE-IO-FOREIGN.LISP。
(cl:in-package #:eikonal.base)


;;; ---------------------------------------------------------------------------
;;; 缺包占位：读一个形式
;;; ---------------------------------------------------------------------------
;;;
;;; `.eikon` 是可执行 Lisp：`(eikonal.image:make-image ...)` 在 image 包缺失时，`read`
;;; 就报 package-not-exist，`eval` 的 handler 根本轮不到。所以读的一侧先按**顶层
;;; 形式**把原文截下来，再看这一形式里有没有「包不存在的限定符号」或「搬走了的旧
;;; 构造名」：
;;;
;;;   * 没有 —— 照旧 read + eval，行为与 LOAD 完全一样；
;;;   * 有   —— 只把缺包的 token 换成 eikonal.foreign::|ph-<id>|，读改写后的形式，
;;;            求值时把每个占位符号绑定成 FOREIGN-OBJECT（调用位置）或它的值
;;;            （值位置）。缺包符号所在列表的原文就是 FOREIGN-OBJECT 的 SOURCE。
;;;
;;; 扫描器认得字符串、`;` 行注释、`#| |#` 块注释（可嵌套）、`#;` 抑制、`#\` 字符
;;; 字面量与 `|...|`，所以括号计数不会被这些内容带偏；改写只换 token，参数、空白、
;;; 注释一律不动。见 documentation/archive/2026-11-archive-docs.tar.gz。

(defparameter +form-whitespace+ '(#\Space #\Tab #\Newline #\Return #\Page)
  "顶层形式之间的空白字符。")

(defun %form-terminator-p (character)
  "CHARACTER 会不会结束一个顶层原子（空白或终止宏字符）。"
  (or (member character +form-whitespace+)
      (member character '(#\( #\) #\" #\' #\` #\, #\; #\|))))

;;; --- 原文扫描：把一个顶层形式的源文本抄下来 -------------------------------

(defun %scan-string-token (stream out)
  "开引号已经写进 OUT；把字符串（含结尾引号）抄进 OUT。"
  (loop for character = (read-char stream nil nil)
        while character
        do (write-char character out)
        do (cond ((char= character #\\)
                  (let ((next (read-char stream nil nil)))
                    (when next (write-char next out))))
                 ((char= character #\") (return)))))

(defun %scan-bar-token (stream out)
  "开竖线已经写进 OUT；把 |...| 符号的剩余部分抄进 OUT。"
  (loop for character = (read-char stream nil nil)
        while character
        do (write-char character out)
        do (cond ((char= character #\\)
                  (let ((next (read-char stream nil nil)))
                    (when next (write-char next out))))
                 ((char= character #\|) (return)))))

(defun %scan-line-comment (stream out)
  "分号已经写进 OUT；把这一行的剩余字符抄进 OUT（不包含换行）。"
  (loop for character = (peek-char nil stream nil nil)
        while (and character (not (member character '(#\Newline #\Return))))
        do (write-char (read-char stream) out)))

(defun %scan-block-comment (stream out)
  "`#|` 已经写进 OUT；把块注释（可嵌套）抄进 OUT。"
  (loop with depth = 1
        for character = (read-char stream nil nil)
        while character
        do (write-char character out)
        do (let ((next (peek-char nil stream nil nil)))
             (cond ((and (char= character #\|) (eql next #\#))
                    (write-char (read-char stream) out)
                    (decf depth)
                    (when (zerop depth) (return)))
                   ((and (char= character #\#) (eql next #\|))
                    (write-char (read-char stream) out)
                    (incf depth))))))

(defun %scan-character-literal (stream out)
  "`#\\` 已经写进 OUT；把字符字面量的字符（与命名字符的剩余名字）抄进 OUT。

`#\\(` 必须当成字符，不能当成开括号 —— 这是括号计数最容易错的地方。"
  (let ((character (read-char stream nil nil)))
    (when character
      (write-char character out)
      (when (alphanumericp character)
        (loop for next = (peek-char nil stream nil nil)
              while (and next (or (alphanumericp next)
                                  (member next '(#\+ #\-))))
              do (write-char (read-char stream) out))))))

(defun %scan-dispatch (stream out)
  "已经读了 `#` 并写进 OUT；处理派发字符。返回 `:complete`（这个 datum 已完整）或
`:push`（`#(`，调用者压一个右括号）或 NIL（继续扫）。"
  (let ((next (peek-char nil stream nil nil)))
    (cond
      ((null next) nil)
      ((char= next #\\)
       (write-char (read-char stream) out)
       (%scan-character-literal stream out)
       :complete)
      ((char= next #\|)
       (write-char (read-char stream) out)
       (%scan-block-comment stream out)
       nil)
      ((char= next #\()
       (write-char (read-char stream) out)
       :push)
      ((char= next #\;)
       ;; #; 抑制下一个 datum：原文照样抄下来，读的时候由 read 自己忽略。
       (write-char (read-char stream) out)
       (%scan-datum stream out)
       nil)
      ((member next '(#\+ #\-))
       ;; #+/#- 条件：feature 表达式 + 一个 datum，两个都抄下来。
       (write-char (read-char stream) out)
       (%scan-datum stream out)
       (%scan-datum stream out)
       :complete)
      ((member next '(#\' #\.))
       ;; #' / #. 是前缀，后面那个 datum 才是这个形式。
       (write-char (read-char stream) out)
       :prefix)
      (t nil))))

(declaim (ftype (function (t t) t) %scan-datum))

(defun %scan-datum (stream out)
  "把一个 datum 的源文本从 STREAM 抄进 OUT；读到 datum 时返回真。

顶层原子遇到空白/终止宏字符就停下（不消费那个字符），这样两个紧挨着的形式不会被
并成一个。列表/向量内部不看终止符，只数括号。"
  (let ((seen nil)
        (stack '())
        (done nil)
        (prefix-pending nil))
    (loop until done
          for character = (peek-char nil stream nil nil)
          do (cond
               ((null character) (return))
               ((and (null stack) seen (not prefix-pending)
                     (%form-terminator-p character))
                (return))
               (t
                (let ((character (read-char stream)))
                  (write-char character out)
                  (setf seen t)
                  (cond
                    ;; 'x / `x / ,x / ,@x / #'x：前缀只是 datum 的引子，
                    ;; 不能在它和后面的 datum 之间把一个形式切断。
                    ((member character '(#\' #\` #\,))
                     (setf prefix-pending t)
                     (when (and (char= character #\,)
                                (eql (peek-char nil stream nil nil) #\@))
                       (write-char (read-char stream) out)))
                    ((member character +form-whitespace+))
                    (t
                     (setf prefix-pending nil)
                     (case character
                       (#\" (%scan-string-token stream out))
                       (#\| (%scan-bar-token stream out))
                       (#\\
                        (let ((next (read-char stream nil nil)))
                          (when next (write-char next out))))
                       (#\; (%scan-line-comment stream out))
                       (#\( (push #\) stack))
                       (#\) (if (and stack (char= #\) (first stack)))
                                (progn (pop stack)
                                       (unless stack (setf done t)))
                                (unless stack (setf done t))))
                       (#\#
                        (let ((what (%scan-dispatch stream out)))
                          (cond ((eq what :push) (push #\) stack))
                                ((eq what :prefix) (setf prefix-pending t))
                                ((eq what :complete)
                                 (unless stack (setf done t))))))
                       (t nil))))))))
    seen))

;;; --- 跳过形式之前的空白/注释 ----------------------------------------------

(defun %skip-source-string (stream)
  (loop for character = (read-char stream nil nil)
        while character
        do (cond ((char= character #\\)
                  (read-char stream nil nil))
                 ((char= character #\") (return)))))

(defun %skip-source-bar (stream)
  (loop for character = (read-char stream nil nil)
        while character
        do (cond ((char= character #\\)
                  (read-char stream nil nil))
                 ((char= character #\|) (return)))))

(defun %skip-source-line-comment (stream)
  (loop for character = (peek-char nil stream nil nil)
        while (and character (not (member character '(#\Newline #\Return))))
        do (read-char stream)))

(defun %skip-source-block-comment (stream)
  "`#|` 已经读掉；跳到匹配的 `|#`。"
  (loop with depth = 1
        for character = (read-char stream nil nil)
        while character
        do (let ((next (peek-char nil stream nil nil)))
             (cond ((and (char= character #\|) (eql next #\#))
                    (read-char stream)
                    (decf depth)
                    (when (zerop depth) (return)))
                   ((and (char= character #\#) (eql next #\|))
                    (read-char stream)
                    (incf depth))))))

(defun %skip-source-character-literal (stream)
  "`#\\` 已经读掉；跳过字符名。"
  (let ((character (read-char stream nil nil)))
    (when (and character (alphanumericp character))
      (loop for next = (peek-char nil stream nil nil)
            while (and next (or (alphanumericp next)
                                (member next '(#\+ #\-))))
            do (read-char stream)))))

(defun %skip-form-noise (stream)
  "跳过顶层形式之间的空白、行注释、块注释与 `#;` 抑制的形式。"
  (loop
    (let ((character (peek-char nil stream nil nil)))
      (cond
        ((null character) (return))
        ((member character +form-whitespace+) (read-char stream))
        ((char= character #\;)
         (read-char stream)
         (%skip-source-line-comment stream))
        ((char= character #\#)
         (read-char stream)
         (let ((next (peek-char nil stream nil nil)))
           (cond
             ((eql next #\|)
              (read-char stream)
              (%skip-source-block-comment stream))
             ((eql next #\;)
              (read-char stream)
              (%scan-datum stream (make-broadcast-stream)))
             (t
              (unread-char character stream)
              (return)))))
        (t (return))))))

(defun %scan-form (stream)
  "STREAM 里下一个顶层形式的源文本。返回 (values 文本 eof-p)。"
  (%skip-form-noise stream)
  (let ((out (make-string-output-stream)))
    (if (null (peek-char nil stream nil nil))
        (values nil t)
        (if (%scan-datum stream out)
            (values (get-output-stream-string out) nil)
            (values nil t)))))
