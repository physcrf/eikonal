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
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.markdown" :silent t))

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
  (check "聊天面板的 document 源是 message-node 会话 document"
         (typep (eikonal.chat:chat-session-document session)
                'eikonal.document:simple-document))
  ;; 用户 2026-10-25 报「『处理失败』停在最下面一行、后面几行被挡住，还一蹦一缩」：
  ;; 对话区是流窗格，而这个 CLIM 的流窗格默认按输出历史决定尺寸，document 视图又把整段
  ;; 对话画在负坐标上，viewport 于是把窗格放大、再二次滚动，底部就露不出来。尺寸必须
  ;; 钉成 viewport 给的大小、region 原点钉回 (0,0)（见 CHAT.LISP 的 COMPOSE-SPACE /
  ;; RESIZE-SHEET）。
  (let ((sr (eikonal.clim:compose-space pane :width 560 :height 700)))
    (check "聊天窗格的高度跟 viewport 走，不被输出历史撑大"
           (and (= 700 (eikonal.clim:space-requirement-height sr))
                (= 700 (eikonal.clim:space-requirement-max-height sr)))
           (format nil "height=~a max=~a"
                   (eikonal.clim:space-requirement-height sr)
                   (eikonal.clim:space-requirement-max-height sr))))
  (eikonal.clim:resize-sheet pane 560 700)
  (let ((region (eikonal.clim:sheet-region pane)))
    (check "聊天窗格的 region 原点固定在 (0,0)"
           (multiple-value-bind (x y w h)
               (eikonal.clim:bounding-rectangle* region)
             (and (zerop x) (zerop y) (= 560 w) (= 700 h)))
           (format nil "region=~s" region)))
  ;; WINDOW-CLEAR 每帧都调 (CHANGE-SPACE-REQUIREMENTS PANE)（不带尺寸）。那时若回落到
  ;; 占位值 100，窗格会一帧比一帧矮 —— 也是「一蹦一缩」的一半。
  (let ((sr (eikonal.clim:compose-space pane)))
    (check "不带尺寸重算时仍用当前 region，不缩成占位值"
           (and (= 700 (eikonal.clim:space-requirement-height sr))
                (= 560 (eikonal.clim:space-requirement-width sr)))
           (format nil "width=~a height=~a"
                   (eikonal.clim:space-requirement-width sr)
                   (eikonal.clim:space-requirement-height sr))))


  ;; T5c：surface 窗格尺寸跟着 viewport，不按输出历史长高。
  (let ((surface (make-instance 'eikonal.editor.base::chat-transcript-surface-pane
                                  :display-function
                                  'eikonal.editor.base:document-surface-display)))
    (check "聊天 surface 能造出来" (not (null surface)))
    (let ((sr (eikonal.clim:compose-space surface :width 560 :height 700)))
      (check "聊天 surface 高度跟 viewport 走"
             (and (= 700 (eikonal.clim:space-requirement-height sr))
                  (= 700 (eikonal.clim:space-requirement-max-height sr)))
             (format nil "height=~a" (eikonal.clim:space-requirement-height sr))))
    (eikonal.clim:resize-sheet surface 560 700)
    (multiple-value-bind (x y w h)
        (eikonal.clim:bounding-rectangle* (eikonal.clim:sheet-region surface))
      (check "聊天 surface region 原点钉在 (0,0)"
             (and (zerop x) (zerop y) (= 560 w) (= 700 h))
             (format nil "~a,~a ~a×~a" x y w h)))
    (check "聊天 surface 是 document-surface-pane"
           (typep surface 'eikonal.editor.base:document-surface-pane))
    (check "聊天 surface 默认跟底"
           (eikonal.editor.base::chat-transcript-surface-follow-p surface))
    (setf (eikonal.editor.base::chat-transcript-surface-follow-p surface) nil)
    (check "聊天 surface 上翻后可停跟"
           (not (eikonal.editor.base::chat-transcript-surface-follow-p surface))))
  ;; document 模式的字符级命中/选区文本（显示层下一步接）。
  (setf (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
        '((0 0 5 10 0 100 20 0 "hello")
          (0 5 10 10 20 100 20 1 "world")))
  ;; 用户 2026-10-25 报「光标不是粗体」：document 光标必须是实心方块（旧分页视图那一档），
  ;; 不是一根 1 像素竖线；方块里还要带光标下的那个字，画成反白。
  (let ((geometry (eikonal.editor.base::chat-document-caret-geometry
                   pane '(0 . 3) 0)))
    (check "document 光标是实心方块，不是 1 像素线"
           (and geometry (>= (- (third geometry) (first geometry)) 2))
           (format nil "宽 ~a" (and geometry (- (third geometry) (first geometry)))))
    (check "document 光标方块带反白字符"
           (and geometry (char= (fifth geometry) #\l))))
  ;; Shift+方向键之后是选区模式；C-g 要能退出，但光标留在原处（接着按方向键是普通移动）。
  (setf (eikonal.editor.base::chat-transcript-document-mark pane) '(0 . 1)
        (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 2)
        (eikonal.editor.base::chat-transcript-document-anchor pane) 0
        (eikonal.editor.base::chat-transcript-document-point pane) 1)
  (check "C-g 退出 document 选区并保留光标"
         (and (eikonal.editor.base::chat-clear-selection frame)
              (null (eikonal.editor.base::chat-transcript-document-mark pane))
              (null (eikonal.editor.base::chat-transcript-document-anchor pane))
              (null (eikonal.editor.base::chat-transcript-document-point pane))
              (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                     '(0 . 2)))
         (format nil "caret=~s"
                 (eikonal.editor.base::chat-transcript-document-caret pane)))
  ;; 命中按**实际量出来的**文字宽度反算，不再按盒子宽度乘字符比例；审计里没有
  ;; medium，就用同一个量宽函数算出一个落在第 4 个字符前的 x。
  (let* ((text-width (eikonal.editor.base::chat-transcript-text-width
                      pane "hello" nil))
         (x (+ 10 (round (* text-width 3/5)))))
    (check "字符级命中：x 落在第一个 text box"
           (equal (eikonal.editor.base::chat-document-position-at
                   pane x (+ 5 eikonal.editor.base::+chat-transcript-vertical-margin+))
                  '(0 . 3))
           (format nil "text-width=~a x=~a" text-width x)))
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
  ;; 折叠摘要行用 (消息下标 . -1)：位置仍是消息节点坐标，不依赖屏幕行。
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
        '((0 0 3 10 0 100 20 0 "abc")
          (0 -1 -1 10 40 100 20 1 "已完成" (:fold t))
          (3 0 4 10 80 100 20 2 "正文")))
  (let ((fold-items (eikonal.editor.base::chat-transcript-document-fold-items pane)))
    (clrhash fold-items)
    (setf (gethash 0 fold-items)
          (list :item '(:fold-cursor-test) :message nil))
    (setf (eikonal.editor.base::chat-transcript-document-caret pane) '(3 . 2)
          (eikonal.editor.base::chat-transcript-document-mark pane) nil
          (eikonal.editor.base::chat-transcript-document-anchor pane) nil
          (eikonal.editor.base::chat-transcript-document-point pane) nil)
    (eikonal.editor.base::chat-document-move-caret frame :previous)
    (check "光标能上到折叠摘要行"
           (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                  '(0 . -1)))
    (check "Tab 能展开光标所在的折叠项"
           (and (eikonal.editor.base::chat-transcript-buffer-toggle-fold-at-point frame)
                (eikonal.editor.base::chat-group-expanded-p :fold-cursor-test)))
    (eikonal.editor.base::set-chat-group-expanded :fold-cursor-test nil)
    (clrhash fold-items))
  ;; 折行 / 时间行的边界：上一行末尾与下一行开头是**同一个 (下标 . 偏移)**。
  ;; 只比较位置会让上/下看起来不动；光标行（DOCUMENT-CARET-LINE）必须能把它分开。
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
        '((0 0 3 10 0 100 20 5 "abc")
          (0 3 8 10 40 100 20 6 "18:28")
          (1 -1 -1 10 80 100 20 8 "已完成")))
  (setf (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 3)
        (eikonal.editor.base::chat-transcript-document-caret-line pane) 5
        (eikonal.editor.base::chat-transcript-document-mark pane) nil
        (eikonal.editor.base::chat-transcript-document-anchor pane) nil
        (eikonal.editor.base::chat-transcript-document-point pane) nil)
  (eikonal.editor.base::chat-document-move-caret frame :next)
  (check "行尾下移进入下一行（同一偏移也不卡住）"
         (and (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                     '(0 . 3))
              (eql (eikonal.editor.base::chat-transcript-document-caret-line pane) 6)))
  (eikonal.editor.base::chat-document-move-caret frame :next)
  (check "继续下移到折叠摘要行"
         (and (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                     '(1 . -1))
              (eql (eikonal.editor.base::chat-transcript-document-caret-line pane) 8)))
  (eikonal.editor.base::chat-document-move-caret frame :previous)
  (check "上移退回上一行"
         (and (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                     '(0 . 3))
              (eql (eikonal.editor.base::chat-transcript-document-caret-line pane) 6)))
  (eikonal.editor.base::chat-document-move-caret frame :left)
  (check "行首左移回到上一行末尾"
         (and (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                     '(0 . 3))
              (eql (eikonal.editor.base::chat-transcript-document-caret-line pane) 5)))
  (eikonal.editor.base::chat-document-move-caret frame :right)
  (check "行尾右移进入下一行开头"
         (and (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                     '(0 . 3))
              (eql (eikonal.editor.base::chat-transcript-document-caret-line pane) 6)))
  ;; 同一个位置，光标行不同，画出来的 Y 必须不同 —— 否则状态里分开了，屏幕还停在原行。
  (setf (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 3)
        (eikonal.editor.base::chat-transcript-document-caret-line pane) 5)
  (let ((top5 (second (eikonal.editor.base::chat-document-caret-geometry pane '(0 . 3) 0))))
    (setf (eikonal.editor.base::chat-transcript-document-caret-line pane) 6)
    (let ((top6 (second (eikonal.editor.base::chat-document-caret-geometry pane '(0 . 3) 0))))
      (check "同一偏移、不同光标行画在不同 Y 上"
             (and top5 top6 (> top6 top5))
             (format nil "top5=~a top6=~a" top5 top6))))
  ;; 时间行用小一号的字；光标方块必须跟着这一行的 STYLE 量，否则会宽出一截、压到
  ;; 后面的数字上（用户 2026-10-25 报的「光标覆盖 18:00 时显示错位」）。
  (let* ((style (eikonal.clim:make-text-style :fix :roman 10))
         (box (list 0 0 5 10 0 50 20 0 "18:00" nil))
         (runs (list (list :start 0 :end 5 :style style)))
         (run-table (eikonal.editor.base::chat-transcript-document-text-box-runs pane)))
    (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane) (list box)
          (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 1)
          (eikonal.editor.base::chat-transcript-document-caret-line pane) 0)
    (setf (gethash box run-table) runs)
    (let ((geometry (eikonal.editor.base::chat-document-caret-geometry
                     pane '(0 . 1) 0)))
      (check "时间行光标用该行的小字号"
             (and geometry
                  (eql (eikonal.clim:text-style-size (seventh geometry)) 10))
             (format nil "style=~s" (and geometry (seventh geometry)))))
    (remhash box run-table))

  ;; 折叠摘要不是正文：零宽哨兵、点击、左右、C-e、选区、焦点门控。
  (let ((boxes (list (list 0 0 3 10 0 100 20 0 "abc")
                     (list 1 -1 -1 10 40 100 20 1 "已完成")
                     (list 2 0 4 10 80 100 20 2 "正文"))))
    (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane) boxes
          (eikonal.editor.base::chat-transcript-document-scroll pane) 0)
    (check "折叠行按零宽哨兵识别"
           (eikonal.editor.base::chat-document-box-fold-p (second boxes)))
    (check "折叠行有方块光标几何"
           (eikonal.editor.base::chat-document-caret-geometry pane '(1 . -1) 0))
    (check "点击折叠行中部仍返回 -1"
           (equal (multiple-value-list
                   (eikonal.editor.base::chat-document-position-at
                    pane 60 (+ 40 eikonal.editor.base::+chat-transcript-vertical-margin+)))
                  '((1 . -1) 1)))
    (setf (eikonal.editor.base::chat-transcript-document-caret pane) '(1 . -1)
          (eikonal.editor.base::chat-transcript-document-caret-line pane) 1
          (eikonal.editor.base::chat-transcript-document-mark pane) nil)
    (eikonal.editor.base::chat-document-move-caret frame :right)
    (check "折叠行右移进入下一条正文"
           (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                  '(2 . 0)))
    (setf (eikonal.editor.base::chat-transcript-document-caret pane) '(2 . 0)
          (eikonal.editor.base::chat-transcript-document-caret-line pane) 2)
    (eikonal.editor.base::chat-document-move-caret frame :left)
    (check "正文行首左移回到折叠摘要"
           (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                  '(1 . -1)))
    (setf (eikonal.editor.base::chat-transcript-document-caret pane) '(1 . -1)
          (eikonal.editor.base::chat-transcript-document-caret-line pane) 1)
    (eikonal.editor.base::chat-document-move-to-line-edge frame :end)
    (check "折叠行 C-e 仍停在 -1"
           (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                  '(1 . -1)))
    (setf (eikonal.editor.base::chat-transcript-document-mark pane) '(0 . 1)
          (eikonal.editor.base::chat-transcript-document-caret pane) '(2 . 2))
    (let ((text (eikonal.editor.base::chat-document-character-selection-text pane)))
      (check "跨折叠行复制不带摘要文字"
             (and (string= text (format nil "bc~%正文"))
                  (not (search "已" text)))
             (format nil "~s" text)))
    (setf (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 1))
    (setf (eikonal.editor.base::frame-chat-transcript-active frame) nil)
    (check "焦点不在对话区时不画面板光标"
           (null (eikonal.editor.base::chat-document-visible-caret frame pane)))
    (setf (eikonal.editor.base::frame-chat-transcript-active frame) t)
    (check "焦点在对话区时面板光标可见"
           (equal (eikonal.editor.base::chat-document-visible-caret frame pane)
                  '(0 . 1)))
    ;; 没有字符光标时，从选中的消息开始移动，而不是从文档第一个盒子。
    (setf (eikonal.editor.base::chat-transcript-document-caret pane) nil
          (eikonal.editor.base::chat-transcript-document-point pane) 2)
    (multiple-value-bind (position line)
        (eikonal.editor.base::chat-document-fallback-position pane)
      (check "无光标时从选中消息的第一个盒子起步"
             (and (equal position '(2 . 0)) (eql line 2))))
    (setf (eikonal.editor.base::chat-transcript-document-point pane) nil)
    ;; 点消息角色行时字符光标应落在该消息第一个文字盒，而不是对话末尾。
    (multiple-value-bind (position line)
        (eikonal.editor.base::chat-document-message-caret pane 2)
      (check "点消息后从该消息第一个盒子起步"
             (and (equal position '(2 . 0)) (eql line 2))))
    (multiple-value-bind (position line)
        (eikonal.editor.base::chat-document-message-caret pane 1)
      (check "折叠消息的第一个位置是 -1 哨兵"
             (and (equal position '(1 . -1)) (eql line 1))))

    ;; 视图重建后的重新锚定：展开/收起时把光标迁到可见的一侧。
    (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
          (list (list 1 0 3 10 0 100 20 4 "展开"))
          (eikonal.editor.base::chat-transcript-document-caret pane) '(1 . -1)
          (eikonal.editor.base::chat-transcript-document-caret-line pane) 9)
    (eikonal.editor.base::chat-document-normalize-caret pane)
    (check "折叠展开后光标迁到正文起点"
           (and (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                       '(1 . 0))
                (eql (eikonal.editor.base::chat-transcript-document-caret-line pane) 4)))
    (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
          (list (list 1 -1 -1 10 0 100 20 8 "已完成"))
          (eikonal.editor.base::chat-transcript-document-caret pane) '(1 . 2)
          (eikonal.editor.base::chat-transcript-document-caret-line pane) 4)
    (eikonal.editor.base::chat-document-normalize-caret pane)
    (check "正文收起后光标迁到折叠摘要"
           (and (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                       '(1 . -1))
                (eql (eikonal.editor.base::chat-transcript-document-caret-line pane) 8)))
    (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane)
          (list (list 0 0 3 10 0 100 20 5 "abc")
                (list 0 3 6 10 20 100 20 6 "def"))
          (eikonal.editor.base::chat-transcript-document-caret pane) '(0 . 3)
          (eikonal.editor.base::chat-transcript-document-caret-line pane) 6)
    (eikonal.editor.base::chat-document-normalize-caret pane)
    (check "折行边界上保留原来的光标行"
           (and (equal (eikonal.editor.base::chat-transcript-document-caret pane)
                       '(0 . 3))
                (eql (eikonal.editor.base::chat-transcript-document-caret-line pane) 6))))

  ;; 点击按 run 的实际字宽反算：中=20px、a=10px，x=8 落在“中”里。
  (let* ((style eikonal.editor.base::*info-pane-text-style*)
         (cache eikonal.editor.base::*chat-transcript-char-width-cache*)
         (run-table (eikonal.editor.base::chat-transcript-document-text-box-runs pane))
         (zhong-key (cons (eikonal.editor.base::chat-transcript-style-key style)
                          (char-code #\中)))
         (a-key (cons (eikonal.editor.base::chat-transcript-style-key style)
                      (char-code #\a)))
         (box (list 0 0 2 0 0 30 20 0 "中a")))
    (setf (gethash zhong-key cache) 20
          (gethash a-key cache) 10)
    (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane) (list box)
          (eikonal.editor.base::chat-transcript-document-text-box-runs pane) run-table
          (eikonal.editor.base::chat-transcript-document-scroll pane) 0)
    (setf (gethash box run-table)
          (list (list :start 0 :end 1 :style style)
                (list :start 1 :end 2 :style style)))
    (check "点击混合字宽的行按实际字宽落点"
           (equal (multiple-value-list
                   (eikonal.editor.base::chat-document-position-at
                    pane 8 eikonal.editor.base::+chat-transcript-vertical-margin+))
                  '((0 . 0) 0)))
    (check "混合字宽行 offset 1 的 x"
           (= (eikonal.editor.base::chat-document-box-x-at pane box 1) 20))
    (let ((geometry (eikonal.editor.base::chat-document-caret-geometry
                     pane '(0 . 1) 0)))
      (check "混合字宽行光标左沿也用实际字宽"
             (and geometry (= (first geometry) 20))
             (format nil "left=~a" (and geometry (first geometry)))))
    (remhash zhong-key cache)
    (remhash a-key cache)
    (remhash box run-table))

  (setf (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (setf (eikonal.editor.base::chat-transcript-document-text-boxes pane) nil
        (eikonal.editor.base::chat-transcript-document-mark pane) nil
        (eikonal.editor.base::chat-transcript-document-caret pane) nil
        (eikonal.editor.base::chat-transcript-document-caret-line pane) nil)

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
        (eikonal.editor.base::chat-transcript-document-boxes pane) nil))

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
             (and ink (eq ink (eikonal.editor.base::chat-error-ink)))))))

;;; 实时思考行：模型正在生成时显示在视图末尾，带图标、灰字。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (eikonal.chat:chat-append-message session :user "在吗？" :kind :text)
  (eikonal.chat:chat-session-note-live-reasoning session "正在想一个很长的回答。")
  (setf (eikonal.chat:chat-session-state session) :running
        (eikonal.editor.base::frame-chat-session frame) session
        (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (let* ((view (eikonal.editor.base::build-chat-transcript-buffer-view frame))
         (text (eikonal.editor.base::chat-transcript-buffer-view-text view))
         (metas (eikonal.editor.base::chat-transcript-buffer-view-line-meta view)))
    (check "实时思考行在视图末尾（占位；正文由显示层单独画）"
           (and (search "思考（实时）" text)
                (search "…" text)))
    (check "实时思考行带图标"
           (find-if (lambda (meta) (eq (getf meta :icon) :think))
                    (loop for meta across metas collect meta)))))

;;; document 模式：实时正文**不进**视图指纹。
;;;
;;; 用户 2026-10-26 报「还在思考的时候，光标上下移动卡顿」：实时正文的长度/哈希以前
;;; 也在指纹里，模型每吐一片就整页重排 + 重画一次。document 模式现在把它画成一条单独
;;; 的记录（CHAT-DOCUMENT-DRAW-LIVE-LINE），指纹只留「有没有这一行」。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (eikonal.chat:chat-append-message session :user "在吗？" :kind :text)
  (eikonal.chat:chat-session-note-live-reasoning session "第一片思考。")
  (setf (eikonal.chat:chat-session-state session) :running
        (eikonal.editor.base::frame-chat-session frame) session
        (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (let ((before (eikonal.editor.base::chat-transcript-buffer-view-signature frame)))
    (eikonal.chat:chat-session-note-live-reasoning session "又吐了一片，而且长了很多。")
    (check "document 模式：实时正文变了，视图指纹不变（不重排整页）"
           (equal before
                  (eikonal.editor.base::chat-transcript-buffer-view-signature frame)))
    (let ((live-text (eikonal.editor.base::chat-document-live-text pane session)))
      (check "实时行按会话当前正文单独取（不是视图里的占位）"
             (and live-text
                  (search "思考（实时）" live-text)
                  (search "又吐了一片" live-text))
             (format nil "~s" live-text)))
    (eikonal.chat:chat-session-clear-live-reasoning session)
    (check "实时行该消失时指纹改变（布局要删掉那一行）"
           (not (equal before
                       (eikonal.editor.base::chat-transcript-buffer-view-signature frame))))))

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

;;; info 行 / 顶栏：目录、模型、思考强度都要能报出来（假后端，不连网络）。
(defclass status-probe-backend () ())

(defmethod eikonal.chat:chat-backend-status ((backend status-probe-backend) session)
  (declare (ignore backend session))
  (list :identity "助手" :mode :standard
        :model "DeepSeek-V41-Flash" :state :running
        :subagents 2 :jobs 1))

(defmethod eikonal.chat:chat-backend-model ((backend status-probe-backend))
  (declare (ignore backend))
  "DeepSeek-V41-Flash")

(defmethod eikonal.chat:chat-backend-reasoning-effort ((backend status-probe-backend))
  (declare (ignore backend))
  "high")

(let* ((backend (make-instance 'status-probe-backend))
       (session (eikonal.chat:make-chat-session
                 :anchor #p"/tmp/eikonal-status-audit/" :backend backend))
       (frame (make-instance 'eikonal.editor.base::eikonal))
       (pane (make-instance 'eikonal.editor.base::info-pane)))
  (setf (eikonal.editor.base::frame-chat-session frame) session)
  (let ((line (eikonal.editor.base::chat-directory-and-model-line pane session)))
    (check "info 行有目录"
           (and line (search "/tmp/eikonal-status-audit/" line)))
    (check "info 行有模型和思考强度"
           (and line (search "DeepSeek-V41-Flash · 思考强度 高" line))))
  (let* ((data (eikonal.editor.base::ai-status-data frame))
         (right (eikonal.editor.base::ai-status-right-pieces data)))
    (check "顶栏不再重复模型名"
           (null (getf data :model)))
    (check "顶栏右边画子代理与后台计数"
           (equal (mapcar #'eikonal.editor.base::ai-status-piece-text right)
                  '("子代理 2" "后台 1")))
    ;; 用户 2026-10-26：跑起来时右上角再写「运行中」和左下角的「深度求索中」重复了。
    (check "跑着也不在右上角写「运行中」"
           (null (find "运行中" right
                       :key #'eikonal.editor.base::ai-status-piece-text
                       :test #'search))))
  ;; 编辑区展开时，聊天 info 只写模型 + 强度，目录归右侧编辑 info。
  (setf (eikonal.editor.base::frame-editor-visible-p frame) t)
  (let ((out (make-string-output-stream)))
    (eikonal.editor.base::display-chat-info frame out)
    (let ((line (get-output-stream-string out)))
      (check "编辑区展开时 info 只有模型和强度"
             (and (search "DeepSeek-V41-Flash · 思考强度 高" line)
                  (null (search "/tmp/eikonal-status-audit/" line)))))))

;;; 启动路径：没有编辑窗格时 refresh-chat-panel 也要给 frame 挂上会话（否则 info 只剩
;;; 「写一条给 AI」、顶栏没有身份/模型）。
(let ((frame (make-instance 'eikonal.editor.base::eikonal)))
  (eikonal.editor.base::refresh-chat-panel frame)
  (let ((session (eikonal.editor.base::frame-chat-session frame)))
    (check "无编辑窗格时 refresh-chat-panel 也建会话" (not (null session)))
    (check "启动会话锚到当前进程目录"
           (and session
                (string= (namestring (eikonal.chat:chat-session-anchor session))
                         (namestring (uiop:getcwd)))))))

;;; 屏幕行度量缓存：长会话重画只重量新增/变化的行。以前每帧对 1.8 万行跑一遍
;;; 字体度量，收尾整段重放要 1–2 秒。
(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane))
       (paragraph (format nil "~{~a ~}"
                          (loop repeat 24 collect "一段用于测量屏幕行度量缓存的中文正文。"))))
  (setf (eikonal.editor.base::frame-chat-session frame) session
        (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (dotimes (i 60)
    (eikonal.chat:chat-append-message
     session (if (evenp i) :user :assistant)
     (if (evenp i) paragraph (format nil "**回答 ~d**~%~a" i paragraph))
     :kind :text :final-p (oddp i)))
  (let* ((view (eikonal.editor.base::build-chat-transcript-buffer-view frame))
         (entries (eikonal.editor.base::chat-transcript-buffer-entries pane view 868))
         (cache (eikonal.editor.base::chat-transcript-entry-metrics-cache pane))
         (first-entry (first entries)))
    (dolist (entry entries)
      (eikonal.editor.base::chat-transcript-entry-metrics pane entry))
    (check "屏幕行度量按 entry 缓存"
           (= (hash-table-count cache) (length entries))
           (format nil "cache=~d entries=~d"
                   (hash-table-count cache) (length entries)))
    (check "同一 entry 的度量是同一份缓存对象"
           (eq (eikonal.editor.base::chat-transcript-entry-metrics pane first-entry)
               (eikonal.editor.base::chat-transcript-entry-metrics pane first-entry)))
    (eikonal.chat:chat-append-message session :assistant "追加一条" :kind :text :final-p t)
    (setf (eikonal.editor.base::chat-transcript-buffer-view pane) nil
          (eikonal.editor.base::chat-transcript-buffer-view-stamp pane) nil)
    (let* ((view2 (eikonal.editor.base::build-chat-transcript-buffer-view frame))
           (entries2 (eikonal.editor.base::chat-transcript-buffer-entries pane view2 868))
           (old-count (hash-table-count cache))
           (new-entry-count (- (length entries2) (length entries))))
      (dolist (entry entries2)
        (eikonal.editor.base::chat-transcript-entry-metrics pane entry))
      (check "追加消息只量新增/变化的屏幕行，不把整段历史重量一遍"
             (< (- (hash-table-count cache) old-count) (length entries2))
             (format nil "新增 entry=~d，新增缓存=~d（总 entry=~d）"
                     new-entry-count (- (hash-table-count cache) old-count)
                     (length entries2)))
      (check "追加后旧 entry 的度量仍复用"
             (eq (eikonal.editor.base::chat-transcript-entry-metrics pane first-entry)
                 (gethash first-entry cache))))))

(format t "~&@@@ ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
