;;;; markdown.lisp --- 助手回答的 Markdown → 富文本块（纯 Lisp，不认识 CLIM）
;;;;
;;;; 只服务聊天面板：把模型回答里常用的那点 Markdown 解析成「块」与「行内 run」，界面
;;;; （GUI 的 CHAT-DRAW-MARKDOWN）再按 run 的属性分段画。规则故意做小，不认识的一律当
;;;; 普通正文 —— 目标是「回答里的加粗 / 代码 / 列表 / 标题别再把标记当字面量显示」，不是
;;;; 完整的 CommonMark，也不做 HTML。
;;;;
;;;; 为什么在这一层：语言中立、不依赖 CLIM，于是无窗审计（dev/audits/check-chat-markdown.lisp）
;;;; 能直接验解析结果，不必开窗。**转换全在本机做**，不请云端模型再转一遍。
;;;;
;;;; 块是 plist，:KIND 取 :text / :heading / :bullet / :numbered / :code / :quote /
;;;; :rule / :blank：
;;;;
;;;;   :text     普通一行，:RUNS 是 run 表
;;;;   :heading  标题，:LEVEL 1-6，:RUNS
;;;;   :bullet   无序列表项，:MARKER，:RUNS
;;;;   :numbered 有序列表项，:MARKER（"1." 这样），:RUNS
;;;;   :code     围栏代码里的一行，:TEXT 是那一行的原文，:LANGUAGE 只在首行给
;;;;   :quote    引用的一行，:RUNS
;;;;   :rule     分隔线
;;;;   :blank    空行
;;;;
;;;; run 是 plist：:TEXT 必有；:BOLD / :ITALIC / :CODE / :STRIKETHROUGH 为真则带；
;;;; :LINK 是 URL。属性沿解析栈继承（`**a `b` c**` 里那个代码 run 同时带 :BOLD 与 :CODE）。

(cl:in-package #:eikonal.chat)

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun chat-md-space-char-p (character)
  "MARKDOWN 里算作「空白」的字符（行内定界符的开启/闭合看它）。"
  (member character '(#\Space #\Tab #\Newline #\Return) :test #'char=))

