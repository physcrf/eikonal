;;; 视觉复现截图：把聊天/文档场景离屏渲染成 PNG，用眼睛看。
;;;
;;; 为什么要有这个：eikonal 的 bug 大多是像素级的（气泡撑起来、光标画在行首、代码被
;;; 切成两张空卡），审计只能把它们翻译成「数某种颜色的像素」这类间接断言 —— 断言的
;;; 绿不等于用户看到的那个东西没了。这里直接出图，修之前跑一次、修之后再跑一次，
;;; 两张图并排一看就知道有没有真的修好。
;;;
;;;   ./dev/repro-shot                     # 所有场景 -> dev/.repro/*.png
;;;   ./dev/repro-shot caret               # 只跑名字里带 caret 的
;;;   ./dev/repro-shot --list              # 列出场景
;;;   ./dev/repro-shot -o /tmp/before      # 指定输出目录（方便做前后对比）
;;;
;;; 场景都在 *SCENARIOS* 里，加一条就是加一个函数：返回 document 和绘制参数。
(cl:in-package #:cl-user)

(load (merge-pathnames "bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defparameter *out-dir*
  (or (uiop:getenv "EIKONAL_REPRO_OUT")
      (namestring (merge-pathnames "../.repro/" *load-truename*))))
(defparameter *only*
  (let ((raw (uiop:getenv "EIKONAL_REPRO_ONLY")))
    (and raw (plusp (length raw))
         (remove "" (uiop:split-string raw :separator " ") :test #'string=))))
(defparameter *width* 760)
(defparameter *height* 520)
(defparameter *family* nil
  "场景要求的正文字族（:prose 时用比例 profile）；NIL 用 document-surface 默认。")

(defvar *rendered-document-p* nil
  "上一次 RENDER 实际拿到的 DOCUMENT-P。

RF1.1：document-p 曾被 `multiple-value-bind` 收下却忘了传给 RENDER，19 张基线里
doc-* 仍按聊天段落样式排。渲染时记下实参，MAIN 里和场景声明比对，防止「参数加了、
调用点忘了」再次发生。")

;;; ---------------------------------------------------------------------------
;;; 画：与 document-surface 的绘制顺序一致（气泡底 -> 卡 -> 表格框 -> 正文 -> 时间/动作）
;;; ---------------------------------------------------------------------------

(defun dump-layout (document layout)
  "把每一行的 y/高度/首节点/角色/文本打到 stdout —— 图看着不对时先看坐标。"
  (format t "~&@@@ 版面：~d 行，总高 ~,1f~%"
          (length (eikonal.typesetting:layout-lines layout))
          (eikonal.typesetting:layout-height layout))
  (loop for line across (eikonal.typesetting:layout-lines layout)
        for index from 0
        for box = (first-text-box-of line)
        do (format t "@@@ ~2d y=~6,1f h=~5,1f node=~3d role=~s ~s~%"
                   index
                   (eikonal.typesetting:line-box-y line)
                   (eikonal.typesetting:box-height line)
                   (eikonal.typesetting:line-box-node-first line)
                   (line-role document line)
                   (let ((string (and box (eikonal.typesetting:text-box-string box))))
                     (and string (subseq string 0 (min 24 (length string))))))))

(defun line-role (document line)
  (let ((index (eikonal.typesetting:line-box-node-first line)))
    (and (< index (eikonal.document:document-node-count document))
         (getf (eikonal.document:node-attributes
                (eikonal.document:document-node-at document index))
               :role))))

(defun first-text-box-of (line)
  (find-if #'eikonal.typesetting:text-box-p (eikonal.typesetting:line-box-boxes line)))

(defun caret-position (document layout mode)
  "MODE 对应的文档位置：:USER-START = 第一条用户消息那一行的第一个字符。"
  (ecase mode
    (:user-start
     (let* ((lines (coerce (eikonal.typesetting:layout-lines layout) 'list))
            (user-line (find :user lines
                             :key (lambda (line) (line-role document line))))
            (box (and user-line (first-text-box-of user-line))))
       (and box (eikonal.document:make-document-position
                 (eikonal.typesetting:text-box-node-index box)
                 (eikonal.typesetting:text-box-start box)))))))

(defun draw-caret-marker (stream document layout draw-y mode)
  "洋红色竖条 + 上下两条短横，标出光标块会画在哪（真正的光标块是实心方块+反白字）。"
  (let ((position (caret-position document layout mode)))
    (when position
      (multiple-value-bind (x y ascent descent)
          (eikonal.typesetting:layout-caret layout position)
        (when (and x y)
          (let* ((left (+ 12 x))
                 (top (+ draw-y y))
                 (bottom (+ top ascent descent))
                 (ink (eikonal.clim:make-rgb-color 1.0 0.0 1.0)))
            (eikonal.clim:draw-rectangle* stream left top (+ left 3) bottom
                                          :filled t :ink ink)
            (eikonal.clim:draw-line* stream (- left 6) top (+ left 6) top
                                      :ink ink :line-thickness 1)
            (eikonal.clim:draw-line* stream (- left 6) bottom (+ left 6) bottom
                                      :ink ink :line-thickness 1)
            (format t "~&@@@ caret x=~,1f y=~,1f（行盒 x=~,1f）~%"
                    x y
                    (or (eikonal.typesetting:box-x
                         (eikonal.typesetting:layout-line-at-y layout y))
                        0))))))))

(defun render (document &key caret-mode document-p)
  "把 DOCUMENT 渲染成 pattern；CARET-MODE 为 :USER-START 时额外标出光标位置。

DOCUMENT-P 为真时按**真实 document surface** 排：文档段落样式、document 的
base context 与主题前景/背景；聊天场景仍用 chat 段落样式（V0）。"
  (setf *rendered-document-p* (not (null document-p)))
  (let ((pattern nil)
        (layout nil)
        (paragraph-style (if document-p
                             #'eikonal.editor.surface:document-surface-default-paragraph-style
                             #'eikonal.editor.chat:chat-paragraph-style)))
    (setf pattern
          (eikonal.clim.extensions:with-output-to-drawing-stream
              (stream :raster :pattern :width *width* :height *height*)
            (let* ((background
                     (or (eikonal.theme:face-background-ink :default nil)
                         (eikonal.clim:make-rgb-color 1.0 1.0 1.0)))
                   (foreground
                     (or (eikonal.theme:face-ink :default :foreground nil)
                         (eikonal.clim:make-rgb-color 0.0 0.0 0.0))))
              ;; RASTER clear-area 用流的 medium 背景，但它在 body 之前就跑完了；
              ;; 这里先整幅铺主题底色，深色场景才不是白底黑字（V0）。
              (eikonal.clim:draw-rectangle* stream 0 0 *width* *height*
                                            :filled t :ink background)
              (setf (eikonal.clim:medium-background stream) background
                    (eikonal.clim:medium-foreground stream) foreground)
              (let* ((metrics (eikonal.editor.base:make-clim-metrics stream))
                     (eikonal.editor.surface:*document-surface-style-stream* stream)
                     (eikonal.editor.base::*font-size*
                       (let ((size (eikonal.clim:text-style-size
                                    (eikonal.clim:medium-text-style stream))))
                         (if (numberp size) size eikonal.editor.base::+base-font-size+)))
                     (eikonal.editor.surface:*document-surface-style-base-context*
                       (when document-p
                         (eikonal.typesetting.clim::make-render-context
                          :text-style (if *family*
                                    (eikonal.clim:make-text-style
                                     *family* :roman eikonal.editor.base::*font-size*)
                                    (eikonal.editor.surface:document-surface-base-text-style stream))
                          :ink foreground)))
                     (draw-y 12)
                     (content-width (- *width* 24))
                     (measure (and (eq *family* :prose)
                                   (eikonal.editor.surface:document-surface-measure-px)))
                     (layout-width (if (and measure (< measure content-width))
                                       measure
                                       content-width))
                     (draw-x (+ 12 (if (and measure (< measure content-width))
                                       (round (/ (- content-width layout-width) 2))
                                       0))))
                (setf layout
                      (let ((eikonal.typesetting:*line-leading-ratio*
                              (if (eq *family* :prose)
                                  (eikonal.editor.base::ui-prose-line-leading)
                                  (eikonal.editor.base::ui-line-leading))))
                        (eikonal.typesetting:typeset-document
                         document metrics :width layout-width
                         :style-context #'eikonal.editor.surface:document-surface-style-context
                         :paragraph-style paragraph-style)))
              ;; 版心场景只画排版层（块框自带代码卡/表格框）；聊天层按整窗宽排版，
              ;; 跟着平移会画出界，所以只在非版心场景跑。
              (if measure
                  (eikonal.editor.base:paint-typeset-layout
                   layout stream :x draw-x :y draw-y)
                  (eikonal.clim:with-translation (stream (- draw-x 12) 0)
                    (eikonal.editor.chat:chat-presentation-draw-user-bubbles
                     stream document layout draw-y 0 *height*)
                    (eikonal.editor.chat:chat-presentation-draw-code-cards
                     stream document layout draw-y 0 *height*)
                    (eikonal.editor.chat:chat-presentation-draw-table-frames
                     stream document layout draw-y 0 *height*)
                    (eikonal.editor.base:paint-typeset-layout
                     layout stream :x 12 :y draw-y)
                    (eikonal.editor.chat:chat-presentation-draw-times
                     stream document layout draw-y 0 *height*)
                    (eikonal.editor.chat:chat-presentation-draw-actions
                     stream document layout draw-y 0 *height*)))
                (when caret-mode
                  (draw-caret-marker stream document layout draw-y caret-mode))))))
      (values pattern layout)))

;;; ---------------------------------------------------------------------------
;;; 写文件：pattern -> PPM -> PNG（ImageMagick 的 convert；没有就留 PPM）
;;; ---------------------------------------------------------------------------

(defun write-ppm (pattern path)
  (let ((array (climi::pattern-array pattern))
        (width (climi::pattern-width pattern))
        (height (climi::pattern-height pattern)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :element-type '(unsigned-byte 8))
      (flet ((put-string (string)
               (map nil (lambda (character)
                          (write-byte (char-code character) out))
                    string)))
        (put-string (format nil "P6~%~a ~a~%255~%" width height))
        (dotimes (y height)
          (dotimes (x width)
            (let ((pixel (aref array y x)))
              (write-byte (ldb (byte 8 16) pixel) out)
              (write-byte (ldb (byte 8 8) pixel) out)
              (write-byte (ldb (byte 8 0) pixel) out))))))))

(defun save-pattern (pattern name)
  "存成 NAME.png；返回最终路径（没有 convert 时是 .ppm）。"
  (let* ((base (merge-pathnames (format nil "~a.ppm" name) *out-dir*))
         (png (merge-pathnames (format nil "~a.png" name) *out-dir*)))
    (write-ppm pattern base)
    ;; 有 ImageMagick 就顺手转成 PNG（PNG 才能被图片查看器/read_image 直接打开）。
    (handler-case
        (progn (uiop:run-program (list "convert" (namestring base) (namestring png))
                                 :output :string :error-output :string)
               (ignore-errors (delete-file base))
               png)
      (error ()
        (format t "~&@@@ 没有 convert，保留 PPM：~a~%" base)
        base))))

;;; ---------------------------------------------------------------------------
;;; 场景
;;; ---------------------------------------------------------------------------

(defparameter *scene-timestamp*
  (encode-universal-time 0 0 12 1 1 2026 0)
  "Fixed message time so consecutive renders do not differ in the clock text.")

(defun session-with (messages)
  "MESSAGES 是 ((角色 文本 [:kind K]) ...)；角色可以是 :USER 或 \"user\" 字符串。"
  (let ((session (eikonal.chat:make-chat-session)))
    (dolist (message messages)
      (destructuring-bind (role text &key kind) message
        (let ((role (if (keywordp role)
                        role
                        (intern (string-upcase role) :keyword))))
          (if kind
              (eikonal.chat:chat-append-message session role text :kind kind
                                                 :timestamp *scene-timestamp*)
              (eikonal.chat:chat-append-message session role text
                                                 :timestamp *scene-timestamp*)))))
    session))

(defun scenario-caret ()
  "用户消息右对齐，光标停在气泡里第一个字符 —— 修之前它会被画到行首空白里。"
  (values (eikonal.chat:chat-session-document
           (session-with '(("user" "你好，帮我看下这个气泡")
                           ("assistant" "好的，我先看看。")))
           :flat t)
          :user-start))

(defun scenario-live-block ()
  "流式回复还在写（live 块）：它那几行不能被算进用户消息的气泡。"
  (let ((session (session-with '(("user" "你好")
                                 ("assistant" "我在。")))))
    (eikonal.chat:chat-session-note-live-answer
     session (format nil "流式第一行~%第二行~%第三行"))
    (values (eikonal.chat:chat-session-document session :flat t) nil)))

(defun scenario-tail-blank ()
  "刚发出去、回复还没到：消息正文本身以一串空行结尾，气泡不能拉到视口底部。"
  (values (eikonal.chat:chat-session-document
           (session-with (list (list "user" (format nil "问一句~%~%~%~%~%"))))
           :flat t)
          nil))

(defun scenario-fence ()
  "四个反引号开的代码块里还有一个三反引号块：只能出一个卡，不能切成两张空卡。"
  (values (eikonal.chat:chat-session-document
           (session-with
            (list (list "user" "这段代码怎么改？")
                  (list "assistant"
                        (format nil "这样：~%~%````markdown~%```lisp~%(defun foo (x)~%  (+ x 1))~%```~%````~%~%改好了。"))))
           :flat t)
          nil))

(defun scenario-bubble-summary ()
  "用户说完、回复从过程串开始，最后再落一段正文。

修之前气泡只按「文字下沿」算，总账那行从文字下沿 +4px 起排，正好压在蓝框下沿上
（用户 2026-11-04 报「已完成…用时 3014 秒和气泡有重合部分」）。收尾那段正文是看总账
行**下面**的间距：它只该留过程间距，不留一整个消息间距（用户 2026-11-04 报「已完成那
一行和下面内容之间的空行去掉」）。"
  (let ((session (session-with '(("user" "帮我看下这个文件。")))))
    (eikonal.chat:chat-append-message session :assistant "先读一下。" :kind :reasoning
                                      :duration 1.2 :timestamp *scene-timestamp*)
    (eikonal.chat:chat-append-message session :assistant "{}" :kind :tool-call
                                      :tool-name "bash" :duration 0.4
                                      :timestamp *scene-timestamp*)
    (eikonal.chat:chat-append-message session :assistant "a.txt" :kind :tool-result
                                      :tool-name "bash" :duration 2.0
                                      :timestamp *scene-timestamp*)
    (eikonal.chat:chat-append-message session :assistant "改好了。"
                                      :timestamp *scene-timestamp*)
    (values (eikonal.chat:chat-session-document session :flat t) nil)))

(defun scenario-inline-code ()
  "连续几行都有行内代码：chip 不能顶满行高、和上一行的灰底贴在一起，四角要圆。"
  (values (eikonal.chat:chat-session-document
           (session-with
            (list (list "user" "现在在哪个分支？")
                  (list "assistant"
                        (format nil "当前在 `origin/master`，本地 `master` 已同步。~%上一行也有 `f079f4f`，灰色 chip 不要贴在一起。"))))
           :flat t)
          nil))

;;; --- T0: the fixed visual scenes ------------------------------------------
;;;
;;; Each new scene returns (VALUES DOCUMENT CARET-MODE THEMES WIDTH); existing
;;; scenes return two values, so this stays additive.

(defun markdown-scene (text &key (themes '(:eikonal-light)) width)
  ;; A tree document from the markdown parser: headings/code/table blocks are
  ;; real document blocks, so the scene tests the typesetter, not a flattened
  ;; chat transcript.  The fifth value marks it as a document scene (V0):
  ;; it uses the document paragraph style, not `chat-paragraph-style`.
  (values (eikonal.markdown:make-markdown-tree-document text)
          nil themes width :document))

(defun scenario-isearch-hit ()
  "C-s 命中的像素证据：`(:face :isearch)` 必须画出一块背景（V1）。
This scene is a plain text buffer, so it exercises the buffer decoration
projection exactly like isearch does."
  (let ((buffer (eikonal.base:make-text-buffer-from-string
                 "alpha beta gamma")))
    (eikonal.base:add-decoration buffer 0 6 0 10
                                 (list :face :isearch :tag :isearch))
    (values buffer nil '(:eikonal-light) nil :document)))

(defun scenario-lisp-font-lock ()
  "字体锁高亮的像素证据：注释/字符串用 `(:face :lisp-comment|:lisp-string)`（V1）。"
  (let ((buffer (eikonal.base:make-text-buffer-from-string
                 (format nil ";; a comment~%(defun add (a b) \"doc\" (+ a b))"))))
    (eikonal.lisp-mode:font-lock-buffer buffer)
    (values buffer nil '(:eikonal-light) nil :document)))

(defun scenario-chat-user ()
  (values (eikonal.chat:chat-session-document
           (session-with '(("user" "帮我把这一段改成中文，并保留原来的列表。")
                           ("assistant" "可以。第一行是标题，下面两条是列表。")))
           :flat t)
          nil '(:eikonal-light :eikonal-chat-dsh) nil))

(defun scenario-chat-code ()
  (values (eikonal.chat:chat-session-document
           (session-with
            (list (list "assistant"
                        (format nil "这样改：~%~%```lisp~%(defun add (a b) ; comment~%  \"str\" (+ a b))~%```~%~%函数只做加法。"))))
           :flat t)
          nil '(:eikonal-light :eikonal-chat-dsh) nil))

(defun scenario-chat-table ()
  (markdown-scene
   (format nil "对比一下：~%~%| 方案 | 延迟 | 代价 |~%|---|---:|---|~%| COW | 99ms | 内存 |~%| gap buffer | ? | 实现 |~%~%还没定。")
   :themes '(:eikonal-light :eikonal-chat-dsh)))

(defun scenario-chat-error ()
  (let ((session (session-with '(("user" "保存一下这个文件。")))))
    (eikonal.chat:chat-append-message
     session :assistant "保存失败：磁盘只读。原文件没有改动。" :kind :error :error-p t
     :timestamp *scene-timestamp*)
    (values (eikonal.chat:chat-session-document session :flat t)
            nil '(:eikonal-light :eikonal-chat-dsh) nil)))

(defun scenario-doc-heading ()
  (markdown-scene
   (format nil "# 一级标题~%## 二级标题~%### 三级标题~%~%正文第一段，用来比较标题阶梯和段间距。~%~%正文第二段。")))

(defparameter +doc-prose-text+
  (format nil "# 一级标题 Heading~%## 二级标题 Heading~%### 三级标题 Heading~%~%The quick brown fox jumps over the lazy dog. 中英混排 iiIImmMM 123.~%~%iiiiiiii mmmmmmmm 比例字体里 i 窄 m 宽；等宽字体里两者一样宽。 *斜体 emphasis* 与 **粗体 strong**。~%~%正文第二段：比例字体下拉丁更窄，中文仍是全宽。The quick brown fox jumps over the lazy dog, again and again, to force this paragraph to wrap across several lines so the prose line-leading is visible next to the monospace control.~%~%```python~%print(42); x = 1~%```"))

(defun scenario-doc-prose-fix ()
  "GM1.1 对照：同一份文档，等宽正文。"
  (values (eikonal.markdown:make-markdown-tree-document +doc-prose-text+)
          nil '(:eikonal-light) nil :document nil))

(defun scenario-doc-prose ()
  "GM1.1：同一份文档，比例正文（:prose profile）。"
  (values (eikonal.markdown:make-markdown-tree-document +doc-prose-text+)
          nil '(:eikonal-light) nil :document :prose))

(defun scenario-doc-math ()
  ;; The chat/document pipeline here treats $...$ as text; this scene still
  ;; pins the line height and the surrounding paragraph until math is wired in.
  (markdown-scene
   (format nil "行内公式 E = mc² 与 `code` 混排。~%~%display：~%~%    ∫ f(x) dx = F(b) - F(a)~%~%编号 (1) 先占位。")))

(defun scenario-doc-media ()
  (markdown-scene
   (format nil "## 图片、表格与代码~%~%图 1：一个占位图片说明。~%~%| 项 | 值 |~%|---|---|~%| 行 | 3 |~%~%```python~%print(\"hello\")~%```")))

(defun scenario-doc-narrow ()
  (markdown-scene
   (format nil "# 窄窗中文~%~%这是一段很长的中文，用来检查 720px 下的折行、标点和行高是否稳定。~%~%`inline` 与 E=mc² 混排。")
   :themes '(:eikonal-light) :width 720))

(defun scenario-dark-chat ()
  (values (eikonal.chat:chat-session-document
           (session-with '(("user" "深色下气泡和代码卡还分得开吗？")
                           ("assistant" "分开。背景和边框是主题数据。")))
           :flat t)
          nil '(:eikonal-dark :eikonal-chat-dsh) nil))

(defun scenario-dark-doc ()
  (markdown-scene
   (format nil "# 深色标题~%## 二级~%~%正文在深色背景上的对比度。")
   :themes '(:eikonal-dark)))


(defun question-choice-scene (question labels &key (index 0) chosen
                                           (themes '(:eikonal-light)))
  "用真实的 QUESTION-CHOICE-ROWS 出一个选择框场景（GM1.2）。"
  (let* ((choice (eikonal.editor.base::%make-question-choice question labels)))
    (setf (eikonal.editor.chat:question-choice-index choice) index
          (eikonal.editor.chat:question-choice-chosen choice) chosen)
    (let* ((rows (eikonal.editor.chat:question-choice-rows choice))
           (block (eikonal.editor.chat:question-choice-card-nodes rows))
           (document (eikonal.document:make-simple-document :nodes (list block))))
      (values document nil themes nil :document))))

(defun scenario-question-choice ()
  "选择框：单选、第一项带 `（推荐）`、每项都有说明。"
  (let* ((options (vector (list :label "面（推荐）"
                                :description "汤面，热的，带一点辣。")
                          (list :label "饭"
                                :description "盖浇饭，配一碗汤。")
                          (list :label "饺子"
                                :description "现包的，大概要等十分钟。")))
         (question (list :header "午饭" :question "午饭吃什么？"
                         :options options :total 1 :progress 1)))
    (question-choice-scene question
                           (map 'list (lambda (option) (getf option :label))
                                options))))

(defun scenario-question-choice-multi ()
  "选择框：多选、推荐项预勾选、复选框。"
  (let* ((options (vector (list :label "写测试（推荐）"
                                :description "纯层断言，秒级。")
                          (list :label "改文档"
                                :description "把行为写进 status。")
                          (list :label "跑一次窗口"
                                :description "在 ./run.sh 里手点。")))
         (question (list :header "收尾" :question "这一窗收尾还要做什么？"
                         :options options :multi-select t
                         :total 1 :progress 1)))
    (question-choice-scene question
                           (map 'list (lambda (option) (getf option :label))
                                options)
                           :chosen '(0))))

(defun scenario-dark-question-choice ()
  "选择框：深色主题下的选中 pill / 徽标 / 推荐 chip。"
  (let* ((options (vector (list :label "面（推荐）"
                                :description "汤面，热的，带一点辣。")
                          (list :label "饭"
                                :description "盖浇饭，配一碗汤。")))
         (question (list :header "午饭" :question "午饭吃什么？"
                         :options options :total 1 :progress 1)))
    (question-choice-scene question
                           (map 'list (lambda (option) (getf option :label))
                                options)
                           :themes '(:eikonal-dark))))

(defparameter *scenarios*
  '(("caret" . scenario-caret)
    ("live-block" . scenario-live-block)
    ("tail-blank" . scenario-tail-blank)
    ("fence" . scenario-fence)
    ("bubble-summary" . scenario-bubble-summary)
    ("inline-code" . scenario-inline-code)
    ;; T0 的十个固定场景（可加不可减）。
    ("chat-user" . scenario-chat-user)
    ("chat-code" . scenario-chat-code)
    ("chat-table" . scenario-chat-table)
    ("chat-error" . scenario-chat-error)
    ("doc-heading" . scenario-doc-heading)
    ("doc-prose-fix" . scenario-doc-prose-fix)
    ("doc-prose" . scenario-doc-prose)
    ("doc-math" . scenario-doc-math)
    ("doc-media" . scenario-doc-media)
    ("doc-narrow" . scenario-doc-narrow)
    ("dark-chat" . scenario-dark-chat)
    ("dark-doc" . scenario-dark-doc)
    ;; V0：V1 的两个最小像素场景。
    ("isearch-hit" . scenario-isearch-hit)
    ("lisp-font-lock" . scenario-lisp-font-lock)
    ("question-choice" . scenario-question-choice)
    ("question-choice-multi" . scenario-question-choice-multi)
    ("dark-question-choice" . scenario-dark-question-choice))
  "场景名 -> 函数；函数返回 (values document caret-mode)。")

;;; ---------------------------------------------------------------------------
;;; 入口
;;; ---------------------------------------------------------------------------

(defun wanted-p (name)
  (or (null *only*)
      (some (lambda (pattern) (search pattern name :test #'char-equal)) *only*)))

(defun dump-p ()
  (and (uiop:getenv "EIKONAL_REPRO_DUMP")
       (plusp (length (uiop:getenv "EIKONAL_REPRO_DUMP")))))

(defun main ()
  (ensure-directories-exist (merge-pathnames "x" *out-dir*))
  (when (equal *only* '("__list__"))
    (format t "~&@@@ 场景：~{~a~^ ~}~%" (mapcar #'car *scenarios*))
    (uiop:quit 0))
  (eikonal.theme:load-theme :eikonal-light)
  (eikonal.theme:load-theme :eikonal-chat-dsh)
  (let ((written 0)
        (*self-check-failures* 0))
    (loop for (name . function) in *scenarios*
          when (wanted-p name)
            do (multiple-value-bind (document caret-mode themes width document-p family)
                   (funcall function)
                 (dolist (theme themes)
                   (ignore-errors (eikonal.theme:load-theme theme)))
                 (let ((*width* (or width *width*))
                       (*family* family))
                   (multiple-value-bind (pattern layout)
                       (render document :caret-mode caret-mode
                               :document-p document-p)
                     (declare (ignore layout))
                     (unless (eq (not (null document-p))
                                 *rendered-document-p*)
                       (format t "~&@@@ 失败 ~a：场景声明 document-p=~s，渲染收到 ~s~%"
                               name document-p *rendered-document-p*)
                       (incf *self-check-failures*))
                     (when (dump-p) (dump-layout document layout))
                     (let ((path (save-pattern pattern name)))
                       (incf written)
                       (format t "~&@@@ repro-shot: ~a -> ~a~%" name path))))))
    (format t "~&@@@ 共 ~d 张，目录 ~a~%" written (namestring *out-dir*))
    (when (plusp *self-check-failures*)
      (format t "~&@@@ document-p 自检失败 ~d 个场景~%" *self-check-failures*))
    (uiop:quit (cond ((plusp *self-check-failures*) 3)
                     ((plusp written) 0)
                     (t 2)))))

(main)
