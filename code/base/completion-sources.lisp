;;; 把候选写回缓冲区，以及两个不依赖语言模式的源（词/文件路径）。
;;; spec/session/匹配见 COMPLETION.LISP。
(cl:in-package #:eikonal.base)

;;; ---------------------------------------------------------------------------
;;; 把候选写回缓冲区
;;; ---------------------------------------------------------------------------

(defun replace-completion-region (buffer spec new-text &optional (point (edit:point buffer)))
  "把 BUFFER 的补全区间换成 NEW-TEXT，并把 POINT 挪到新文本末尾。

POINT 缺省是 buffer 的 headless point；GUI 调用方必须传 session cursor（UC1.3）。"
  "把 SPEC 的区间换成 NEW-TEXT，返回替换后光标所在的列。

替换走 `DOCUMENT-REPLACE`：节点 -> item、装饰平移、只读检查都在 document 层，
整次替换记在一个 document 事务里，所以照样可撤销。"
  (check-buffer-writable buffer)
  (let* ((start (completion-spec-start spec))
         (end   (completion-spec-end spec))
         (line-number (completion-position-line start))
         (start-column (completion-position-column start))
         (end-column (completion-position-column end)))
    (unless (and (completion-position-p start)
                 (completion-position-p end)
                 (= line-number (completion-position-line end)))
      (error "补全区间必须是同一行：~a .. ~a" start end))
    (unless (<= start-column end-column)
      (error "补全区间反了：~a .. ~a" start end))
    (unless (completion-line-string buffer line-number)
      (error "补全区间里有非字符对象，不能按文本替换"))
    (eikonal.document:document-replace
     buffer
     (eikonal.document:make-document-range
      (document-line-column-position buffer line-number start-column)
      (document-line-column-position buffer line-number end-column))
     (list (eikonal.document:make-text-run new-text)))
    ;; 光标在区间里（调用者保证 point 在 start..end 之间）；替换后落在新文本末尾。
    (when (= (edit:cursor-line-number point) line-number)
      (setf (edit:cursor-column point)
            (+ start-column (length new-text))))
    (+ start-column (length new-text))))

;;; ---------------------------------------------------------------------------
;;; 一个不依赖语言模式的源：当前缓冲区里的词
;;; ---------------------------------------------------------------------------

(defun completion-word-character-p (character)
  "词字符：字母数字、下划线与连字符。符号里的 `*`、`+` 等留给语言模式自己的源。"
  (or (alphanumericp character)
      (member character '(#\- #\_) :test #'char=)))

(defparameter +completion-word-line-window+ 256
  "单词源从光标所在行往上下各扫多少行。补全是手动触发的，这个范围够用，也不至于每次
按键扫整块缓冲区。")

(defparameter +completion-word-candidate-limit+ 2000
  "单词源最多收集多少个不同的词。排序/截断在 `COMPLETION-CANDIDATES` 里做，这里只挡
「几十万字的缓冲区一次收一屋子词」。")

(defun completion-map-line-words (buffer line-number function)
  "对 BUFFER 第 LINE-NUMBER 行里的每个词调用 FUNCTION；行里有非字符对象就跳过整行。"
  (let ((text (completion-line-string buffer line-number)))
    (when text
      (loop with length = (length text)
            with i = 0
            while (< i length)
            do (if (completion-word-character-p (char text i))
                   (let ((start i))
                     (loop while (and (< i length)
                                      (completion-word-character-p (char text i)))
                           do (incf i))
                     (funcall function (subseq text start i)))
                   (incf i))))))

(defun completion-buffer-words (buffer point)
  "当前缓冲区里以光标前那段词开头的词；没有可补的前缀就给 NIL。

Emacs 的 dabbrev 也是从光标附近往外找：这里先扫当前行，再扫上下各
`+COMPLETION-WORD-LINE-WINDOW+` 行。候选去重、排序由 `COMPLETION-CANDIDATES` 做。"
  (let* ((line-number (edit:cursor-line-number point))
         (column      (edit:cursor-column point))
         (string      (completion-line-string buffer line-number)))
    (when (and string (<= column (length string)))
      (let ((start column)
            (end column))
        (loop while (and (plusp start)
                         (completion-word-character-p (char string (1- start))))
              do (decf start))
        ;; 光标可能停在词中间：END 要一直扫到词尾，替换时才会把整个旧词换掉，而不是
        ;; 只换光标前那半截（否则 "al|pha" 补成 "alphalpha"）。
        (loop while (and (< end (length string))
                         (completion-word-character-p (char string end)))
              do (incf end))
        (let ((prefix (subseq string start column)))
          (when (plusp (length prefix))
            (let ((candidates '())
                  (line-count (edit:buffer-line-count buffer)))
              (flet ((collect (word)
                       ;; 不在这里按前缀过滤：匹配风格（前缀/子串/fuzzy）是
                       ;; COMPLETION-CANDIDATES 的事。只把「跟当前词一模一样」的候选去掉。
                       (when (and (< (length candidates)
                                     +completion-word-candidate-limit+)
                                  (plusp (length word))
                                  (not (string= prefix word)))
                         (push word candidates))))
                (completion-map-line-words buffer line-number #'collect)
                (loop for delta from 1 to +completion-word-line-window+
                      do (let ((before (- line-number delta))
                               (after  (+ line-number delta)))
                           (when (>= before 0)
                             (completion-map-line-words buffer before #'collect))
                           (when (< after line-count)
                             (completion-map-line-words buffer after #'collect)))))
              (when candidates
                (make-completion-spec
                 :start (make-completion-position line-number start)
                 :end   (make-completion-position line-number end)
                 :collection candidates
                 :kind :word)))))))))

;;; ---------------------------------------------------------------------------
;;; 另一个不依赖语言模式的源：文件路径
;;; ---------------------------------------------------------------------------
;;;
;;; 只在光标前那段 token 里**有斜杠**时才出手（`src/fo`、`/usr/lo`、`~/Doc`）：没有
;;; 斜杠的词交给单词源，否则每个普通词都会去列当前目录，既慢又吵。候选是**从 token
;;; 起点开始的整段路径**，所以替换区间就是整个 token。

(defun completion-path-character-p (character)
  "路径 token 里允许的字符：非空白、非引号/括号/分隔标点。"
  (not (or (member character
                   '(#\Space #\Tab #\Newline #\Return
                     #\" #\' #\( #\) #\[ #\] #\{ #\}
                     #\, #\; #\:)
                   :test #'char=))))

(defun completion-path-token (buffer point)
  "光标前那段路径 token 的（起点列，token 字符串），没有就 NIL。"
  (let* ((line-number (edit:cursor-line-number point))
         (column (edit:cursor-column point))
         (string (completion-line-string buffer line-number)))
    (when (and string (<= column (length string)))
      (let ((start column))
        (loop while (and (plusp start)
                         (completion-path-character-p (char string (1- start))))
              do (decf start))
        (let ((token (subseq string start column)))
          (when (and (plusp (length token))
                     (find #\/ token))
            (values start token)))))))

(defun completion-file-paths (buffer point)
  "光标前的文件路径 token 展开成候选；token 里没有斜杠就给 NIL。

目录部分原样留在候选前面（`src/fo` → `src/foo.lisp`），所以调用方替换整个 token 就是
对的。相对路径按进程当前目录算 —— 和 `C-x C-f` 的默认目录一致。"
  (multiple-value-bind (start token) (completion-path-token buffer point)
    (when token
      (let* ((slash (position #\/ token :from-end t))
             (directory-part (and slash (subseq token 0 (1+ slash)))))
        (when directory-part
          (let* ((directory (ignore-errors ; swallow-ok: optional filesystem probe
                              (uiop:ensure-directory-pathname directory-part)))
                 (files (and directory
                             (ignore-errors (uiop:directory-files directory)))) ; swallow-ok: probe
                 (subdirs (and directory
                               (ignore-errors (uiop:subdirectories directory))))) ; swallow-ok: probe
            (when (or files subdirs)
              (let ((candidates '()))
                (dolist (path subdirs)
                  (push (concatenate 'string directory-part
                                     (car (last (pathname-directory path)))
                                     "/")
                        candidates))
                (dolist (path files)
                  (push (concatenate 'string directory-part
                                     (file-namestring path))
                        candidates))
                (make-completion-spec
                 :start (make-completion-position
                         (edit:cursor-line-number point) start)
                 :end (make-completion-position
                       (edit:cursor-line-number point)
                       (edit:cursor-column point))
                 :collection candidates
                 :kind :path)))))))))

;;; 默认给所有缓冲区挂上路径源与单词源；路径源排在前面（它更具体，只在有斜杠时出手）。
;;; 模式可以用 `:VARIABLES` 换掉或叠加，用户也可以只改某一个缓冲区。
(setf (global-editor-variable 'completion-functions)
      (list #'completion-file-paths #'completion-buffer-words))
