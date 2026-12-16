;;;; markdown.lisp --- 助手回答的 Markdown → 富文本块（纯 Lisp，不认识 CLIM）
;;;;
;;;; 只服务聊天面板：把模型回答里常用的那点 Markdown 解析成「块」与「行内 run」，界面
;;;; （GUI 的 CHAT-DRAW-MARKDOWN）再按 run 的属性分段画。规则故意做小，不认识的一律当
;;;; 普通正文 —— 目标是「回答里的加粗 / 代码 / 列表 / 标题别再把标记当字面量显示」，不是
;;;; 完整的 CommonMark，也不做通用 HTML（只认 `<sup>` / `<sub>` 这两个上下标标签）。
;;;;
;;;; 为什么在这一层：语言中立、不依赖 CLIM，于是无窗审计（dev/audits/check-chat-markdown.lisp）
;;;; 能直接验解析结果，不必开窗。**转换全在本机做**，不请云端模型再转一遍。
;;;;
;;;; 块是 plist，:KIND 取 :text / :heading / :bullet / :numbered / :code / :quote /
;;;; :table / :rule / :blank：
;;;;
;;;;   :text     普通一行，:RUNS 是 run 表
;;;;   :heading  标题，:LEVEL 1-6，:RUNS
;;;;   :bullet   无序列表项，:MARKER，:RUNS
;;;;   :numbered 有序列表项，:MARKER（"1." 这样），:RUNS
;;;;   :code     围栏代码里的一行，:TEXT 是那一行的原文，:LANGUAGE 只在首行给
;;;;   :quote    引用的一行，:RUNS
;;;;   :table    表头 + 分隔行 + 数据行；:HEADER / :ALIGNS / :ROWS 都是**纯文本**单元格
;;;;             的列表（单元格里的行内标记暂不解析，渲染层也不做富文本）
;;;;   :rule     分隔线
;;;;   :blank    空行
;;;;
;;;; run 是 plist：:TEXT 必有；:BOLD / :ITALIC / :CODE / :STRIKETHROUGH 为真则带；
;;;; :SCRIPT 是 :SUPER 或 :SUB；:LINK 是 URL。属性沿解析栈继承（`**a `b` c**` 里那个
;;;; 代码 run 同时带 :BOLD 与 :CODE）。

(cl:in-package #:eikonal.markdown)

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun markdown-md-space-char-p (character)
  "MARKDOWN 里算作「空白」的字符（行内定界符的开启/闭合看它）。"
  (member character '(#\Space #\Tab #\Newline #\Return) :test #'char=))

(defun markdown-md-trim (string)
  "去掉一行的两端空白。"
  (string-trim '(#\Space #\Tab #\Return #\Newline) string))

(defun markdown-md-split-lines (text)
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

(defun markdown-md-scan-close (string from end marker single-p)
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
                      (not (markdown-md-space-char-p before))
                      (or (not single-p)
                          (and (not (char= before character))
                               (not (and after (char= after character))))))
             (return position))
           (setf i (1+ position)))
      finally (return nil))))

