;;; 对话 surface：构造、切换、滚动到底、刷新与跟随。
;;; 窗格类见 CHAT.LISP。
(cl:in-package #:eikonal.editor.chat)

;; CHAT-STATUS.LISP / CHAT-COMMANDS.LISP 在本文件之后加载；回到底部这条命令要顺带
;; 刷新底下那行状态，这里先声明签名，免得编译期报未定义。
(declaim (ftype (function (t) t) eikonal.editor.chat:refresh-chat-status))

;;; ---------------------------------------------------------------------------
;;; 主聊天面板的 document surface 桥（Phase G）
;;; ---------------------------------------------------------------------------

(defclass chat-transcript-surface-pane (eikonal.editor.surface:document-surface-pane)
  ((follow-bottom-p :initform t :accessor chat-transcript-surface-follow-p)
   ;; **底边只画整行**：转录区下面直接是状态行，压进下沿的半行会被窗格裁掉、只剩顶上
   ;; 几像素 —— 看上去就是「末行下面一条很细的残线」（用户 2026-10-26 报过一次，
   ;; 2026-11-04 又见）。见 PAINT-TYPESET-LAYOUT 的 WHOLE-LINES。
   (whole-lines-p :initform t))
  ;; CG3.2 起只有 record 一条路径（6144 截断与旧绘制路径已删）；消息的 presentation
  ;; 由 PRESENT-INLINE-OBJECT 记录。
  (:documentation
   "主聊天面板里显示只读聊天 document 的 surface 窗格。

它和独立聊天 document 窗口共用 document 投影；P5.1B/1C 之后它是主聊天面板的
唯一转录视图，空对话时显示品牌组合占位（旧自绘窗格已删除）。"))

;;; ---------------------------------------------------------------------------
;;; 空对话的品牌占位
;;; ---------------------------------------------------------------------------
;;;
;;; 直接打开 eikonal 时还没有消息；对话区不应该是一片空白。这里画竖排品牌组合
;;; （波形在上，下面是 wordmark、tagline、技术行）。品牌资产以 SVG 源为准，
;;; 按当前窗格的实际显示宽度栅格化，避免缩放位图造成锯齿。
;;; 默认主题是浅色，因此默认走浅色版；有消息后 display 正常走文档投影，占位自动消失。

(defconstant +chat-empty-logo-svg-width+ 560)
(defconstant +chat-empty-logo-svg-height+ 540)

(defvar *chat-empty-logo-svg-patterns* (make-hash-table :test #'equal)
  "SVG 按显示宽度栅格化的缓存：(:DARK / :LIGHT . WIDTH) → pattern 或 :MISSING。")

(defun %chat-empty-image-symbol (name)
  ;; EIKONAL.IMAGE 在 EIKONAL.EDITOR 之后加载；读入期不引它的包，开窗时它已在。
  (let ((package (find-package "EIKONAL.IMAGE")))
    (and package (find-symbol name package))))

(defun chat-empty-logo-svg-path (dark-p)
  (with-noted-errors ()
    (let* ((relative (if dark-p
                         "chat/assets/eikonal-empty-dark.svg"
                         "chat/assets/eikonal-empty-light.svg"))
           (path (asdf:system-relative-pathname "eikonal.editor" relative)))
      (and path (probe-file path)))))

(defun chat-empty-logo-svg-pattern (dark-p target-width)
  "把当前主题的 SVG 栅格化到 TARGET-WIDTH 像素；失败给 NIL。"
  (let* ((theme-key (if dark-p :dark :light))
         (width (round target-width))
         (key (cons theme-key width))
         (cached (gethash key *chat-empty-logo-svg-patterns*)))
    (if cached
        (unless (eq cached :missing) cached)
        (let* ((path (chat-empty-logo-svg-path dark-p))
               (pattern (and path
                             (let ((function (%chat-empty-image-symbol "SVG-PATTERN")))
                               (and function
                                    (handler-case
                                        (funcall function path width)
                                      (error () nil)))))))
          (when (> (hash-table-count *chat-empty-logo-svg-patterns*) 16)
            (clrhash *chat-empty-logo-svg-patterns*))
          (setf (gethash key *chat-empty-logo-svg-patterns*)
                (or pattern :missing))
          pattern))))

(defun chat-transcript-empty-p (frame)
  "当前聊天面板是不是「还没有消息」（含完全没有会话）。"
  (let ((session (and (typep frame 'eikonal) (frame-chat-session frame))))
    (or (null session)
        (null (eikonal.chat:chat-session-messages session)))))

(defun chat-draw-empty-logo (pane)
  "把竖排品牌组合居中画在 PANE 里；SVG 按当前显示宽度栅格化。"
  (let* ((pane-width (or (with-noted-errors ()
                           (eikonal.clim:bounding-rectangle-width pane))
                         0))
         (pane-height (or (with-noted-errors ()
                            (eikonal.clim:bounding-rectangle-height pane))
                          0)))
    (when (and (plusp pane-width) (plusp pane-height))
      (let* ((max-width (min (* 600 *ui-scale*)
                             (* pane-width 0.72)))
             (max-height (min (* 600 *ui-scale*)
                              (* pane-height 0.55)))
             (svg-width (max 1
                             (round (min max-width
                                         (* max-height
                                            (/ +chat-empty-logo-svg-width+
                                               +chat-empty-logo-svg-height+))))))
             (pattern (chat-empty-logo-svg-pattern
                       (eq eikonal.theme:*theme-display-background* :dark)
                       svg-width)))
        (when pattern
          (let ((pattern-width (eikonal.clim:pattern-width pattern))
                (pattern-height (eikonal.clim:pattern-height pattern)))
            (when (and (plusp pattern-width) (plusp pattern-height))
              (eikonal.clim:draw-pattern*
               pane pattern
               (round (/ (- pane-width pattern-width) 2))
               (round (/ (- pane-height pattern-height) 2))))))))))

(defmethod eikonal.clim:compose-space ((pane chat-transcript-surface-pane)
                                       &key width height)
  "聊天 surface 的尺寸跟着 viewport，而不是按输出历史长高。"
  (multiple-value-bind (current-width current-height)
      (eikonal.clim:bounding-rectangle-size pane)
    (let* ((width (or width
                      (and (realp current-width) (plusp current-width) current-width)
                      *window-width*))
           (height (or height
                       (and (realp current-height) (plusp current-height) current-height)
                       *chat-scroll-height*)))
      (eikonal.clim:make-space-requirement
       :width width :min-width 1 :max-width eikonal.clim:+fill+
       :height height :min-height 1 :max-height height))))

(defmethod eikonal.clim:resize-sheet ((pane chat-transcript-surface-pane)
                                      width height)
  "聊天 surface 的 region 钉在 (0,0)-(WIDTH,HEIGHT)。"
  (setf (eikonal.clim:sheet-region pane)
        (eikonal.clim:make-rectangle* 0 0 width height)))

(defun chat-meta-ink ()
  "次要信息的墨色：主题 `shadow` face；没有主题就一个中灰。

「已折叠，Tab 展开」这类提示是**附属信息**，和正文一个颜色会让人以为那也是回答的一部分。
占位提示（`发消息…`）一直用的就是这个 face，这里复用同一条来源。"
  (or (with-noted-errors () (eikonal.theme:face-ink :shadow :foreground nil))
      (eikonal.clim:make-gray-color 0.55)))

(defun chat-fit-process-summary (pane message text)
  "把过程行的摘要压到 PANE 这一行里：量**这一串字**有多宽，放不下就在边界上补省略号。

  不能按「字数 = 剩余像素 / 一个字符宽」算：中英文混排时汉字是两格，按 ASCII 宽去算会
  长出一倍，整行折到第二行去。这里直接量宽度（二分找最长放得下的前缀），标题那一截
  （图标 + 「思考」 + 耗时）先让出来。

  **PANE 没接在布局里就原样返回 TEXT**：聊天列收起时整列被摘下窗格树（见
  DETACH-CHAT-COLUMN），`STREAM-STRING-WIDTH` 会报 `Sheet ... is not grafted`
  （用户 2026-11-21 在终端见过）。接回布局后的下一次刷新再截。"
  (if (not (and pane (eikonal.clim:sheet-grafted-p pane)))
      text
      (let ((available (with-noted-errors () (eikonal.editor.surface:document-surface-wrap-width pane))))
        (if (null available)
            text
            (let* ((width (lambda (string)
                            (or (with-noted-errors ()
                                  (eikonal.clim:stream-string-width pane string))
                                0)))
                   (live-timer (eikonal.chat:chat-message-live-timer-p message))
                   (timer-width (if live-timer
                                    (+ (or (chat-live-tool-timer-width pane) 0)
                                       (funcall width " "))
                                    0))
                   (prefix (format nil " ~a~@[  ~,1fs~] · "
                                   (eikonal.chat::chat-process-title message)
                                   (eikonal.chat:chat-message-duration message)))
                   ;; 图标与行尾留一点余量，免得最后一个字正好压到边界上。
                   (room (- available (funcall width prefix) timer-width 28)))
              (if (or (<= room 0) (<= (funcall width text) room))
                  text
                  (let ((low 0) (high (length text)))
                    (loop while (< low high)
                          for middle = (ceiling (+ low high) 2)
                          do (if (<= (funcall width (subseq text 0 middle)) room)
                                 (setf low middle)
                                 (setf high (1- middle))))
                    (concatenate 'string (subseq text 0 (max 1 (1- low))) "…"))))))))

(defun chat-live-thinking-row-nodes (start)
  "投影里的临时「思考」行：表头 + 实时计时，正文在底部 CHAT-LIVE-PANE 里滚。

START 是实时思考开始的内核时间。这个行不写进会话消息表，所以不占消息下标；它只在
思考进行中出现在转录末尾；回答正文一开始流、或一步落成正式“思考”消息时随投影
一起消失。"
  (let ((message (eikonal.chat:make-chat-message
                  :assistant ""
                  :kind :reasoning
                  :live-start start)))
    (append (eikonal.chat:chat-process-header-nodes
             message :summary nil :collapsed t)
            (list (doc:make-line-break)
                  (doc:make-line-break)))))

(defun chat-session-document-for-display (session &key pane flat document extra-nodes
                                                    (live t) live-only live-thinking)
  "把「面板怎么看会话」这几个绑定套上再投影：折叠状态、次要信息墨色、摘要截断宽度。

**绑定只能有一处**：投影出来的节点把这些都烤进属性里（见 %MESSAGE-NODE-KEY），
两个入口（主面板、聊天 document 窗口）各绑一份迟早会漂。PANE 给了就按它的宽度截摘要。
LIVE / LIVE-ONLY 原样传给 `EIKONAL.CHAT:CHAT-SESSION-DOCUMENT`（主面板传 :LIVE NIL，
实时正文交给 CHAT-LIVE-PANE）。LIVE-THINKING 为真时，思考进行中再在末尾追加一条
带实时计时的“思考”占位行；正文不在转录里（见 CHAT-LIVE-THINKING-ROW-NODES）。"
  (let* ((editor-session
           (and pane (eikonal.editor.surface:document-surface-session pane)))
         (fold-state
           (and editor-session
                (eikonal.editor.base:block-fold-state editor-session)))
         (group-expanded-p
           (if fold-state
               ;; 普通 block-fold 状态：key 存在 = 折着。过程组的 key 是
               ;; (:BLOCK-ID <稳定组 key>)。
               (lambda (key)
                 (not (eikonal.fold:fold-expanded-p
                       fold-state (list :block-id key))))
               (lambda (key) (declare (ignore key)) nil))))
    (when editor-session
      (eikonal.editor.chat:sync-chat-process-group-folds session editor-session))
    (let ((eikonal.chat:*message-expanded-p*
            #'eikonal.editor.chat:chat-message-expanded-p)
          (eikonal.chat:*group-expanded-p* group-expanded-p)
          (eikonal.chat:*meta-ink* (chat-meta-ink))
          (eikonal.chat:*chat-transcript-running*
            (and session
                 (eq (eikonal.chat:chat-session-state session) :running)))
          ;; 投影不是编辑：它先删掉变过的那条消息的节点再补回来，中间那一下的「外部编辑
          ;; 夹取」会把转录区光标拽到那条消息开头（= 对话最上面）。见
          ;; EIKONAL.BASE:*CLAMP-SESSION-CARETS-P*。
          (eikonal.base::*clamp-session-carets-p* nil)
          (eikonal.chat:*process-summary-fitter*
            (and pane
                 (lambda (message text)
                   (chat-fit-process-summary pane message text)))))
      (let* ((reasoning-start
               (and live-thinking session
                    (eq (eikonal.chat:chat-session-state session) :running)
                    (eikonal.chat:chat-session-live-reasoning-start session)))
             (extra (if reasoning-start
                        (append extra-nodes
                                (chat-live-thinking-row-nodes reasoning-start))
                        extra-nodes)))
        (let ((projected
                (eikonal.chat:chat-session-document session
                                                    :flat flat :document document
                                                    :extra-nodes extra
                                                    :live live :live-only live-only)))
          (when editor-session
            (sync-chat-reference-folds projected editor-session))
          projected)))))

(defun chat-transcript-surface-document (frame)
  "主聊天 surface 要显示的 document：会话消息（**摊平**投影）+ 这一问的选择框。

摊平投影（`CHAT-SESSION-DOCUMENT :FLAT T`）让光标/选区/搜索落到字符上；消息归属由
`:MESSAGE` 属性反查（`CHAT-FLAT-MESSAGE-AT-POSITION`）。

**不含实时思考/回答的正文**（`:LIVE NIL`）：正文由聊天列里的 CHAT-LIVE-PANE 显示
（见 CHAT-LIVE-PANE.LISP）。留在转录 document 里的话，每片分片都会改 revision、整篇
重排 60~80ms，流式期间打字/移光标全排在它后面。思考进行中时转录末尾只追加一条
**带实时计时的“思考”占位行**（没有正文，正文仍在实时框里滚动），一步落成正式消息
就随投影一起消失。"
  (let* ((session (and (typep frame 'eikonal) (frame-chat-session frame)))
         (pane (and session (frame-chat-transcript-surface-pane frame)))
         (cached (and session
                      (eq session (frame-chat-transcript-document-session frame))
                      (frame-chat-transcript-document frame))))
    (when session
      ;; 折叠状态是界面记的（CHAT-MESSAGE-EXPANDED-P），投影必须问它 —— 否则
      ;; Tab 翻了状态，surface 上什么都不会变。
      (let ((document
              (chat-session-document-for-display
               session
               :pane pane
               :flat t
               :document cached
               :live nil
               :live-thinking t)))
        (setf (frame-chat-transcript-document frame) document
              (frame-chat-transcript-document-session frame) session)
        ;; 跟底 = 「视图贴最新一条」+「光标在末尾」。投影让文档在光标下面长出来时，光标
        ;; 自己不会跟着走：只压掉中间态的夹取（见 *CLAMP-SESSION-CARETS-P*）会让它每片
        ;; 分片往后退几个节点，攒够了一按方向键/一 ensure 可见，视图照样会被拽回上面
        ;; （2026-12-14 重启后实测：caret 126、文档末尾 130，follow 仍 T）。所以跟底时
        ;; 每次投影都把光标贴到新末尾；读者一滚轮/一移光标，FOLLOW 就关了，这里不再插手。
        (when (and pane document (chat-transcript-surface-follow-p pane))
          (let ((end (doc:document-end-position document))
                (caret (eikonal.editor.surface:document-surface-caret pane)))
            (when (and end (not (and caret (doc:position= end caret))))
              (eikonal.editor.surface:document-surface-apply-caret
               pane end :side nil :refresh :none :ensure nil))))
        document))))

(defun chat-surface-message-range (document message-index &key skip-group-header)
  "摊平投影里 MESSAGE-INDEX 那条消息的节点范围 `[first, last+1)`；找不到 NIL。

SKIP-GROUP-HEADER 为真时跳过打头的 `:GROUP-HEADER` 行（展开的过程串把总账抬头记在
**第一条**成员消息名下，翻那一条成员时光标该落在它自己那一行上，不跳回抬头）。"
  (let ((first nil) (last nil))
    (dotimes (index (doc:document-node-count document))
      (let* ((node (doc:document-node-at document index))
             (attributes (doc:node-attributes node)))
        (when (and (eql (getf attributes :message) message-index)
                   (not (and skip-group-header
                             (getf attributes :group-header))))
          (unless first (setf first index))
          (setf last index))))
    (when first
      (doc:make-document-range
       (doc:make-document-position first 0)
       (doc:make-document-position (1+ last) 0)))))

(defun chat-surface-message-at-caret (pane)
  "光标所在消息的下标（摊平投影）；不在消息上给 NIL。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (document (and session (base:session-document session)))
         (caret (and session (eikonal.editor.surface:document-surface-caret pane))))
    (when (and document caret)
      (eikonal.chat:chat-flat-message-at-position document caret))))

(defun make-chat-transcript-session (document)
  "聊天转录用的只读 session：视图 font profile 选 `CHAT-TRANSCRIPT-FONT-PROFILE`。

ATTACH（第一次接上）与 `CHAT-TRANSCRIPT-SURFACE-REFRESH`（document 身份变了时的
回落）两处共用。只改一处的话，刷新路径会再 `MAKE-READ-ONLY-SESSION` 造一个不带
profile 的 session，字体又回 :PROSE。"
  (let ((session (eikonal.editor.surface:make-read-only-session document)))
    (setf (base:view-font-profile (base:session-view-state session))
          (eikonal.editor.base:chat-transcript-font-profile))
    session))

(defun make-chat-transcript-surface-session (frame)
  "聊天会话 -> 主聊天 surface 的只读 session；没有会话给 NIL。

2026-12-08：显式把视图 profile 选成 `CHAT-TRANSCRIPT-FONT-PROFILE`（设了聊天族
是 :CHAT，否则 :PROSE）。只读 session 的 READ-ONLY-DOCUMENT-MODE 默认 :PROSE
（GM1.1a 给帮助/文档的比例正文），聊天转录也走它；聊天面板的族由
SET-CHAT-FONT-FAMILY 决定，不覆盖的话聊天正文永远走 :PROSE（Noto Sans），代码
run 也落回 :FIX。"
  (let* ((document (chat-transcript-surface-document frame))
         (session (and document (make-chat-transcript-session document))))
    (when session
      (eikonal.editor.chat:sync-chat-process-group-folds
       (frame-chat-session frame) session))
    (when (and session document)
      (sync-chat-reference-folds document session))
    session))

(defun make-chat-transcript-surface-pane (frame)
  "造（或复用）主聊天面板的 surface 窗格；**不需要会话**（空对话时显示品牌占位）。"
  (or (frame-chat-transcript-surface-pane frame)
      (let ((pane (eikonal.clim:make-pane
                   'chat-transcript-surface-pane
                   :display-function 'eikonal.editor.surface:document-surface-display
                   :text-style *chat-text-style*
                   ;; 宽度必须给具体值：+FILL+ 放进 SCROLLING 会变成 1e18。
                   :width *window-width*
                   :max-width *window-width*
                   :min-width *window-width*
                   :height *chat-scroll-height*
                   :max-height *chat-scroll-height*
                   :min-height *chat-scroll-height*)))
        ;; 主题化的聊天外观：没有 presentation 时这些钩子什么都不画，窗格仍是
        ;; 通用 document surface（纯文本）。
        (setf (eikonal.editor.surface:document-surface-background-painter pane)
              #'eikonal.editor.chat:chat-presentation-paint-background
              (eikonal.editor.surface:document-surface-foreground-painter pane)
              #'eikonal.editor.chat:chat-presentation-paint-foreground
              (eikonal.editor.surface:document-surface-paragraph-style pane)
              #'eikonal.editor.chat:chat-paragraph-style
              ;; 表格已改成块节点（UD1 3.3）：表格外框/表头底色交给通用块框绘制，
              ;; 代码卡仍由聊天自己画。`:TABLE-ROW` 负责表头底色；`:QUOTE`/`:RULE`
              ;; 是 2026-11-16 GUI 审查后从摊平文本升级成块的两类（§3.1/§3.2）。
              (eikonal.editor.surface:document-surface-block-frame-kinds pane)
              '(:table :table-cell :table-row :quote :rule :card))
        (setf (frame-chat-transcript-surface-pane frame) pane)
        ;; 创建后再对齐一次：如果编辑区/窗口已经缩过，FRAME-CHAT-CONTENT-WIDTH
        ;; 才是当前聊天列宽；只靠 *WINDOW-WIDTH* 会在第一帧就按整窗排版。
        (sync-chat-transcript-surface-width
         frame (or (frame-chat-content-width frame) *window-width*))
        pane)))

(defun install-chat-transcript-pane (frame)
  "给 FRAME 造唯一的聊天转录区：surface 窗格 + 裁剪用 scroller，返回 scroller。

旧的自绘窗格（CHAT-TRANSCRIPT-BUFFER-PANE）已经不再创建：surface 从第一帧就是转录区，
空对话时显示品牌占位，有会话后由 MAYBE-ENABLE-CHAT-TRANSCRIPT-SURFACE 接上。"
  (or (frame-chat-buffer-scroller frame)
      (let* ((pane (make-chat-transcript-surface-pane frame))
             (scroller (eikonal.clim:scrolling
                           (:height *chat-scroll-height* :scroll-bar nil)
                         pane)))
        (setf (frame-chat-buffer-scroller frame) scroller)
        scroller)))

(defun attach-chat-transcript-session (frame)
  "把当前会话接到聊天 surface 上（没会话就只清掉 session）；返回 pane 或 NIL。

会话存在时把 surface 标记成 active（命令表/焦点按它选），光标放末尾并跟底。"
  (let* ((pane (make-chat-transcript-surface-pane frame))
         (document (chat-transcript-surface-document frame))
         (session (make-chat-transcript-surface-session frame)))
    (when pane
      (setf (eikonal.editor.surface:document-surface-session pane) session
            (frame-chat-transcript-surface-session frame) session)
      (when session
        (setf (chat-transcript-surface-follow-p pane) t
              (base:view-state-caret
               (base:session-view-state session))
              (doc:document-end-position document))))
    pane))
(defmethod eikonal.editor.surface:document-surface-view-scrolled ((pane chat-transcript-surface-pane))
  "读者自己翻页/滚轮/滚到顶底：离开底部就停跟底。

跟底时下一片流式刷新会把视图拽回底部 —— 翻页以前只改滚动量、不经过光标通知，于是
「按 PageUp 翻上去，下一步又回到底部」（用户 2026-11-16 报）。滚轮那条路本来就在
`CHAT-SURFACE-SCROLL-BY` 里停了跟底；翻页现在走这里。

**已经贴在底部就不动跟底**：End / 滚到底之后应该继续跟新消息，不该因为「用户滚过」
把跟底关掉。"
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (scroll (and state (base:view-state-scroll state)))
         (limit (eikonal.editor.surface:document-surface-scroll-limit pane)))
    (unless (and scroll limit (>= scroll (max 0 (1- limit))))
      (setf (chat-transcript-surface-follow-p pane) nil))))

(defun maybe-enable-chat-transcript-surface (frame)
  "主聊天面板有会话时把 surface 接上并标记 active；没有 scroller 时什么都不做。

旧的自绘转录窗格在 T8c-3③ 已经删除，surface 是唯一视图，所以这里没有「关掉开关就
退回旧窗格」的分支：不接 session 的结果只是品牌占位，不再是降级路径。"
  (when (and (typep frame 'eikonal)
             (frame-chat-session frame)
             (frame-chat-buffer-scroller frame))
    (unless (frame-chat-transcript-surface-active-p frame)
      ;; 调用方（REFRESH-CHAT-TRANSCRIPT）紧接着会自己整块刷新；这里只接 session，
      ;; 别把同一份内容画两遍（LP1.3：启动时那是 411ms 的白画）。
      (enable-chat-transcript-surface frame :refresh nil))))

(defun chat-surface-scroll-by (frame delta)
  "把聊天 surface 滚动 DELTA 像素（正 = 往新消息方向），返回是否滚动过。

没有 surface/session 时什么也不做。用户入口 `eikonal.editor.chat:chat-transcript-buffer-scroll-up/down`
用它；旧自绘窗格已删除，不再有第二条滚动路径。"
  (let ((pane (and (typep frame 'eikonal) (frame-chat-transcript-surface-pane frame))))
    (when (and pane (eikonal.editor.surface:document-surface-session pane))
      (setf (chat-transcript-surface-follow-p pane) nil)
      (eikonal.editor.surface:document-surface-scroll pane delta)
      t)))

(defun chat-transcript-surface-scroll-bottom (pane)
  "把聊天 surface 的滚动量放到内容底部（按已量出的 layout）。

  PANE 不在布局里时给 NIL：聊天列收起后整列被摘下窗格树，`DOCUMENT-SURFACE-LAYOUT`
  要走窗格的 medium，会报 `Sheet ... is not grafted`（用户 2026-11-21）。"
  (when (and pane (eikonal.clim:sheet-grafted-p pane))
    (let* ((layout (with-noted-errors () (eikonal.editor.surface:document-surface-layout pane)))
           (content (and layout (eikonal.editor.surface:document-surface-content-height-for layout pane)))
           (pane-height (or (with-noted-errors ()
                              (round (eikonal.clim:bounding-rectangle-height pane)))
                            0))
           ;; **取整**：CONTENT 是浮点，限位不取整就写成 11366.65 这种半像素滚动量，
           ;; 每行字落在非整数像素上，滚起来成片残影（2026-12-14 用户实测）。
           (limit (and content (round (max 0 (- content pane-height))))))
      (when limit
        (let* ((session (eikonal.editor.surface:document-surface-session pane))
               (state (and session (base:session-view-state session))))
          (when state
            (setf (base:view-state-scroll state) limit))))
      limit)))

(defun chat-scroll-transcript-to-bottom (frame)
  "把聊天面板回到最新一条（状态行 `↓` / `C-c C-e` / M-x 命令共用）。

把光标放到文档末尾、重新打开跟底，再把滚动量放到内容底部，最后重画并刷新状态行。
旧实现随 T8c-3 的旧自绘窗格一起被删掉（`cc0b044d`），三个调用点却留了下来；
2026-11-16 全量审查把它们补回来。
"
  (when (typep frame 'eikonal)
    (let ((pane (frame-chat-transcript-surface-pane frame)))
      (when (and pane (eikonal.editor.surface:document-surface-session pane))
        (let* ((session (eikonal.editor.surface:document-surface-session pane))
               (document (base:session-document session)))
          (base:session-set-caret session (doc:document-end-position document))
          (setf (chat-transcript-surface-follow-p pane) t)
          (chat-transcript-surface-scroll-bottom pane)
          (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))
    (eikonal.editor.chat:refresh-chat-status frame)))

(defun chat-transcript-surface-refresh (frame)
  "流式/新消息后刷新主聊天 surface 的 document；**session 不换**。

document 由 `CHAT-SESSION-DOCUMENT-FOR-DISPLAY` 原地更新（未变的消息复用同一批节点，
revision 只往前走），所以 session 也不用重建：光标 / 滚动 / 选区留在原 session 的 view
state 里，不再每帧手工拷贝。只有 document 身份真的换了（第一次构建、缓存被丢弃）才新建
session，并把旧状态搬过去 —— 这是回落路径，不是常态。

CH1-D 之前这里每次 `MAKE-READ-ONLY-SESSION`，再比较「同步前的末尾」决定选区要不要带；
文档原地增长时那个位置判断永远对不上，才需要 `:PREVIOUS-END` 补丁。"
  (when (and (typep frame 'eikonal)
             (frame-chat-transcript-surface-active-p frame))
    ;; 同步**之前**的 document 末尾：流式追加时用它判断「选区是不是顶到了旧的末尾」。
    ;; 这是 document 原地增长留下的唯一一处位置比较，不再是调用方传进来的
    ;; :PREVIOUS-END 参数。
    (let* ((previous-end
             (with-noted-errors ()
               (let ((old-document (frame-chat-transcript-document frame)))
                 (and old-document
                      (doc:document-end-position old-document)))))
           (document (chat-transcript-surface-document frame))
           (pane (frame-chat-transcript-surface-pane frame))
           (old (frame-chat-transcript-surface-session frame))
           (old-document (and old (base:session-document old)))
           (reuse (and document old (eq document old-document)))
           (session (cond (reuse old)
                          (document (make-chat-transcript-session document))
                          (t nil))))
      (when session
        (eikonal.editor.chat:sync-chat-process-group-folds
         (frame-chat-session frame) session))
      (when (and session document)
        (sync-chat-reference-folds document session))
      (when (and document pane)
        ;; 稳定 session 下选区不再每帧拷贝，但「顶到旧末尾」的选区仍要丢掉：流式时
        ;; 消息一直往末尾长，这种选区每刷新一次就跟着长一截，最后整屏蓝底。
        (when (and reuse previous-end)
          (let* ((state (base:session-view-state session))
                 (selection (base:view-state-selection state)))
            (when (and selection
                       (doc:position<=
                        previous-end
                        (doc:document-range-end selection)))
              (setf (base:view-state-selection state) nil))))
        ;; 回落：document 身份变了，旧 view state 里的位置可能落在新文档之外，按位置
        ;; clamp 之后带过去（不再是「同步前/后两个末尾」的补丁）。
        (when (and old (not reuse))
          (let ((old-state (base:session-view-state old))
                (new-state (base:session-view-state session))
                (count (doc:document-node-count document)))
            (setf (base:view-state-scroll new-state)
                  (base:view-state-scroll old-state)
                  (base:view-state-caret new-state)
                  (let ((caret (base:view-state-caret old-state)))
                    (if (and caret (plusp count))
                        (doc:make-document-position
                         (min (doc:document-position-index caret)
                              (1- count))
                         (doc:document-position-offset caret))
                        caret))
                  (base:view-state-selection new-state)
                  (let ((selection (base:view-state-selection old-state)))
                    (and selection
                         (doc:position<=
                          (doc:document-range-end selection)
                          (doc:document-end-position document))
                         selection)))))
        ;; 先把 pane/frame 指向新 session，跟底才滚的是新 session 的滚动量。
        (setf (eikonal.editor.surface:document-surface-session pane) session
              (frame-chat-transcript-surface-session frame) session)
        (when (chat-transcript-surface-follow-p pane)
          (unless old
            (base:session-set-caret session (doc:document-end-position document)))
          (chat-transcript-surface-scroll-bottom pane))
        ;; CG2.2：走记录重画，而不是 CLIM 的 redisplay-frame-pane。后者不经过
        ;; DOCUMENT-SURFACE-REDRAW-SCENE，消息级记录永远不会建立/复用。
        (eikonal.editor.surface:document-surface-refresh pane)))))

(defun enable-chat-transcript-surface (frame &key (refresh t))
  "把主聊天转录区切到只读 document surface；已是 surface 就只刷新。

P5.1B/1C 之后没有「切回自绘窗格」的用户入口：surface 是主聊天面板的唯一转录视图。
空对话时这里是品牌组合占位，有会话就接上只读 session。

REFRESH 为 NIL 时只接 session、不画：`REFRESH-CHAT-TRANSCRIPT` 里调
`MAYBE-ENABLE-CHAT-TRANSCRIPT-SURFACE` 的那一趟后面本来就要自己整块刷一次，
接完再刷等于把 2000 条消息的整块重画白做两遍（LP1.3 实测启动时两次 411ms + 198ms
画的是同一份内容）。"
  (let ((scroller (frame-chat-buffer-scroller frame)))
    (unless scroller
      (return-from enable-chat-transcript-surface nil))
    (attach-chat-transcript-session frame)
    (setf (frame-chat-transcript-surface-active-p frame) t)
    ;; 落盘失败从后台线程只 warn 是不可见的；把回调挂到这条 frame 的命令队列上，
    ;; 统一在 frame 线程里显示到迷你缓冲。
    (setf eikonal.chat:*chat-store-error-hook*
          (lambda (message)
            (eikonal.clim:execute-frame-command
               frame (list 'com-chat-store-error message))))
    (when refresh
      (chat-transcript-surface-refresh frame))
    ;; 不再补一次 `REDISPLAY-FRAME-PANE … :FORCE-P T`：REFRESH 走的是记录重画
    ;; （DOCUMENT-SURFACE-REFRESH → 擦底 + 重放），已经落过笔；再 redisplay 一遍
    ;; 等于把整块 100ms 级的重画白做第二次，启动时按键就排在这两次后面
    ;; （用户 2026-12-14「刚启动输入框打字都卡」）。
    t))

(defmethod eikonal.clim:handle-event :after
    ((pane chat-transcript-surface-pane)
     (event eikonal.clim.extensions:pointer-scroll-event))
  "用户上翻就停跟；滚回底部恢复。"
  (declare (ignore event))
  (let* ((session (eikonal.editor.surface:document-surface-session pane))
         (state (and session (base:session-view-state session)))
         (scroll (and state (base:view-state-scroll state)))
         (layout (with-noted-errors () (eikonal.editor.surface:document-surface-layout pane)))
         (content (and layout (eikonal.editor.surface:document-surface-content-height-for layout pane)))
         (pane-height (or (with-noted-errors ()
                            (round (eikonal.clim:bounding-rectangle-height pane)))
                          0)))
    (when (and scroll content)
      (setf (chat-transcript-surface-follow-p pane)
            (>= scroll (max 0 (- content pane-height)))))))
