;;; 审计：聊天面板里助手回答的标题（「大字」）用**真正的粗体黑体**，**无窗**。
;;;
;;; 用户 2026-10-13 先说「回复里面的大字应该用黑体」，又嫌不够黑；查清楚之后发现系统里
;;; 其实有粗体中文（Noto Sans CJK SC Bold 等），只是它们是 OpenType/PostScript（CFF）
;;; 轮廓，CLIM 原来的 zpb-ttf 字体层读不了。现在字体层多了 FreeType 这条路
;;; （extensions/fonts/freetype-font.lisp），标题直接映射到系统里那份 **Bold**。
;;;
;;; 这份审计不开窗就把它钉住：
;;;
;;;   1. :HEI 族注册在 FreeType 那张表（*FREETYPE-FAMILIES/FACES*）上，五个 face 都指到
;;;      Noto Sans CJK SC Bold（.ttc 索引 2），不是 zpb-ttf 的退回表；
;;;   2. 标题 run 的样式族是 :HEI、字号是放大那档；正文 run 不给 FAMILY，族仍是 :FIX；
;;;   3. RasterImage 后端下，标题黑体与正文的缺字退回字体画同一个「中」**位图不同**、
;;;      两边都有墨（正文 2026-10-16 起是 Noto Sans **Mono** CJK SC Regular，见
;;;      check-body-font.lisp）；
;;;   4. **真的更黑**：同一份 Noto Sans CJK 的 Bold 与 Regular 两个 face 比，标题那档的
;;;      暗像素明显更多（证明用的是 Bold 字重，不是名字里带 Bold 的 Regular）；
;;;   5. 五个 face 与标题里嵌 `**加粗**` 的 run 都映射得开（不报 can't map the text style）。
;;;
;;;   sbcl --non-interactive --load check-chat-heading-font.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(load (merge-pathnames "audit-support.lisp" *load-truename*))
(defun hei-entry (face)
  (assoc (list :hei face) eikonal.clim.truetype:*freetype-families/faces* :test #'equal))

(defun register-regular-comparison ()
  "把同一份 Noto Sans CJK 的 Regular 注册成 :HEI-REG，用来证明标题那档确实是 Bold。"
  (pushnew (cons '(:hei-reg :roman)
                 (list :path #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
                       :index 2))
           eikonal.clim.truetype:*freetype-families/faces*
           :test #'equal :key #'car))

(defun render-glyph (text-style char)
  "把 CHAR 用 TEXT-STYLE 画成一张 80x80 的位图，返回那个 pattern。"
  (eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 80 :height 80)
    (eikonal.clim:draw-text* stream (string char) 10 60 :text-style text-style)))

(defun pattern-ink-p (pattern)
  "这张位图里有没有不是全透明的像素（证明真画了东西，不是空框）。"
  (let ((array (climi::pattern-array pattern)))
    (loop for i below (array-total-size array)
          thereis (plusp (ldb (byte 8 24) (row-major-aref array i))))))

(defun pattern-darkness (pattern)
  "整张位图里的**暗像素个数**（背景是灰的，取 R<128 只数笔画；笔画越粗值越大）。"
  (let ((array (climi::pattern-array pattern)) (count 0))
    (loop for i below (array-total-size array)
          for red = (ldb (byte 8 16) (row-major-aref array i))
          do (when (< red 128) (incf count)))
    count))

(defun measure-width (text-style text)
  "用 TEXT-STYLE 量 TEXT 的宽度（RasterImage 后端，量之前会真的做一次字体映射）。"
  (let ((width nil))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern (stream :width 400 :height 80)
      (eikonal.clim:with-drawing-options (stream :text-style text-style)
        (setf width (eikonal.clim:stream-string-width stream text))))
    width))

;;; ---------------------------------------------------------------------------
;;; 1. :HEI 注册在 FreeType 表上，五个 face 都指到 Noto Sans CJK SC Bold
;;; ---------------------------------------------------------------------------

(check ":HEI 族已注册（*CHAT-HEADING-FONT-FAMILY* 是 :HEI）"
       (eq eikonal.editor.base::*chat-heading-font-family* :hei)
       (format nil "~s" eikonal.editor.base::*chat-heading-font-family*))

(dolist (face '(:roman :bold :italic (:bold :italic) (:italic :bold)))
  (let* ((entry (hei-entry face))
         (source (cdr entry)))
    (check (format nil ":HEI 的 ~s face 指到 Noto Sans CJK SC Bold" face)
           (and source
                (search "NotoSansCJK-Bold" (namestring (getf source :path)))
                (eql (getf source :index) 2))
           (format nil "~s" source))))

(check "标题黑体不在 zpb-ttf 那张表里（不是退回的 LXGW）"
       (null (assoc '(:hei :roman) eikonal.clim.truetype:*families/faces* :test #'equal)))

;;; ---------------------------------------------------------------------------
;;; 2. 标题 run 换族、正文 run 不换
;;; ---------------------------------------------------------------------------

(let* ((base (eikonal.clim:make-text-style :fix :roman 26))
       (heading (eikonal.editor.base::chat-markdown-run-style
                 '(:text "标题") base 34 eikonal.editor.base::*chat-heading-font-family*))
       (body (eikonal.editor.base::chat-markdown-run-style
              '(:text "正文") base)))
  (check "标题 run 的族是 :HEI、字号是放大后的 34"
         (and (eq (eikonal.clim:text-style-family heading) :hei)
              (eql (eikonal.clim:text-style-size heading) 34))
         (format nil "~s" heading))
  (check "正文 run（不给 FAMILY）的族仍是 :FIX，没被牵连"
         (eq (eikonal.clim:text-style-family body) :fix)
         (format nil "~s" body)))

;; 增量按 *UI-SCALE* 缩放（见 CHAT-RENDER.LISP 的 +CHAT-HEADING-SIZE-STEPS+），
;; 所以这里断言 dsh web 的比例关系而不是绝对像素：正文 26/增量 13 在尺度 1.0 下
;; 是 39/35/33/26/26/26，尺度 0.8 下是 31/28/27/21/21/21。
(check "标题字号照 dsh web 的比例：H1..H6 递减、H4..H6 = 正文、H1 ≈ 1.5×正文"
       (destructuring-bind (h1 h2 h3 h4 h5 h6)
           (mapcar #'eikonal.editor.base::chat-heading-size '(1 2 3 4 5 6))
         (let ((body eikonal.editor.base::*font-size*))
           (and (> h1 h2 h3 h4)
                (= h4 h5 h6 body)
                (<= 140 (round (* 100 (/ h1 body))) 155))))
       (format nil "~s body=~s"
               (mapcar #'eikonal.editor.base::chat-heading-size '(1 2 3 4 5 6))
               eikonal.editor.base::*font-size*))

;;; ---------------------------------------------------------------------------
;;; 3. 真字体：标题黑体与正文的缺字退回字体画出来的「中」位图不同、都有墨
;;; ---------------------------------------------------------------------------

(let* ((body-style (eikonal.clim:make-text-style :fix :roman 34))
       (heading-style (eikonal.clim:make-text-style :hei :roman 34))
       (body-cjk (render-glyph body-style #\中))
       (heading-cjk (render-glyph heading-style #\中)))
  (check "正文的「中」真画出来了（正文退回字体有墨迹）"
         (pattern-ink-p body-cjk))
  (check "标题的「中」真画出来了（Noto 黑体有墨迹）"
         (pattern-ink-p heading-cjk))
  (check "同一个「中」：标题黑体与正文退回字体的位图不同"
         (not (equalp (climi::pattern-array body-cjk)
                      (climi::pattern-array heading-cjk)))))

;;; ---------------------------------------------------------------------------
;;; 4. 真的更黑：Noto Sans CJK 的 Bold 比 Regular 暗像素明显更多
;;; ---------------------------------------------------------------------------

(register-regular-comparison)

(let* ((bold (render-glyph (eikonal.clim:make-text-style :hei :roman 34) #\中))
       (regular (render-glyph (eikonal.clim:make-text-style :hei-reg :roman 34) #\中))
       (bold-ink (pattern-darkness bold))
       (regular-ink (pattern-darkness regular)))
  (check "标题那档（Noto Bold）比同族的 Regular 明显更黑"
         (> bold-ink (* 1.2 regular-ink))
         (format nil "Bold ~d vs Regular ~d" bold-ink regular-ink)))

;;; ---------------------------------------------------------------------------
;;; 5. 五个 face 都映射得开；标题里嵌 `**加粗**` 也不炸
;;; ---------------------------------------------------------------------------

(dolist (face '(:roman :bold :italic (:bold :italic) (:italic :bold)))
  (check (format nil "标题用 ~s face 能映射" face)
         (handler-case
             (progn (measure-width (eikonal.clim:make-text-style :hei face 34) "中") t)
           (error (c) (format t "~&@@@   ~a~%" c) nil))))

(check "标题里嵌 `**加粗**` 的 run 能映射（走的是 :HEI :BOLD）"
       (handler-case
           (let* ((base (eikonal.clim:make-text-style :fix :roman 26))
                  (style (eikonal.editor.base::chat-markdown-run-style
                          '(:text "加粗" :bold t) base 34
                          eikonal.editor.base::*chat-heading-font-family*)))
             (and (eq (eikonal.clim:text-style-family style) :hei)
                  (measure-width style "加粗")
                  t))
         (error (c) (format t "~&@@@   ~a~%" c) nil)))

(check "一个 CJK 标题字的宽度是一整个全角（34 像素）"
       (eql (measure-width (eikonal.clim:make-text-style :hei :roman 34) "中") 34)
       (format nil "~a" (measure-width (eikonal.clim:make-text-style :hei :roman 34) "中")))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