(defun markdown-md-inline (string &optional (start 0) (end (length string)) attributes
                                        wrappers)
  "把 STRING 的 [START,END) 解析成 run 表；ATTRIBUTES 是外层已经带上的属性。"
  (let ((runs '())
        (buffer (make-string-output-stream))
        (raw-buffer (make-string-output-stream))
        (i start))
    (labels ((flush ()
               (let ((text (get-output-stream-string buffer)))
                 (when (plusp (length text))
                   (push (list* :text text :source-wrappers wrappers attributes) runs))))
             (inner (first last child-attributes &optional (source string)
                                                 child-wrappers)
               (flush)
               (dolist (run (markdown-md-inline source first last child-attributes
                                            child-wrappers))
                 (push run runs)))
             (code (text source-code)
               (flush)
               (push (list* :text text :code t :source-wrappers wrappers
                            attributes)
                     runs)))
      (loop while (< i end) do
        (let ((character (char string i)))
          (cond
            ;; 反斜杠转义：下一个字符原样。
            ((and (char= character #\\) (< (1+ i) end))
             (write-char (char string (1+ i)) buffer)
             (write-char #\\ raw-buffer)
             (write-char (char string (1+ i)) raw-buffer)
             (incf i 2))
            ;; 行内代码：定界符可以是 1..N 个反引号，里面的标记不再解析。
            ((char= character #\`)
             (let* ((count (loop for index from i below end
                                 while (char= (char string index) #\`)
                                 finally (return (- index i))))
                    (delimiter (make-string count :initial-element #\`))
                    (close
                      (loop for found = (search delimiter string
                                                :start2 (+ i count) :end2 end)
                            then (search delimiter string
                                         :start2 (1+ found) :end2 end)
                            while found
                            when (and (or (= found (+ i count))
                                          (not (char= (char string (1- found))
                                                      #\`)))
                                      (or (= (+ found count) end)
                                          (not (char= (char string (+ found count))
                                                      #\`))))
                              return found)))
               (if close
                   (let* ((raw (subseq string (+ i count) close))
                          (text (if (and (> (length raw) 1)
                                         (char= (char raw 0) #\Space)
                                         (char= (char raw (1- (length raw)))
                                                #\Space))
                                    (subseq raw 1 (1- (length raw)))
                                    raw)))
                     (code text (subseq string i (+ close count)))
                     (setf i (+ close count)))
                   (progn (write-char character buffer)
                          (write-char character raw-buffer)
                          (incf i)))))
            ;; 删除线 ~~text~~
            ((and (char= character #\~)
                  (< (+ i 1) end) (char= (char string (1+ i)) #\~)
                  (< (+ i 2) end) (not (markdown-md-space-char-p (char string (+ i 2)))))
             (let ((close (markdown-md-scan-close string (+ i 2) end "~~" nil)))
               (if close
                   (progn (inner (+ i 2) close
                                 (list* :strikethrough t attributes)
                                 string
                                 (list* (cons "~~" "~~") wrappers))
                          (setf i (+ close 2)))
                   (progn (write-char character buffer)
                          (write-char character raw-buffer)
                          (incf i)))))
            ;; 加粗 **text** 或 __text__
            ((and (member character '(#\* #\_))
                  (< (+ i 2) end) (char= (char string (1+ i)) character)
                  (not (markdown-md-space-char-p (char string (+ i 2)))))
             (let* ((marker (if (char= character #\*) "**" "__"))
                    (close (markdown-md-scan-close string (+ i 2) end marker nil)))
               (if close
                   (progn (inner (+ i 2) close (list* :bold t attributes)
                                 string
                                 (list* (cons marker marker) wrappers))
                          (setf i (+ close 2)))
                   (progn (write-char character buffer)
                          (write-char character raw-buffer)
                          (incf i)))))
            ;; 斜体 *text* 或 _text_（`_` 只在词边界开，别把 snake_case 拆了）
            ((and (member character '(#\* #\_))
                  (< (1+ i) end)
                  (not (markdown-md-space-char-p (char string (1+ i))))
                  (or (char= character #\*)
                      (not (and (plusp i) (alphanumericp (char string (1- i)))))))
             (let ((close (markdown-md-scan-close string (1+ i) end (string character) t)))
               (if close
                   (progn (inner (1+ i) close (list* :italic t attributes)
                                 string
                                 (list* (cons (string character)
                                              (string character))
                                        wrappers))
                          (setf i (1+ close)))
                   (progn (write-char character buffer)
                          (write-char character raw-buffer)
                          (incf i)))))
            ;; 行内公式 $...$：内容交给 math resolver，源写法保留。
            ((char= character #\$)
             (let ((close (position #\$ string :start (1+ i) :end end)))
               (if close
                   (let ((math (subseq string (1+ i) close)))
                     (flush)
                     (push (list* :text math :math math :source-text math
                                  :source-wrappers (list* (cons "$" "$") wrappers)
                                  attributes)
                           runs)
                     (setf i (1+ close)))
                   (progn (write-char character buffer)
                          (write-char character raw-buffer)
                          (incf i)))))
            ;; 图片 ![alt](URL)：保留 alt 文本和源写法。
            ((and (char= character #\!) (< (1+ i) end)
                  (char= (char string (1+ i)) #\[))
             (let* ((open (1+ i))
                    (close (position #\] string :start (1+ open) :end end))
                    (paren (and close (< (1+ close) end)
                                (char= (char string (1+ close)) #\()))
                    (url-close (and paren
                                    (position #\) string :start (+ close 2) :end end))))
               (if (and close paren url-close)
                   (let ((label (subseq string (1+ open) close))
                         (url (subseq string (+ close 2) url-close)))
                     (inner 0 (length label)
                            (list* :image url attributes)
                            label
                            (list* (cons "![" (format nil "](~a)" url))
                                   wrappers))
                     (setf i (1+ url-close)))
                   (progn (write-char character buffer)
                          (write-char character raw-buffer)
                          (incf i)))))
            ;; 链接 [文字](URL) / 引用式 [文字][ID]：文字可带行内标记。
            ((char= character #\[)
             (let* ((close (position #\] string :start (1+ i) :end end))
                    (open (and close (< (1+ close) end)
                               (char= (char string (1+ close)) #\()))
                    (url-close (and open
                                    (position #\) string :start (+ close 2) :end end)))
                    (ref-open (and close (not open) (< (1+ close) end)
                                   (char= (char string (1+ close)) #\[)))
                    (ref-close (and ref-open
                                    (position #\] string :start (+ close 2) :end end))))
               (cond
                 ((and close open url-close)
                  (let ((label (subseq string (1+ i) close))
                        (url (subseq string (+ close 2) url-close)))
                    (inner 0 (length label)
                           (list* :link url attributes)
                           label
                           (list* (cons "[" (format nil "](~a)" url))
                                  wrappers))
                    (setf i (1+ url-close))))
                 ((and close ref-open ref-close)
                  (let* ((label (subseq string (1+ i) close))
                         (raw-ref (subseq string (+ close 2) ref-close))
                         (ref (if (zerop (length raw-ref)) label raw-ref)))
                    (inner 0 (length label)
                           (list* :link-ref ref attributes)
                           label
                           (list* (cons "[" (format nil "][~a]" raw-ref))
                                  wrappers))
                    (setf i (1+ ref-close))))
                 (t
                  (write-char character buffer)
                  (write-char character raw-buffer)
                  (incf i)))))
            ;; 行内 HTML 上下标 <sup>…</sup> / <sub>…</sub>：CommonMark 允许的原始 HTML
            ;; 里最贴近正文语义的一对标签；解析成 :SCRIPT 属性而不是当字面量。
            ((and (char= character #\<)
                  (or (and (<= (+ i 5) end)
                           (string-equal "<sup>" string :start2 i
                                         :end2 (+ i 5)))
                      (and (<= (+ i 5) end)
                           (string-equal "<sub>" string :start2 i
                                         :end2 (+ i 5)))))
             (let* ((tag (if (string-equal "sup" string :start2 (+ i 1)
                                           :end2 (+ i 4))
                             "sup" "sub"))
                    (open-length 5)
                    (open-end (+ i open-length))
                    (close-token (format nil "</~a>" tag))
                    (close (search close-token string :start2 open-end
                                   :end2 end :test #'char-equal)))
               (if close
                   (progn
                     (inner open-end close
                            (list* :script (if (string= tag "sup") :super :sub)
                                   attributes)
                            string
                            (list* (cons (format nil "<~a>" tag) close-token)
                                   wrappers))
                     (setf i (+ close (length close-token))))
                   (progn (write-char character buffer)
                          (write-char character raw-buffer)
                          (incf i)))))
            ;; 自动链接 <https://...> / <mailto:...>
            ((char= character #\<)
             (let* ((close (position #\> string :start (1+ i) :end end))
                    (url (and close (subseq string (1+ i) close))))
               (if (and url
                        (or (search "://" url)
                            (search "mailto:" url :test #'char-equal)))
                   (progn
                     (flush)
                     (push (list* :text url :link url :source-text url
                                  :source-wrappers (list* (cons "<" ">") wrappers)
                                  attributes)
                           runs)
                     (setf i (1+ close)))
                   (progn (write-char character buffer)
                          (write-char character raw-buffer)
                          (incf i)))))
            ;; 裸 URL：http(s)://... / mailto:...
            ((and (or (char-equal character #\h) (char-equal character #\m))
                  (or (let ((prefix "http://"))
                        (and (<= (+ i (length prefix)) end)
                             (string-equal prefix string :start2 i
                                           :end2 (+ i (length prefix)))))
                      (let ((prefix "https://"))
                        (and (<= (+ i (length prefix)) end)
                             (string-equal prefix string :start2 i
                                           :end2 (+ i (length prefix)))))
                      (let ((prefix "mailto:"))
                        (and (<= (+ i (length prefix)) end)
                             (string-equal prefix string :start2 i
                                           :end2 (+ i (length prefix)))))))
             (let ((url-end
                     (loop for index from i below end
                           while (not (member (char string index)
                                              '(#\Space #\Tab #\Newline
                                                #\) #\] #\> #\" #\')))
                           finally (return index))))
               (loop while (and (> url-end i)
                                (member (char string (1- url-end))
                                        '(#\. #\, #\; #\: #\! #\?)))
                     do (decf url-end))
               (if (> url-end i)
                   (let ((url (subseq string i url-end)))
                     (flush)
                     (push (list* :text url :link url :source-text url
                                  :source-wrappers wrappers attributes)
                           runs)
                     (setf i url-end))
                   (progn (write-char character buffer)
                          (write-char character raw-buffer)
                          (incf i)))))
            (t (write-char character buffer)
               (write-char character raw-buffer)
               (incf i)))))
      (flush)
      (nreverse runs))))

;;; ---------------------------------------------------------------------------
;;; 块：逐行判断
;;; ---------------------------------------------------------------------------

(defun markdown-md-heading (string)
  "STRING 是去空白后的一行；是 ATX 标题（`# 标题`）就给 LEVEL 与正文，否则 NIL。"
  (eikonal.util:markdown-atx-heading string))

(defun markdown-md-rule-p (string)
  "全是同一个 `-` / `*` / `_`（可夹空格）且至少 3 个，就是分隔线。"
  (let* ((characters (remove #\Space (remove #\Tab string)))
         (first (and (plusp (length characters)) (char characters 0))))
    (and first
         (member first '(#\- #\* #\_))
         (>= (length characters) 3)
         (every (lambda (character) (char= character first)) characters))))

(defun markdown-md-fence-p (string)
  "STRING 是去空白后的一行；是围栏就给 T、info 串（语言名）、围栏长度和围栏字符。

长度要**整段数完**：````（四个反引号）是合法的围栏，只吃掉前三个会把第四个反引号当成
语言名（语言变成一粒反引号），而且闭合判断会错拿内层 ```lisp 当收尾 —— 一块代码被切成
好几块（用户 2026-11-03 报的「两个空卡」就是这么来的）。"
  (let* ((length (length string))
         (character (and (plusp length) (char string 0))))
    (when (and character (or (char= character #\`) (char= character #\~)))
      (let ((run (loop for index from 0 below length
                       while (char= (char string index) character)
                       finally (return index))))
        (when (>= run 3)
          (values t (string-trim '(#\Space #\Tab) (subseq string run))
                  run character))))))

(defun markdown-md-fence-close-p (string character run)
  "STRING 是不是收尾围栏：同一个字符、长度不少于 RUN、后面只剩空白。

CommonMark：四个反引号开的块只能被**不少于四个**反引号收尾 —— 这样内层的 ```lisp
才不会被当成外层结束。"
  (let* ((length (length string))
         (count (loop for index from 0 below length
                      while (char= (char string index) character)
                      finally (return index))))
    (and (>= count run)
         (every (lambda (ch) (or (char= ch #\Space) (char= ch #\Tab)))
                (subseq string count)))))

(defun markdown-md-quote-content (string)
  "去掉引用行开头那个 `>`（以及紧跟的一格空白）。"
  (let ((rest (subseq string 1)))
    (if (and (plusp (length rest)) (char= (char rest 0) #\Space))
        (subseq rest 1)
        rest)))

(defun markdown-md-bullet (string)
  "无序列表项：`-` / `*` / `+` 后跟空白。给 (values T MARKER CONTENT)；不是给 NIL。"
  (when (and (>= (length string) 2)
             (member (char string 0) '(#\- #\* #\+))
             (markdown-md-space-char-p (char string 1)))
    (values t (string (char string 0))
            (string-left-trim '(#\Space #\Tab) (subseq string 1)))))

(defun markdown-md-numbered (string)
  "有序列表项：数字后跟 `.` 或 `)` 再跟空白。给 (values T MARKER CONTENT)；不是给 NIL。"
  (let ((digits (loop for i from 0 below (min 9 (length string))
                      while (digit-char-p (char string i))
                      finally (return i))))
    (when (and (plusp digits)
               (< (1+ digits) (length string))
               (member (char string digits) '(#\. #\)))
               (markdown-md-space-char-p (char string (1+ digits))))
      (values t (subseq string 0 (1+ digits))
              (string-left-trim '(#\Space #\Tab)
                                (subseq string (+ digits 2)))))))

(defun markdown-table-cell-ranges-in-line (line)
  "LINE 的表格单元格内容区间 ((start end) ...)；跳过转义竖线 `\|`。

首尾竖线可有可无；空单元格给 start=end（都指向该格内容起点）。这个函数同时给
解析层（只要文本）和结构编辑层（要源码偏移）用，避免两套切法漂移。"
  (let* ((length (length line))
         (first-pipe (and (plusp length) (char= (char line 0) #\|)))
         (last-pipe (and (plusp length)
                         (char= (char line (1- length)) #\|)))
         (start (if first-pipe 1 0))
         (end (if last-pipe (1- length) length))
         (ranges '())
         (cell-start start)
         (index start))
    (labels ((push-cell (raw-start raw-end)
               (let* ((lower (loop for i from raw-start below raw-end
                                  while (member (char line i) '(#\Space #\Tab))
                                  finally (return i)))
                     (upper (loop for i from (1- raw-end) downto lower
                                  while (and (>= i lower)
                                             (member (char line i)
                                                     '(#\Space #\Tab)))
                                  finally (return (1+ i)))))
                 (push (list lower (max lower upper)) ranges))))
      (loop while (< index end)
            do (let ((char (char line index)))
                 (cond
                   ((and (char= char #\\) (< (1+ index) end))
                    (incf index 2))
                   ((char= char #\|)
                    (push-cell cell-start index)
                    (setf cell-start (1+ index))
                    (incf index))
                   (t (incf index))))
            finally (push-cell cell-start end)))
    (nreverse ranges)))

(defun markdown-md-unescape-table-cell (text)
  "去掉表格单元格里的 Markdown 转义：`\\|` → `|`，`\\\\` → `\\`。"
  (with-output-to-string (out)
    (loop with index = 0
          while (< index (length text))
          for char = (char text index)
          do (cond
               ((and (char= char #\\)
                     (< (1+ index) (length text))
                     (member (char text (1+ index)) '(#\| #\\)))
                (write-char (char text (1+ index)) out)
                (incf index 2))
               (t (write-char char out)
                  (incf index))))))

(defun markdown-md-table-cells (line)
  "如果 LINE 是表格行（有未转义的 `|`），返回按 `|` 切开的单元格；否则 NIL。

转义竖线 `\|` 留在单元格文本里，不切开；表格单元格里的行内标记先当纯文本。"
  (let ((trimmed (markdown-md-trim line)))
    (when (and (plusp (length trimmed))
               (some (lambda (char) (char= char #\|)) trimmed))
      (let ((ranges (markdown-table-cell-ranges-in-line trimmed)))
        (when ranges
          (mapcar (lambda (range)
                    (markdown-md-unescape-table-cell
                     (markdown-md-trim
                      (subseq trimmed (first range) (second range)))))
                  ranges))))))

(defun markdown-md-table-align (cell)
  "分隔行里的一个单元格 `---` / `:---` / `---:` / `:---:` → :LEFT / :RIGHT / :CENTER。
不是合法的对齐单元格给 NIL。"
  (let* ((cell (markdown-md-trim cell))
         (length (length cell)))
    (when (>= length 3)
      (let* ((left (char= (char cell 0) #\:))
             (right (char= (char cell (1- length)) #\:))
             (start (if left 1 0))
             (end (if right (1- length) length)))
        (when (and (>= (- end start) 3)
                   (loop for index from start below end
                         always (char= (char cell index) #\-)))
          (cond ((and left right) :center)
                (right :right)
                (t :left)))))))

(defun markdown-md-table-start-p (line next-line)
  "LINE 是表头、NEXT-LINE 是分隔行时，返回 (VALUES HEADER-CELLS ALIGNS)；否则 NIL。"
  (let ((header (markdown-md-table-cells line))
        (separator (and next-line (markdown-md-table-cells next-line))))
    (when (and header separator
               (= (length header) (length separator)))
      (let ((aligns (mapcar #'markdown-md-table-align separator)))
        (when (every #'identity aligns)
          (values header aligns))))))

(defun markdown-md-link-definition-p (line)
  "If LINE is `[id]: url \"title\"`, return (VALUES ID URL TITLE)."
  (let* ((trimmed (markdown-md-trim line))
         (length (length trimmed)))
    (when (and (plusp length) (char= (char trimmed 0) #\[))
      (let ((close (position #\] trimmed :start 1)))
        (when (and close (< (1+ close) length)
                   (char= (char trimmed (1+ close)) #\:))
          (let* ((id (subseq trimmed 1 close))
                 (rest (markdown-md-trim (subseq trimmed (1+ close))))
                 (rest (if (and (plusp (length rest))
                                (char= (char rest 0) #\:))
                           (markdown-md-trim (subseq rest 1))
                           rest))
                 (space (position-if (lambda (character)
                                       (member character '(#\Space #\Tab)))
                                     rest))
                 (url (if space (subseq rest 0 space) rest))
                 (title (and space
                             (markdown-md-trim (subseq rest space))
                             (let ((title (markdown-md-trim (subseq rest space))))
                               (when (>= (length title) 2)
                                 (subseq title 1 (1- (length title))))))))
            (when (plusp (length id))
              (values id url title))))))))

(defun markdown-md-task-text (text)
  "If TEXT is `[ ] task` or `[x] task`, return (VALUES T CHECKED TASK-TEXT)."
  (let ((length (length text)))
    (when (and (>= length 3)
               (char= (char text 0) #\[)
               (char= (char text 2) #\])
               (member (char text 1) '(#\Space #\x #\X)))
      (values t
              (not (null (member (char text 1) '(#\x #\X))))
              (markdown-md-trim (subseq text 3))))))

(defun markdown-md-indent (line)
  "Leading indentation of LINE in columns (tab counts as 4)."
  (loop for character across line
        while (member character '(#\Space #\Tab))
        sum (if (char= character #\Tab) 4 1)
        into indent
        finally (return indent)))

(defun markdown-md-math-fence-p (line)
  (string= (markdown-md-trim line) "$$"))

(defun markdown-md-display-math (line)
  "If LINE is a single-line $$...$$ display formula, return its inner text."
  (let ((trimmed (markdown-md-trim line))
        (length (length (markdown-md-trim line))))
    (when (and (>= length 4)
               (string= trimmed "$$" :start1 0 :end1 2 :start2 0 :end2 2)
               (string= trimmed "$$" :start1 (- length 2) :start2 0
                        :end1 length :end2 2))
      (values t (subseq trimmed 2 (- length 2))))))

(defun markdown-md-block (line)
  "把非围栏的一行解析成一个块（见文件头）。"
  (let ((trimmed (markdown-md-trim line)))
    (multiple-value-bind (definition-id definition-url definition-title)
        (markdown-md-link-definition-p trimmed)
      (multiple-value-bind (math-p math-text) (markdown-md-display-math trimmed)
      (multiple-value-bind (heading-level heading-text) (markdown-md-heading trimmed)
      (multiple-value-bind (bullet-p bullet-marker bullet-text) (markdown-md-bullet trimmed)
        (multiple-value-bind (numbered-p numbered-marker numbered-text)
            (markdown-md-numbered trimmed)
          (cond
            (math-p (list :kind :math-block :text math-text :source line))
            (definition-id
             (list :kind :link-definition :id definition-id :url definition-url
                   :title definition-title :source line))
            ((zerop (length trimmed)) (list :kind :blank :source ""))
            ((markdown-md-rule-p trimmed) (list :kind :rule :source line))
            (heading-level (list :kind :heading :level heading-level
                                 :source line
                                 :runs (markdown-md-inline heading-text)))
            ((and (plusp (length trimmed)) (char= (char trimmed 0) #\>))
             (list :kind :quote :source line
                   :runs (markdown-md-inline (markdown-md-quote-content trimmed))))
            (bullet-p
             (multiple-value-bind (task-p task-checked task-text)
                 (markdown-md-task-text bullet-text)
               (if task-p
                   (list :kind :task :checked task-checked :marker bullet-marker
                         :indent (markdown-md-indent line)
                         :source line :runs (markdown-md-inline task-text))
                   (list :kind :bullet :marker bullet-marker
                         :indent (markdown-md-indent line)
                         :source line
                         :runs (markdown-md-inline bullet-text)))))
            (numbered-p (list :kind :numbered :marker numbered-marker
                              :indent (markdown-md-indent line)
                              :source line
                              :runs (markdown-md-inline numbered-text)))
            (t (list :kind :text :source line
                     :runs (markdown-md-inline line)))))))))))

(defun markdown-md-indented-line-p (line)
  "True for a line indented by four spaces or one tab."
  (let ((length (length line)))
    (or (and (>= length 4) (string= line "    " :end1 4 :end2 4))
        (and (plusp length) (char= (char line 0) #\Tab)))))

(defun markdown-md-strip-indent (line)
  (cond ((and (>= (length line) 4) (string= line "    " :end1 4 :end2 4))
         (subseq line 4))
        ((and (plusp (length line)) (char= (char line 0) #\Tab))
         (subseq line 1))
        (t line)))

(defun markdown-md-html-line-p (line)
  "A rough HTML-block start: a line beginning with a tag/comment."
  (let ((trimmed (markdown-md-trim line)))
    (and (plusp (length trimmed))
         (char= (char trimmed 0) #\<)
         (not (search "://" trimmed))
         (not (search "mailto:" trimmed :test #'char-equal)))))

(defun markdown-md-setext-level (line)
  "If LINE is a setext underline, return 1 for `===` or 2 for `---`."
  (let ((trimmed (markdown-md-trim line)))
    (when (plusp (length trimmed))
      (cond ((every (lambda (character) (char= character #\=)) trimmed) 1)
            ((every (lambda (character) (char= character #\-)) trimmed) 2)))))

(defun markdown-merge-quote-blocks (blocks text)
  "把连续的 `:QUOTE` 块并成一个：`:RUNS` 之间插 `(:LINE T)`。

BLOCKS 已经带 `:SOURCE-START` / `:SOURCE-END`（先标注再合并）；`:SOURCE` 直接取
原文切片，CRLF 文件不会因为这里重拼成 LF 而丢掉 `\r`。不合并的话引用每一行都被
当成一个独立块，排版时各吃一套段距，两行引用看上去像两段（2026-11-16 GUI 审查 §2.3）。
"
  (let ((result '()))
    (dolist (block blocks)
      (if (and (eq (getf block :kind) :quote)
               (eq (getf (car (last result)) :kind) :quote))
          (let ((last (car (last result))))
            (setf (getf last :runs)
                  (append (getf last :runs)
                          (list (list :line t))
                          (getf block :runs))
                  (getf last :source)
                  (subseq text (getf last :source-start)
                          (getf block :source-end))
                  (getf last :source-end) (getf block :source-end)))
          (push (copy-list block) result)))
    (nreverse result)))

(defun markdown-md-frontmatter-end (lines count)
  "第一行是 YAML frontmatter 的 `---` 时，返回闭合行的下标；否则 NIL。

只认文档开头、且中间至少一行内容的 `---` … `---`。这是 G6 的未知构造：
源码原样保留，document 模式不把它当可编辑块。"
  (when (and (>= count 2)
             (string= (markdown-md-trim (first lines)) "---"))
    (loop for index from 1 below count
          for line = (nth index lines)
          when (and (> index 1)
                    (string= (markdown-md-trim line) "---"))
            return index)))

(defun markdown-blocks (text)
  "把 TEXT 解析成块的序列（纯 Lisp，不依赖 CLIM）。规则见文件头。

围栏代码块里的行不解析，原样放进若干 :CODE 块（:LANGUAGE 只在首行给）；闭合围栏那一行
自己不进结果。表格（表头行 + 对齐分隔行）先认成一块 :TABLE，后面的数据行并进去，直到列数
不匹配或行里没有 `|` 为止。除此之外逐行成块，空行给 :BLANK（保留段间距）。"
  (let* ((blocks '())
         (source (or text ""))
         (lines (markdown-md-split-lines source))
         (line-starts
           (let ((starts (list 0))
                 (start 0))
             (loop for position = (position #\Newline source :start start)
                   while position
                   do (push (1+ position) starts)
                      (setf start (1+ position)))
             (coerce (nreverse starts) 'vector)))
         (count 0)
         (i 0))
    ;; UTF-8 BOM 是文件前缀，不是正文：分类前摘掉第一行开头的那一个字符，块的 raw
    ;; 与区间就从它后面算起（未编辑序列化仍回整段源码，BOM 不丢）。
    (when (and lines
               (plusp (length (first lines)))
               (char= (code-char #xFEFF) (char (first lines) 0)))
      (setf (first lines) (subseq (first lines) 1)))
    (setf count (length lines))
    (let ((front-end (markdown-md-frontmatter-end lines count)))
      (when front-end
        (let* ((front-lines (subseq lines 0 (1+ front-end)))
               (front-source (format nil "~{~a~^~%~}" front-lines)))
          (push (list :kind :unknown
                      :syntax :yaml-frontmatter
                      :text front-lines
                      :source front-source
                      :source-start 0
                      :source-end (length front-source))
                blocks)
          (setf i (1+ front-end)))))
    (loop while (< i count) do
      (if (and (markdown-md-math-fence-p (nth i lines))
               (< (1+ i) count))
          (let ((math-lines '())
                (source-lines (list (nth i lines))))
            (incf i)
            (loop while (and (< i count)
                             (not (markdown-md-math-fence-p (nth i lines))))
                  do (push (nth i lines) math-lines)
                     (push (nth i lines) source-lines)
                     (incf i))
            (when (< i count)
              (push (nth i lines) source-lines)
              (incf i))
            (push (list :kind :math-block
                        :text (format nil "~{~a~^~%~}" (nreverse math-lines))
                        :multiline t
                        :source (format nil "~{~a~^~%~}" (nreverse source-lines)))
                  blocks))
          (if (markdown-md-html-line-p (nth i lines))
          (let ((html-lines '()))
            (loop while (and (< i count)
                             (plusp (length (markdown-md-trim (nth i lines)))))
                  do (push (nth i lines) html-lines)
                     (incf i))
            (let ((html (nreverse html-lines)))
              (push (list :kind :html
                          :text html
                          :source (format nil "~{~a~^~%~}" html))
                    blocks)))
          (if (and (< (1+ i) count)
               (plusp (length (markdown-md-trim (nth i lines))))
               (markdown-md-setext-level (nth (1+ i) lines)))
          (let ((level (markdown-md-setext-level (nth (1+ i) lines)))
                (line (nth i lines))
                (underline (nth (1+ i) lines)))
            (push (list :kind :heading
                        :level level
                        :source (format nil "~a~%~a" line underline)
                        :runs (markdown-md-inline (markdown-md-trim line)))
                  blocks)
            (incf i 2))
          (if (markdown-md-indented-line-p (nth i lines))
          (let ((source-lines '())
                (text-lines '()))
            (loop while (< i count)
                  for line = (nth i lines)
                  while (or (markdown-md-indented-line-p line)
                            (zerop (length (markdown-md-trim line))))
                  do (push line source-lines)
                     (push (if (zerop (length (markdown-md-trim line)))
                               ""
                               (markdown-md-strip-indent line))
                           text-lines)
                     (incf i))
            (push (list :kind :indented-code
                        :text (nreverse text-lines)
                        :source (format nil "~{~a~^~%~}"
                                        (nreverse source-lines)))
                  blocks))
          (multiple-value-bind (fence-p language fence-run fence-character)
              (markdown-md-fence-p (markdown-md-trim (nth i lines)))
        (if (not fence-p)
            (multiple-value-bind (header aligns)
                (markdown-md-table-start-p (nth i lines)
                                       (and (< (1+ i) count) (nth (1+ i) lines)))
              (if header
                  (let ((rows '())
                        (header-line (nth i lines))
                        (separator-line (nth (1+ i) lines))
                        (data-source '()))
                    (incf i 2)          ; 表头 + 分隔行
                    (loop while (< i count)
                          for cells = (markdown-md-table-cells (nth i lines))
                          while (and cells (= (length cells) (length header)))
                          do (push cells rows)
                             (push (nth i lines) data-source)
                             (incf i))
                    (let ((rows (nreverse rows))
                          (source (format nil "~{~a~^~%~}"
                                          (cons header-line
                                                (cons separator-line
                                                      (nreverse data-source))))))
                      (push (list :kind :table
                                  :header header
                                  :aligns aligns
                                  :source source
                                  :header-runs (mapcar #'markdown-md-inline header)
                                  :rows rows
                                  :row-runs (mapcar
                                             (lambda (row)
                                               (mapcar #'markdown-md-inline row))
                                             rows))
                            blocks)))
                  (progn (push (markdown-md-block (nth i lines)) blocks)
                         (incf i))))
            (let ((fence-start (aref line-starts i))
                  (fence-open-source (nth i lines)))
              (incf i)
              (let ((first t))
                (loop while (< i count) do
                  (if (markdown-md-fence-close-p
                       (markdown-md-trim (nth i lines)) fence-character fence-run)
                      (let ((fence-end (+ (aref line-starts i)
                                          (length (nth i lines)))))
                        ;; 闭合行自己不进内容；但块的源码区间要包住整个围栏，
                        ;; 否则改 info 串/内容时会在原围栏里再写一份。
                        (when (and blocks (eq (getf (first blocks) :kind) :code))
                          (setf (getf (first blocks) :fence-end) fence-end
                                (getf (first blocks) :fence-close-source)
                                (nth i lines)))
                        (incf i)
                        (return))
                      (progn (push (list :kind :code
                                         :text (nth i lines)
                                         :source (nth i lines)
                                         :language language
                                         :fenced t
                                         :fence-character fence-character
                                         :fence-run fence-run
                                         :block-first first
                                         :fence-start (and first fence-start)
                                         :fence-open-source (and first fence-open-source))
                                   blocks)
                             ;; info 串只认首个正文行（闭合行/后续行不给）
                             (setf language nil
                                   first nil)
                             (incf i))))
                ;; 围栏闭合：此时 BLOCKS 的头就是最后一条内容行，补 :BLOCK-LAST
                ;; （「这一行是块的末行」是内容事实，不是画法提示）。
                (when (and blocks (eq (getf (first blocks) :kind) :code))
                  (setf (getf (first blocks) :block-last) t)))))))))))
    (let ((annotated '())
          (offset 0))
      ;; 给每块记源文本的绝对区间，供编辑时定位「改到了哪一块」。
      (dolist (block (nreverse blocks))
        (let* ((source (or (getf block :source) ""))
               (start (if (zerop (length source))
                          offset
                          (or (search source text :start2 offset)
                              offset)))
               (end (+ start (length source))))
          (push (list* :source-start start :source-end end block) annotated)
          (setf offset end)))
      ;; 标注之后再合并引用：合并块的 :SOURCE 取原文切片，CRLF 也保真。
      (setf annotated (markdown-merge-quote-blocks (nreverse annotated) text))
      ;; 同一围栏的每行是独立的 :CODE 块；给它们一个**共享的块起点**，转换层据此
      ;; 标 `:block-id`（聊天按块身份分组，不再靠 :code-first/:table-last 反推）。
      (let ((ordered annotated)
            (code-start nil))
        ;; 注意用 NCONC 而不是 `(setf (getf block …))`：BLOCK 是 DOLIST 的局部
        ;; 变量，setf 只改局部绑定，改不到 ordered 里共享的那条 plist。
        (labels ((put (block key value)
                   (nconc block (list key value))))
          (dolist (block ordered)
            (case (getf block :kind)
              (:code
               (if (getf block :block-first)
                   (progn
                     (setf code-start (getf block :source-start))
                     (put block :block-start code-start))
                   (put block :block-start code-start)))
              (:indented-code
               (put block :block-start (getf block :source-start))))))
        (let* ((annotated ordered)
               (definitions
               (loop for block in annotated
                     when (eq (getf block :kind) :link-definition)
                       collect (cons (getf block :id) (getf block :url)))))
        (mapcar (lambda (block)
                  (let ((runs (getf block :runs)))
                    (if runs
                        (list* :runs
                               (mapcar (lambda (run)
                                         (let ((ref (getf run :link-ref)))
                                           (if (and ref (not (getf run :link)))
                                               (let ((url (cdr (assoc ref definitions
                                                                       :test #'string=))))
                                                 (if url
                                                     (list* :link url run)
                                                     run))
                                               run)))
                                       runs)
                               block)
                        block)))
                  annotated))))))

;;; ---------------------------------------------------------------------------
;;; 反向：块/run -> Markdown（round-trip 的写入端）
;;; ---------------------------------------------------------------------------

(defun markdown-md-escape-text (text)
  "Escape characters that would otherwise start inline/block markup."
  (with-output-to-string (out)
    (loop for character across text
          do (when (member character '(#\\ #\` #\* #\_ #\[ #\] #\~ #\> #\#))
               (write-char #\\ out))
             (write-char character out))))

(defun markdown-md-code-span (text)
  "Backtick span, choosing a delimiter longer than any run inside TEXT."
  (let ((longest 0)
        (current 0))
    (loop for character across text
          do (if (char= character #\`)
                 (setf current (1+ current)
                       longest (max longest current))
                 (setf current 0)))
    (let* ((delimiter (make-string (1+ longest) :initial-element #\`))
           (pad (or (and (plusp (length text))
                         (or (char= (char text 0) #\`)
                             (char= (char text (1- (length text))) #\`)))))
           (body (if pad
                     (format nil " ~a " text)
                     text)))
      (format nil "~a~a~a" delimiter body delimiter))))

(defun markdown-md-serialize-run (run &key preserve-source (apply-outer-p t))
  "One inline run -> Markdown.  With PRESERVE-SOURCE, reuse the run's original
wrappers instead of canonical markers.

合并引用块用 `(:LINE T)` run 表示块内换行；它序列化成一个换行，由引用块的
`> ` 前缀逻辑逐行加标记。"
  (when (getf run :line)
    (return-from markdown-md-serialize-run (string #\Newline)))
  (let* ((text (getf run :text))
         (body (if (getf run :code)
                   (markdown-md-code-span text)
                   (markdown-md-escape-text text)))
         (wrappers (getf run :source-wrappers)))
    (if preserve-source
        (cond
          ((getf run :source-code)
           (getf run :source-code))
          (t
           (let ((body (or (getf run :source-text) body)))
             (dolist (wrapper (reverse wrappers))
               (setf body (concatenate 'string (car wrapper) body (cdr wrapper))))
             body)))
        (progn
          (cond ((getf run :math)
                 (setf body (format nil "$~a$" body)))
                ((getf run :image)
                 (setf body (format nil "![~a](~a)" body (getf run :image))))
                ((getf run :link)
                 (setf body (format nil "[~a](~a)" body (getf run :link))))
                ((getf run :link-ref)
                 (setf body (format nil "[~a][~a]" body (getf run :link-ref)))))
          (when (getf run :script)
            (let ((tag (if (eq (getf run :script) :sub) "sub" "sup")))
              (setf body (format nil "<~a>~a</~a>" tag body tag))))
          (when (and apply-outer-p (getf run :strikethrough))
            (setf body (concatenate 'string "~~" body "~~")))
          (when apply-outer-p
            (let ((bold (getf run :bold))
                  (italic (getf run :italic)))
              (cond ((and bold italic)
                     (setf body (concatenate 'string "**_" body "_**")))
                    (bold
                     (setf body (concatenate 'string "**" body "**")))
                    (italic
                     (setf body (concatenate 'string "_" body "_"))))))
          body))))

(defun markdown-md-serialize-runs (runs &key preserve-source)
  "Serialize RUNS; in canonical mode emit style delimiters only when the
outer style changes, so a bold span split at a code/italic boundary stays one
`**...**` span instead of `**a****b**`."
  (if preserve-source
      (with-output-to-string (out)
        (dolist (run runs)
          (write-string (markdown-md-serialize-run run :preserve-source t)
                        out)))
      (labels ((state (run)
                 (list (and (getf run :strikethrough) t)
                       (and (getf run :bold) t)
                       (and (getf run :italic) t)))
               (inner (run)
                 (markdown-md-serialize-run run :preserve-source nil
                                            :apply-outer-p nil))
               (close-one (out kind)
                 (write-string (ecase kind
                                 (:strike "~~")
                                 (:bold "**")
                                 (:italic "_"))
                               out))
               (open-one (out kind)
                 (close-one out kind)))
        (with-output-to-string (out)
          (let ((current (list nil nil nil)))
            (dolist (run runs)
              (let ((desired (state run)))
                ;; 由内向外关掉不再需要的样式：italic → bold → strike。
                (loop for kind in '(:italic :bold :strike)
                      for index in '(2 1 0)
                      when (and (nth index current) (not (nth index desired)))
                        do (close-one out kind)
                           (setf (nth index current) nil))
                ;; 由外向内打开新样式：strike → bold → italic。
                (loop for kind in '(:strike :bold :italic)
                      for index in '(0 1 2)
                      when (and (nth index desired) (not (nth index current)))
                        do (open-one out kind)
                           (setf (nth index current) t))
                (write-string (inner run) out)))
            (loop for kind in '(:italic :bold :strike)
                  for index in '(2 1 0)
                  when (nth index current)
                    do (close-one out kind)))))))

(defun markdown-md-escape-table-cell (text)
  (with-output-to-string (out)
    (loop for index below (length text)
          for char = (char text index)
          do (cond
               ((and (char= char #\|)
                     (or (zerop index)
                         (not (char= (char text (1- index)) #\\))))
                (write-string "\\|" out))
               (t (write-char char out))))))

(defun markdown-md-table-row (cells)
  (format nil "| ~{~a~^ | ~} |"
          (mapcar #'markdown-md-escape-table-cell cells)))

(defun markdown-md-table-separator (aligns)
  (format nil "| ~{~a~^ | ~} |"
          (mapcar (lambda (align)
                    (ecase align
                      (:left ":---")
                      (:center ":---:")
                      (:right "---:")))
                  aligns)))

(defun markdown-md-serialize-table (block)
  (with-output-to-string (out)
    (format out "~a~%~a" (markdown-md-table-row (getf block :header))
            (markdown-md-table-separator (getf block :aligns)))
    (dolist (row (getf block :rows))
      (format out "~%~a" (markdown-md-table-row row)))))

(defun %unbalanced-strong-marker-p (text)
  "T when TEXT has an odd number of `**` or `__` markers.

The parser is line based, so a strong span that crosses a soft line break leaves
one marker on each line and no :BOLD run.  Rebuilding would escape the marker and
change rendering; callers preserve the source line/block instead."
  (flet ((odd-p (needle)
           (let ((count 0) (start 0))
             (loop for pos = (search needle text :start2 start)
                   while pos
                   do (incf count) (setf start (+ pos 2)))
             (oddp count))))
    (and text (or (odd-p "**") (odd-p "__")))))

(defun markdown-md-serialize-block (block &key (prefer-source t))
  (or (and prefer-source
           (not (getf block :edited))
           (getf block :source))
      ;; 跨行 **bold**：解析器按行切，runs 里没有 :bold，源码还带字面 **；
      ;; 重建会把它转义成 \*\*，改变渲染。保留该块源码，与 tree canonical 的
      ;; %LINE-PRESERVE-RAW-P 同一策略。
      (let ((source (getf block :source)))
        (and source
             (%unbalanced-strong-marker-p source)
             (string-right-trim '(#\Newline #\Return) source)))
      (markdown-md-serialize-block-canonical block
                                         :preserve-source prefer-source)))

(defun markdown-md-serialize-block-canonical (block &key preserve-source)
  (case (getf block :kind)
    (:blank "")
    (:rule "---")
    (:text (markdown-md-serialize-runs (getf block :runs)
                                   :preserve-source preserve-source))
    (:heading
     (format nil "~a ~a"
             (make-string (getf block :level) :initial-element #\#)
             (markdown-md-serialize-runs (getf block :runs)
                                      :preserve-source preserve-source)))
    (:bullet
     (format nil "~a- ~a"
             (make-string (or (getf block :indent) 0) :initial-element #\Space)
             (markdown-md-serialize-runs (getf block :runs)
                                      :preserve-source preserve-source)))
    (:numbered
     (format nil "~a~a ~a"
             (make-string (or (getf block :indent) 0) :initial-element #\Space)
             (getf block :marker)
             (markdown-md-serialize-runs (getf block :runs)
                                      :preserve-source preserve-source)))
    (:quote
     ;; 合并后的引用可能含多个换行；每一行都要有 `> `，不能只在第一行前加。
     (let ((body (markdown-md-serialize-runs (getf block :runs)
                                             :preserve-source preserve-source)))
       (with-output-to-string (out)
         (loop with start = 0
               for end = (position #\Newline body :start start)
               do (write-string "> " out)
                  (write-string (subseq body start (or end (length body))) out)
               while end
               do (terpri out)
                  (setf start (1+ end))))))
    (:task
     (format nil "~a~a [~a] ~a"
             (make-string (or (getf block :indent) 0) :initial-element #\Space)
             (or (getf block :marker) "-")
             (if (getf block :checked) "x" " ")
             (markdown-md-serialize-runs (getf block :runs)
                                     :preserve-source preserve-source)))
    (:html (format nil "~{~a~^~%~}" (getf block :text)))
    (:unknown (or (getf block :source)
                  (format nil "~{~a~^~%~}" (getf block :text))))
    (:math-block
     (if (getf block :multiline)
         (format nil "$$~%~a~%$$" (getf block :text))
         (format nil "$$~a$$" (getf block :text))))
    (:table (markdown-md-serialize-table block))
    (:link-definition
     (format nil "[~a]: ~a~@[ \"~a\"~]"
             (getf block :id) (getf block :url) (getf block :title)))
    (:code (getf block :text))
    (:indented-code
     (with-output-to-string (out)
       (loop for line in (getf block :text)
             for first = t then nil
             do (unless first (terpri out))
                (unless (zerop (length line)) (write-string "    " out))
                (write-string line out))))
    (t (markdown-md-serialize-runs (getf block :runs)
                               :preserve-source preserve-source))))

(defun markdown-serialize-blocks (blocks &key (prefer-source t))
  "Serialize BLOCKS back to Markdown, grouping consecutive :CODE lines into one fence."
  (let ((text
          (with-output-to-string (out)
            (loop with remaining = (copy-list blocks)
                  while remaining
                  for block = (pop remaining)
                  do (if (eq (getf block :kind) :code)
                         (let ((language (getf block :language))
                               (lines (list (getf block :text))))
                           (loop while (and remaining
                                            (eq (getf (first remaining) :kind)
                                                :code))
                                 do (push (getf (pop remaining) :text) lines))
                           (format out "```~@[~a~]~%~{~a~%~}```~%"
                                   language (nreverse lines)))
                         (format out "~a~%"
                                 (markdown-md-serialize-block
                                  block :prefer-source prefer-source)))))))
    (string-right-trim '(#\Newline) text)))