(defun chat-md-trim (string)
  "去掉一行的两端空白。"
  (string-trim '(#\Space #\Tab #\Return #\Newline) string))

(defun chat-md-split-lines (text)
  "按换行把 TEXT 切成行；#\\Return 去掉。空串给一行空串（不是零行）。"
  (let ((lines '())
        (start 0)
        (length (length text)))
    (loop
      for position = (position #\Newline text :start start)
      do (push (string-right-trim '(#\Return)
                                  (subseq text start (or position length)))
               lines)
      while position
      do (setf start (1+ position)))
    (nreverse lines)))

;;; ---------------------------------------------------------------------------
;;; 行内：run
;;; ---------------------------------------------------------------------------

(defun chat-md-scan-close (string from end marker single-p)
  "在 STRING 的 [FROM,END) 里找与 MARKER 配对的闭合定界符，返回它的下标；找不到 NIL。

闭合定界符前面必须是可见字符（不在空白前闭合）；SINGLE-P 为真时 MARKER 是单字符，还要求
闭合字符两边都不粘同一个字符 —— 免得一个 `*` 去配 `**` 的边。找不到就把 MARKER 当字面量，
由调用方原样写出去。"
  (let ((length (length marker))
        (character (char marker 0)))
    (loop
      with i = from
      for position = (search marker string :start2 i :end2 end)
      while position
      do (let ((before (and (plusp position) (char string (1- position))))
               (after (and (< (+ position length) end)
                           (char string (+ position length)))))
           (when (and before
                      (not (chat-md-space-char-p before))
                      (or (not single-p)
                          (and (not (char= before character))
                               (not (and after (char= after character))))))
             (return position))
           (setf i (1+ position)))
      finally (return nil))))

(defun chat-md-inline (string &optional (start 0) (end (length string)) attributes)
  "把 STRING 的 [START,END) 解析成 run 表；ATTRIBUTES 是外层已经带上的属性。"
  (let ((runs '())
        (buffer (make-string-output-stream))
        (i start))
    (labels ((flush ()
               (let ((text (get-output-stream-string buffer)))
                 (when (plusp (length text))
                   (push (list* :text text attributes) runs))))
             (inner (first last child-attributes &optional (source string))
               (flush)
               (dolist (run (chat-md-inline source first last child-attributes))
                 (push run runs)))
             (code (text)
               (flush)
               (push (list* :text text :code t attributes) runs)))
      (loop while (< i end) do
        (let ((character (char string i)))
          (cond
            ;; 反斜杠转义：下一个字符原样。
            ((and (char= character #\\) (< (1+ i) end))
             (write-char (char string (1+ i)) buffer)
             (incf i 2))
            ;; 行内代码：里面的标记不再解析。
            ((char= character #\`)
             (let ((close (position #\` string :start (1+ i) :end end)))
               (if close
                   (progn (code (subseq string (1+ i) close))
                          (setf i (1+ close)))
                   (progn (write-char character buffer) (incf i)))))
            ;; 删除线 ~~text~~
            ((and (char= character #\~)
                  (< (+ i 1) end) (char= (char string (1+ i)) #\~)
                  (< (+ i 2) end) (not (chat-md-space-char-p (char string (+ i 2)))))
             (let ((close (chat-md-scan-close string (+ i 2) end "~~" nil)))
               (if close
                   (progn (inner (+ i 2) close (list* :strikethrough t attributes))
                          (setf i (+ close 2)))
                   (progn (write-char character buffer) (incf i)))))
            ;; 加粗 **text** 或 __text__
            ((and (member character '(#\* #\_))
                  (< (+ i 2) end) (char= (char string (1+ i)) character)
                  (not (chat-md-space-char-p (char string (+ i 2)))))
             (let* ((marker (if (char= character #\*) "**" "__"))
                    (close (chat-md-scan-close string (+ i 2) end marker nil)))
               (if close
                   (progn (inner (+ i 2) close (list* :bold t attributes))
                          (setf i (+ close 2)))
                   (progn (write-char character buffer) (incf i)))))
            ;; 斜体 *text* 或 _text_（`_` 只在词边界开，别把 snake_case 拆了）
            ((and (member character '(#\* #\_))
                  (< (1+ i) end)
                  (not (chat-md-space-char-p (char string (1+ i))))
                  (or (char= character #\*)
                      (not (and (plusp i) (alphanumericp (char string (1- i)))))))
             (let ((close (chat-md-scan-close string (1+ i) end (string character) t)))
               (if close
                   (progn (inner (1+ i) close (list* :italic t attributes))
                          (setf i (1+ close)))
                   (progn (write-char character buffer) (incf i)))))
            ;; 链接 [文字](URL)：文字还可以有 `代码` / **加粗**，一律带上 :LINK。
            ((char= character #\[)
             (let* ((close (position #\] string :start (1+ i) :end end))
                    (open (and close (< (1+ close) end)
                               (char= (char string (1+ close)) #\()))
                    (url-close (and open
                                    (position #\) string :start (+ close 2) :end end))))
               (if (and close open url-close)
                   (let ((label (subseq string (1+ i) close))
                         (url (subseq string (+ close 2) url-close)))
                     (inner 0 (length label)
                            (list* :link url attributes)
                            label)
                     (setf i (1+ url-close)))
                   (progn (write-char character buffer) (incf i)))))
            (t (write-char character buffer) (incf i)))))
      (flush)
      (nreverse runs))))

;;; ---------------------------------------------------------------------------
;;; 块：逐行判断
;;; ---------------------------------------------------------------------------

(defun chat-md-heading (string)
  "STRING 是去空白后的一行；是 ATX 标题（`# 标题`）就给 LEVEL 与正文，否则 NIL。"
  (let ((hashes (loop for i from 0 below (length string)
                      while (char= (char string i) #\#)
                      finally (return i))))
    (when (and (plusp hashes) (<= hashes 6)
               (< hashes (length string))
               (chat-md-space-char-p (char string hashes)))
      (values hashes
              (string-left-trim '(#\Space #\Tab) (subseq string (1+ hashes)))))))

(defun chat-md-rule-p (string)
  "全是同一个 `-` / `*` / `_`（可夹空格）且至少 3 个，就是分隔线。"
  (let* ((characters (remove #\Space (remove #\Tab string)))
         (first (and (plusp (length characters)) (char characters 0))))
    (and first
         (member first '(#\- #\* #\_))
         (>= (length characters) 3)
         (every (lambda (character) (char= character first)) characters))))

(defun chat-md-fence-p (string)
  "STRING 是去空白后的一行；是 ``` 或 ~~~ 围栏就给 T 与 info 串（语言名）。"
  (let ((length (length string)))
    (when (and (>= length 3)
               (or (char= (char string 0) #\`)
                   (char= (char string 0) #\~))
               (char= (char string 0) (char string 1))
               (char= (char string 0) (char string 2)))
      (values t (string-trim '(#\Space #\Tab) (subseq string 3))))))

(defun chat-md-quote-content (string)
  "去掉引用行开头那个 `>`（以及紧跟的一格空白）。"
  (let ((rest (subseq string 1)))
    (if (and (plusp (length rest)) (char= (char rest 0) #\Space))
        (subseq rest 1)
        rest)))

(defun chat-md-bullet (string)
  "无序列表项：`-` / `*` / `+` 后跟空白。给 (values T MARKER CONTENT)；不是给 NIL。"
  (when (and (>= (length string) 2)
             (member (char string 0) '(#\- #\* #\+))
             (chat-md-space-char-p (char string 1)))
    (values t (string (char string 0))
            (string-left-trim '(#\Space #\Tab) (subseq string 1)))))

(defun chat-md-numbered (string)
  "有序列表项：数字后跟 `.` 或 `)` 再跟空白。给 (values T MARKER CONTENT)；不是给 NIL。"
  (let ((digits (loop for i from 0 below (min 9 (length string))
                      while (digit-char-p (char string i))
                      finally (return i))))
    (when (and (plusp digits)
               (< (1+ digits) (length string))
               (member (char string digits) '(#\. #\)))
               (chat-md-space-char-p (char string (1+ digits))))
      (values t (subseq string 0 (1+ digits))
              (string-left-trim '(#\Space #\Tab)
                                (subseq string (+ digits 2)))))))

(defun chat-md-block (line)
  "把非围栏的一行解析成一个块（见文件头）。"
  (let ((trimmed (chat-md-trim line)))
    (multiple-value-bind (heading-level heading-text) (chat-md-heading trimmed)
      (multiple-value-bind (bullet-p bullet-marker bullet-text) (chat-md-bullet trimmed)
        (multiple-value-bind (numbered-p numbered-marker numbered-text)
            (chat-md-numbered trimmed)
          (cond
            ((zerop (length trimmed)) (list :kind :blank))
            ((chat-md-rule-p trimmed) (list :kind :rule))
            (heading-level (list :kind :heading :level heading-level
                                 :runs (chat-md-inline heading-text)))
            ((and (plusp (length trimmed)) (char= (char trimmed 0) #\>))
             (list :kind :quote :runs (chat-md-inline (chat-md-quote-content trimmed))))
            (bullet-p (list :kind :bullet :marker bullet-marker
                            :runs (chat-md-inline bullet-text)))
            (numbered-p (list :kind :numbered :marker numbered-marker
                              :runs (chat-md-inline numbered-text)))
            (t (list :kind :text :runs (chat-md-inline line)))))))))

(defun chat-markdown-blocks (text)
  "把 TEXT 解析成块的序列（纯 Lisp，不依赖 CLIM）。规则见文件头。

围栏代码块里的行不解析，原样放进若干 :CODE 块（:LANGUAGE 只在首行给）；闭合围栏那一行
自己不进结果。除此之外逐行成块，空行给 :BLANK（保留段间距）。"
  (let ((blocks '())
        (lines (chat-md-split-lines (or text "")))
        (count 0)
        (i 0))
    (setf count (length lines))
    (loop while (< i count) do
      (multiple-value-bind (fence-p language)
          (chat-md-fence-p (chat-md-trim (nth i lines)))
        (if (not fence-p)
            (progn (push (chat-md-block (nth i lines)) blocks)
                   (incf i))
            (progn
              (incf i)
              (loop while (< i count) do
                (multiple-value-bind (close-p)
                    (chat-md-fence-p (chat-md-trim (nth i lines)))
                  (if close-p
                      (progn (incf i) (return))
                      (progn (push (list :kind :code
                                         :text (nth i lines)
                                         :language language)
                                   blocks)
                             ;; info 串只认首个正文行（闭合行/后续行不给）
                             (setf language nil)
                             (incf i)))))))))
    (nreverse blocks)))
