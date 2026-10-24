;;; 审计：缓冲区窗格的纯文本视图、光标移动、选区与折叠（无窗口）。
;;;
;;;   sbcl --non-interactive --load check-chat-transcript-pane.lisp
;;;
;;; 这里只造一个没有端口的 eikonal frame 和一块 CHAT-TRANSCRIPT-BUFFER-PANE，
;;; 直接检查视图层（BUILD-CHAT-TRANSCRIPT-BUFFER-VIEW）与光标/选区函数。窗口里的
;;; 鼠标、键盘、绘制坐标由 dev/repl 的探针另外验；本审计保证逻辑不会退化。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (eikonal.chat:chat-append-message session :user "问题" :kind :text)
  (eikonal.chat:chat-append-message session :assistant "思考内容" :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "工具输出" :kind :tool-result)
  (eikonal.chat:chat-append-message session :assistant "正式答案" :kind :text :final-p t)
  (setf (eikonal.editor.base::frame-chat-session frame) session
        (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (check "聊天面板默认 document 模式"
         (eikonal.editor.base::chat-transcript-document-mode-p pane))
  (check "聊天面板的 document 源是 message-node 会话 document"
         (typep (eikonal.chat:chat-session-document session)
                'eikonal.document:simple-document))

  ;; document 模式的字符级命中/选区文本（显示层下一步接）。
  (setf (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
        '((0 0 5 10 0 100 20 0 "hello")
          (0 5 10 10 20 100 20 1 "world")))
  (check "字符级命中：x 落在第一个 text box"
         (equal (eikonal.editor.base::chat-document-position-at
                          pane 70 (+ 5 eikonal.editor.base::+chat-transcript-vertical-margin+))
                '(0 . 3)))
  (setf (eikonal.editor.base::chat-transcript-document-mark pane) '(0 . 1)
        (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 9))
  (check "字符级选区文本跨两行"
         (string= (eikonal.editor.base::chat-document-character-selection-text pane)
                  (format nil "ello~%worl")))
  (setf (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 1)
        (eikonal.editor.base::chat-transcript-document-mark pane) nil)
  (check "字符光标右移"
         (and (eikonal.editor.base::chat-document-move-caret frame :right)
              (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                     '(0 . 2))))
  (check "字符光标下移跨行"
         (and (eikonal.editor.base::chat-document-move-caret frame :next)
              (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                     '(0 . 5))))
  (setf (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 1))
  (eikonal.editor.base::chat-document-move-caret frame :right :extend t)
  (check "扩展移动留下 mark"
         (equal (eikonal.editor.base::chat-transcript-document-mark pane)
                '(0 . 1)))
  (setf (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane) nil
        (eikonal.editor.base::chat-transcript-document-mark pane) nil
        (eikonal.editor.base::chat-transcript-document-caret pane) nil)

  ;; document 模式的消息级选择/复制：框 -> 消息下标，选区文本。
  (setf (eikonal.editor.base::chat-transcript-document-boxes pane)
        '((0 nil 0 0 100 20) (1 nil 0 20 100 30)))
  (check "document 框反查消息下标"
         (eql (first (eikonal.editor.base::chat-document-node-at-y pane 25)) 1))
  (setf (eikonal.editor.base::chat-transcript-document-anchor pane) 0
        (eikonal.editor.base::chat-transcript-document-point pane) 1)
  (let ((text (eikonal.editor.base::chat-transcript-document-selection-text
               pane session)))
    (check "document 选区复制两条消息"
           (and text (search "问题" text) (search "思考内容" text))
           text))
  (setf (eikonal.editor.base::chat-transcript-document-anchor pane) nil
        (eikonal.editor.base::chat-transcript-document-point pane) nil
        (eikonal.editor.base::chat-transcript-document-boxes pane) nil)

  ;; 下面这一组验的是旧的富文本/折叠视图；document 模式已经单独验过，临时切回去。
  (setf (eikonal.editor.base::chat-transcript-document-mode-p pane) nil)
  (let* ((view (eikonal.editor.base::build-chat-transcript-buffer-view frame))
         (lines (eikonal.editor.base::chat-transcript-buffer-view-lines view)))
    (setf (eikonal.editor.base::chat-transcript-buffer-view pane) view
          (eikonal.editor.base::chat-transcript-buffer-point-line pane) 0
          (eikonal.editor.base::chat-transcript-buffer-point-column pane) 0
          (eikonal.editor.base::chat-transcript-buffer-goal-column pane) 0)
    (check "视图末尾没有空行"
           (plusp (length (aref lines (1- (length lines))))))
    (check "过程内容折成一行摘要"
           (let ((text (eikonal.editor.base::chat-transcript-buffer-view-text view)))
             (and (search "已完成" text)
                  (not (search "工具输出" text))
                  t)))
    (check "折叠行不再用纯文本标记"
           (not (search "【过程】"
                        (eikonal.editor.base::chat-transcript-buffer-view-text view))))
    (check "正式回答整段铺开"
           (and (search "正式答案"
                        (eikonal.editor.base::chat-transcript-buffer-view-text view))
                t))

    (eikonal.editor.base::chat-transcript-buffer-move frame :next)
    (check "下移一行"
           (eql (eikonal.editor.base::chat-transcript-buffer-point-line pane) 1))
    (eikonal.editor.base::chat-transcript-buffer-move frame :right)
    (check "右移一字"
           (eql (eikonal.editor.base::chat-transcript-buffer-point-column pane) 1))

    (setf (eikonal.editor.base::chat-transcript-buffer-anchor-line pane) 0
          (eikonal.editor.base::chat-transcript-buffer-anchor-column pane) 0)
    (let ((text (eikonal.editor.base::chat-transcript-buffer-selection-text pane)))
      (check "选区文本跨行且非空"
             (and text (plusp (length text)) (search (string #\Newline) text))))

    (eikonal.editor.base::chat-transcript-buffer-select-all frame)
    (check "全选从 0 行 0 列开始"
           (and (eql (eikonal.editor.base::chat-transcript-buffer-anchor-line pane) 0)
                (eql (eikonal.editor.base::chat-transcript-buffer-anchor-column pane) 0)))
    (check "全选文本包含最后一条"
           (let ((text (eikonal.editor.base::chat-transcript-buffer-selection-text pane)))
             (and text (search "正式答案" text))))

    (let* ((fold-line
             (loop for line being the hash-keys of
                   (eikonal.editor.base::chat-transcript-buffer-view-fold-lines view)
                   return line))
           (before (eikonal.editor.base::chat-transcript-buffer-view-text view)))
      (check "有折叠行" (integerp fold-line))
      (when fold-line
        (setf (eikonal.editor.base::chat-transcript-buffer-point-line pane) fold-line
              (eikonal.editor.base::chat-transcript-buffer-point-column pane) 0)
        (check "Tab 翻折成功"
               (eikonal.editor.base::chat-transcript-buffer-toggle-fold-at-point frame))
        (let* ((new-view (eikonal.editor.base::chat-transcript-buffer-view pane))
               (after (and new-view
                           (eikonal.editor.base::chat-transcript-buffer-view-text new-view))))
          (check "翻折后视图变化" (and after (not (string= before after))))
          (check "展开后包含思考内容" (and after (search "思考内容" after)))
          (let* ((metas (and new-view
                             (eikonal.editor.base::chat-transcript-buffer-view-line-meta
                              new-view)))
                 (header (and metas fold-line (aref metas fold-line)))
                 (body (and metas fold-line
                            (< (1+ fold-line) (length metas))
                            (aref metas (1+ fold-line)))))
            (check "展开后折叠头保留（已完成那行没有图标、不画箭头）"
                   (and header
                        (getf header :expanded)
                        (null (getf header :icon))))
            (check "展开的正文比折叠头再缩进一档"
                   (and header body
                        (plusp (or (getf body :indent) 0))
                        (> (getf body :indent)
                           (or (getf header :indent) 0))))))))))

;;; 富文本视图：旧面板照 dsh web 对齐的那套（Markdown / 代码卡 / 表格 / 用户气泡 /
;;; 折叠图标 / 报错红）现在都排在视图里，不再只画一条纯文本。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane))
       (markdown (format nil "~{~a~^~%~}"
                         '("# 标题" ""
                           "正文 **粗体** 和 `代码`。" ""
                           "| 名称 | 数量 |" "| --- | ---: |" "| foo | 12 |" ""
                           "```lisp" "(hello)" "```" ""
                           "改好了。"))))
  (eikonal.chat:chat-append-message session :user "看看这个。" :kind :text
                                    :timestamp (get-universal-time))
  (eikonal.chat:chat-append-message session :assistant "想一想" :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "出错了" :kind :error)
  (eikonal.chat:chat-append-message session :assistant markdown :kind :text :final-p t)
  (setf (eikonal.editor.base::frame-chat-session frame) session
        (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  ;; 下面这一组验的是旧的富文本/折叠视图；document 模式已经单独验过，临时切回去。
  (setf (eikonal.editor.base::chat-transcript-document-mode-p pane) nil)
  (let* ((view (eikonal.editor.base::build-chat-transcript-buffer-view frame))
         (metas (eikonal.editor.base::chat-transcript-buffer-view-line-meta view))
         (runs (eikonal.editor.base::chat-transcript-buffer-view-line-runs view))
         (all-runs (loop for line across runs append line))
         (all-metas (loop for meta across metas collect meta)))
    (check "Markdown 标题是放大的一行"
           (let* ((index (position-if (lambda (meta)
                                        (eq (getf meta :kind) :heading))
                                      all-metas))
                  (sizes (and index
                              (loop for run in (aref runs index)
                                    collect (eikonal.clim:text-style-size
                                             (or (getf run :style)
                                                 eikonal.editor.base::*info-pane-text-style*))))))
             (and sizes
                  (> (reduce #'max sizes) eikonal.editor.base::*font-size*))))
    (check "行内粗体保留"
           (find-if (lambda (run) (eq (getf run :kind) :bold)) all-runs))
    (check "行内代码保留"
           (find-if (lambda (run) (eq (getf run :kind) :inline-code)) all-runs))
    (check "代码块是一张卡片"
           (find-if (lambda (meta) (eq (getf meta :card) :code)) all-metas))
    (check "表格行有表格元数据"
           (find-if (lambda (meta) (getf meta :table)) all-metas))
    (check "用户消息靠右并成组"
           (find-if (lambda (meta) (eq (getf meta :group-kind) :user)) all-metas))
    (check "折叠行带图标"
           (find-if (lambda (meta) (getf meta :icon)) all-metas))
    (check "折叠摘要行标记为截断（不折成多行）"
           (find-if (lambda (meta) (and (getf meta :fold) (getf meta :truncate)))
                    all-metas))
    ;; 单条折叠项展开后：类别图标仍在（绘制时替换成向下箭头），状态是展开。
    (let* ((meta (find-if (lambda (meta)
                            (and (getf meta :icon) (getf meta :message)))
                          all-metas))
           (message (and meta (getf meta :message))))
      (when message
        (eikonal.editor.base::set-chat-message-expanded message t)
        (let* ((new-view (eikonal.editor.base::build-chat-transcript-buffer-view frame))
               (new-metas (eikonal.editor.base::chat-transcript-buffer-view-line-meta
                           new-view)))
          (check "展开后类别图标还在（绘制时换成向下箭头）"
                 (find-if (lambda (meta)
                            (and (eq (getf meta :fold-item) message)
                                 (getf meta :expanded)
                                 (getf meta :icon)))
                          new-metas)))))
    (check "报错用红色"
           (let* ((line (position-if
                         (lambda (runs)
                           (some (lambda (run) (search "出错了" (getf run :text))) runs))
                         runs))
                  (ink (and line
                            (getf (find-if (lambda (run)
                                             (search "出错了" (getf run :text)))
                                           (aref runs line))
                                  :ink))))
             (and ink (eq ink eikonal.clim:+red+))))))

;;; 实时思考行：模型正在生成时显示在视图末尾，带图标、灰字。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (eikonal.chat:chat-append-message session :user "在吗？" :kind :text)
  (eikonal.chat:chat-session-note-live-reasoning session "正在想一个很长的回答。")
  (setf (eikonal.chat:chat-session-state session) :running
        (eikonal.editor.base::frame-chat-session frame) session
        (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  ;; 下面这一组验的是旧的富文本/折叠视图；document 模式已经单独验过，临时切回去。
  (setf (eikonal.editor.base::chat-transcript-document-mode-p pane) nil)
  (let* ((view (eikonal.editor.base::build-chat-transcript-buffer-view frame))
         (text (eikonal.editor.base::chat-transcript-buffer-view-text view))
         (metas (eikonal.editor.base::chat-transcript-buffer-view-line-meta view)))
    (check "实时思考行在视图末尾"
           (and (search "思考（实时）" text)
                (search "正在想一个很长的回答。" text)))
    (check "实时思考行带图标"
           (find-if (lambda (meta) (eq (getf meta :icon) :think))
                    (loop for meta across metas collect meta)))))

;;; 光标落在折行边界 / 行尾：不能停在上一段末尾，行尾要有一个完整方块。
(let* ((pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane))
       (style eikonal.editor.base::*info-pane-text-style*)
       (runs (list (list :start 0 :end 2 :text "测试" :style style
                         :ink eikonal.clim:+black+ :kind nil)))
       (boxes (list (list 0 0 16 70 100 130 "测试" runs nil 0 20)
                    (list 0 2 16 70 130 160 "套件" runs nil 0 20))))
  (setf (eikonal.editor.base::chat-transcript-buffer-point-line pane) 0
        (eikonal.editor.base::chat-transcript-buffer-point-column pane) 2)
  (let ((geometry (eikonal.editor.base::chat-transcript-buffer-caret-geometry
                   pane nil boxes 0)))
    (check "折行边界的光标落在下一段开头"
           (and geometry
                (= (first geometry) 16)
                (char= (fifth geometry) #\套))))
  (setf (eikonal.editor.base::chat-transcript-buffer-point-column pane) 4)
  (let* ((box (list 0 0 16 122 100 130 "测试套件" runs nil 0 20))
         (geometry (eikonal.editor.base::chat-transcript-buffer-caret-geometry
                    pane nil (list box) 0)))
    (check "行尾光标是一个完整方块"
           (and geometry
                (> (- (third geometry) (first geometry)) 1)))))

;;; 光标字符按整行绝对列取：box 的 START-COLUMN 和 CHUNK 不同源时也不能取到前面的字。
(let* ((pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane))
       (view (eikonal.editor.base::%make-chat-transcript-buffer-view
              :lines (vector "测试。套件")))
       (box (list 0 2 16 122 100 130 "测试。套件" nil nil 0 20)))
  (setf (eikonal.editor.base::chat-transcript-buffer-point-line pane) 0
        (eikonal.editor.base::chat-transcript-buffer-point-column pane) 4)
  (let ((geometry (eikonal.editor.base::chat-transcript-buffer-caret-geometry
                   pane view (list box) 0)))
    (check "光标字符按整行绝对列取，不用 chunk 局部偏移"
           (and geometry (char= (fifth geometry) #\件)))
    ;; START-COLUMN 与 CHUNK 对不上时，方块也要落在整行的绝对列上：
    ;; 第 4 列之前是「测试。」四个字，而不是 CHUNK 局部偏移算出来的两个字。
    (check "光标方块按整行绝对列定位，不用 chunk 局部偏移"
           (and geometry
                (= (first geometry)
                   (+ 16 (* 4 (round (* 0.5 eikonal.editor.base::*font-size*))))))
           (and geometry (format nil "left = ~a" (first geometry))))))

;;; 正在跑的回合里，连续的折叠框（思考 / 工具调用 / 工具结果）之间不空行。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (eikonal.chat:chat-append-message session :user "开始" :kind :text)
  (eikonal.chat:chat-append-message session :assistant "想一下" :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "跑个工具" :kind :tool-call)
  (eikonal.chat:chat-append-message session :assistant "工具结果" :kind :tool-result)
  (setf (eikonal.chat:chat-session-state session) :running
        (eikonal.editor.base::frame-chat-session frame) session
        (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  ;; 下面这一组验的是旧的富文本/折叠视图；document 模式已经单独验过，临时切回去。
  (setf (eikonal.editor.base::chat-transcript-document-mode-p pane) nil)
  (let* ((view (eikonal.editor.base::build-chat-transcript-buffer-view frame))
         (metas (eikonal.editor.base::chat-transcript-buffer-view-line-meta view))
         (fold-lines (loop for index from 0 below (length metas)
                           when (getf (aref metas index) :fold)
                             collect index)))
    (check "连续的折叠框之间不空行"
           (and (= (length fold-lines) 3)
                (loop for (first second) on fold-lines
                      while second
                      always (= (1+ first) second)))
           (format nil "fold lines = ~s" fold-lines))))

;;; C-a / C-e 在 document 模式下的行首/行尾。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (setf (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
        '((0 0 5 10 0 100 20 0 "hello")
          (0 5 10 10 20 100 20 1 "world"))
        (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 2))
  (eikonal.editor.base::chat-document-move-to-line-edge frame :start)
  (check "C-a 到行首"
         (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                '(0 . 0)))
  (eikonal.editor.base::chat-document-move-to-line-edge frame :end)
  (check "C-e 到行尾"
         (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                '(0 . 5))))

;;; 按词移动。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (setf (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
        '((0 0 11 10 0 200 20 0 "hello world"))
        (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 1))
  (eikonal.editor.base::chat-document-move-word frame :forward)
  (check "C-右到词尾"
         (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                '(0 . 5)))
  (setf (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 8))
  (eikonal.editor.base::chat-document-move-word frame :backward)
  (check "C-左到词首"
         (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                '(0 . 6))))

;;; 逐段移动：一条消息算一段。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (setf (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
        '((0 0 11 10 0 200 20 0 "hello world")
          (1 0 3 10 20 50 20 1 "bye"))
        (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 2))
  (eikonal.editor.base::chat-document-move-paragraph frame :forward)
  (check "C-下到下一段段首"
         (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                '(1 . 0)))
  (eikonal.editor.base::chat-document-move-paragraph frame :backward)
  (check "C-上从段首到上一段段首"
         (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                '(0 . 0)))
  (eikonal.editor.base::chat-document-move-paragraph frame :backward)
  (check "C-上在首段段首不移动"
         (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                '(0 . 0))))

;;; C-SPC mark 与 C-x h 字符级全选。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (setf (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
        '((0 0 11 10 0 200 20 0 "hello world")
          (1 0 3 10 20 50 20 1 "bye"))
        (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 2))
  (eikonal.editor.base::chat-document-toggle-mark frame)
  (check "C-SPC 在字符光标处设 mark"
         (equal (eikonal.editor.base::chat-transcript-document-mark pane)
                '(0 . 2)))
  (eikonal.editor.base::chat-document-toggle-mark frame)
  (check "再按 C-SPC 取消 mark"
         (null (eikonal.editor.base::chat-transcript-document-mark pane)))
  (eikonal.editor.base::chat-document-select-all frame)
  (check "C-x h 选中全部可见字符"
         (and (equal (eikonal.editor.base::chat-transcript-document-mark pane)
                     '(0 . 0))
              (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                     '(1 . 3)))))

;;; isearch 在 document 里高亮命中子串（无窗单元测试）。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (setf (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
        '((0 0 10 10 0 100 20 0 "alpha one")))
  (eikonal.editor.base::isearch-history-document-show frame pane 0 "alpha")
  (check "isearch 命中在 document 里高亮 query"
         (string-equal
          (eikonal.editor.base::chat-document-character-selection-text pane)
          "alpha")))

;;; 跨消息字符选区在消息之间加换行。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
        '((0 0 5 10 0 100 20 0 "hello")
          (1 0 5 10 20 100 20 0 "world"))
        (eikonal.editor.base::chat-transcript-document-mark pane) '(0 . 1)
        (eikonal.editor.base::chat-transcript-document-caret pane) '(1 . 3))
  (check "跨消息字符选区带换行"
         (string= (eikonal.editor.base::chat-document-character-selection-text pane)
                  (format nil "ello~%wor"))))

(format t "~&@@@ ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
