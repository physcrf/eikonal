;;; 审计：eikonal 的**正文字体**（编辑器、聊天、迷你缓冲）中英文同一套 —— 系统里的
;;; **Noto Sans Mono CJK SC**（黑体），**无窗**。
;;;
;;; 用户 2026-10-16 先要「把中文字体改成 Noto Sans 黑体」，随即说「把英文字体一起更换了」：
;;; 原来正文的 :FIX 映射到 DejaVu Sans Mono（拉丁 DejaVu、汉字才由 Noto 逐字退回，见
;;; documentation/local-progress.md §8 2026-10-16），两套设计混在一行。现在 :FIX 的
;;; :ROMAN / :BOLD 直接注册到 Noto Sans **Mono** CJK SC（.ttc 脸 7；Bold 同序），
;;; 拉丁半宽、汉字全宽，等宽网格不破。Noto Mono 没有的图标字符（⚛ ⌕ ❯ ✎ ✦）与 emoji
;;; 由字体层一条新的「FreeType 主字体缺字 → zpb-ttf 退回」交给 DejaVu Sans Mono。
;;;
;;; 这份审计不开窗就把它钉住：
;;;
;;;   1. 正文映射装在 FreeType 表上：:FIX :ROMAN → NotoSansCJK-Regular.ttc 脸 7、
;;;      :FIX :BOLD → NotoSansCJK-Bold.ttc 脸 7；缺字退回指到 DejaVuSansMono.ttf；
;;;   2. 正文的拉丁「A」位图**一模一样**于同一份 Noto Mono Regular 画的 —— 换的就是它；
;;;   3. 正文的拉丁「A」位图**不同于** DejaVu 画的 —— 证明不再是 DejaVu；
;;;   4. 正文的汉字「中」也由同一份 Noto Mono 画（与拉丁同族），宽度是一整个全角；
;;;   5. 等宽没破：拉丁半宽 = 全角的一半，'M'/'i' 同宽；
;;;   6. :FIX :BOLD 是 Noto Mono 的真 Bold（位图同 Bold 参考、比 Regular 暗）；
;;;   7. Noto Mono 没有的图标（⚛ ⌕ ❯ ✎ ✦）仍画得出来，且就是 DejaVu 画的（缺字退回）；
;;;   8. 其余 zpb-ttf 主字体（斜体）的汉字退回照旧：:FIX :ITALIC 的「中」== Noto SC
;;;      Regular（脸 2）画的，*FREETYPE-FALLBACK-FONT-SOURCE* 仍指在那里；
;;;   9. Noto 与 DejaVu 都没有的字（emoji）照旧不炸。
;;;
;;;   sbcl --non-interactive --load check-body-font.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim" :silent t)
  (ql:quickload "eikonal.mcclim.raster.image" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun render-glyph (text-style char)
  "把 CHAR 用 TEXT-STYLE 画成一张 80x80 的位图，返回那个 pattern。"
  (eikonal.mcclim.raster.image:with-output-to-rgba-pattern (stream :width 80 :height 80)
    (eikonal.clim:draw-text* stream (string char) 10 60 :text-style text-style)))

(defun pattern-bits (pattern)
  (climi::pattern-array pattern))

(defun pattern-ink-p (pattern)
  "这张位图里有没有不是全透明的像素（证明真画了东西，不是空框）。"
  (loop with array = (pattern-bits pattern)
        for i below (array-total-size array)
        thereis (plusp (ldb (byte 8 24) (row-major-aref array i)))))

(defun pattern-darkness (pattern)
  "整张位图里的暗像素个数（笔画越粗值越大，用来比 Bold 与 Regular）。"
  (loop with array = (pattern-bits pattern)
        for i below (array-total-size array)
        count (< (ldb (byte 8 16) (row-major-aref array i)) 128)))

(defun measure-width (text-style text)
  "用 TEXT-STYLE 量 TEXT 的宽度（RasterImage 后端，量之前会真的做一次字体映射）。"
  (let ((width nil))
    (eikonal.mcclim.raster.image:with-output-to-rgba-pattern (stream :width 400 :height 80)
      (eikonal.clim:with-drawing-options (stream :text-style text-style)
        (setf width (eikonal.clim:stream-string-width stream text))))
    width))

;;; 对照组：同一份 Noto Sans Mono CJK SC 的 Regular / Bold，Noto Sans CJK SC 的 Regular
;;; （斜体退回那份），以及旧的 DejaVu Sans Mono。
(pushnew (cons '(:noto-mono :roman)
               (list :path #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
                     :index 7))
         eikonal.mcclim.truetype:*freetype-families/faces*
         :test #'equal :key #'car)

(pushnew (cons '(:noto-mono :bold)
               (list :path #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc"
                     :index 7))
         eikonal.mcclim.truetype:*freetype-families/faces*
         :test #'equal :key #'car)

(pushnew (cons '(:noto-reg :roman)
               (list :path #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc"
                     :index 2))
         eikonal.mcclim.truetype:*freetype-families/faces*
         :test #'equal :key #'car)

(pushnew (cons '(:dejavu-mono :roman)
               #p"/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf")
         eikonal.mcclim.truetype:*families/faces*
         :test #'equal :key #'car)

;;; ---------------------------------------------------------------------------
;;; 1. 映射装在 FreeType 表上、缺字退回指到 DejaVu
;;; ---------------------------------------------------------------------------

(let ((roman (assoc '(:fix :roman)
                    eikonal.mcclim.truetype:*freetype-families/faces* :test #'equal))
      (bold (assoc '(:fix :bold)
                   eikonal.mcclim.truetype:*freetype-families/faces* :test #'equal)))
  (check "正文 :FIX :ROMAN 在 FreeType 表上、指到 NotoSansCJK-Regular.ttc 脸 7（Noto Mono SC）"
         (and roman
              (search "NotoSansCJK-Regular" (namestring (getf (cdr roman) :path)))
              (eql (getf (cdr roman) :index) 7))
         (format nil "~s" (cdr roman)))
  (check "正文 :FIX :BOLD 在 FreeType 表上、指到 NotoSansCJK-Bold.ttc 脸 7（Noto Mono SC Bold）"
         (and bold
              (search "NotoSansCJK-Bold" (namestring (getf (cdr bold) :path)))
              (eql (getf (cdr bold) :index) 7))
         (format nil "~s" (cdr bold)))
  (check "斜体不在 FreeType 表上（Noto 没有斜体，仍走 DejaVu Oblique）"
         (null (assoc '(:fix :italic)
                      eikonal.mcclim.truetype:*freetype-families/faces* :test #'equal))))

(let ((fallback eikonal.mcclim.truetype:*truetype-fallback-font-pathname*))
  (check "缺字退回装上了（*TRUETYPE-FALLBACK-FONT-PATHNAME* 非空）"
         (not (null fallback))
         (format nil "~s" fallback))
  (check "缺字退回指到 DejaVuSansMono.ttf（Noto 没有的图标由它画）"
         (and fallback (search "DejaVuSansMono" (namestring fallback)))
         (format nil "~s" fallback)))

;;; ---------------------------------------------------------------------------
;;; 2–5. 拉丁换成 Noto Mono、不再是 DejaVu；汉字同族；半宽/全宽
;;; ---------------------------------------------------------------------------

(let* ((body (eikonal.clim:make-text-style :fix :roman 34))
       (body-a (pattern-bits (render-glyph body #\A)))
       (noto-a (pattern-bits (render-glyph (eikonal.clim:make-text-style :noto-mono :roman 34)
                                           #\A)))
       (dejavu-a (pattern-bits (render-glyph (eikonal.clim:make-text-style :dejavu-mono :roman 34)
                                             #\A)))
       (body-cjk (pattern-bits (render-glyph body #\中)))
       (noto-cjk (pattern-bits (render-glyph (eikonal.clim:make-text-style :noto-mono :roman 34)
                                             #\中))))
  (check "正文的拉丁「A」与 Noto Sans Mono CJK SC 画的逐像素一致（换的就是它）"
         (equalp body-a noto-a))
  (check "正文的拉丁「A」与旧的 DejaVu 画的不同（不再是 DejaVu）"
         (not (equalp body-a dejavu-a)))
  (check "正文的汉字「中」与拉丁同族（Noto Mono）画的，逐像素一致"
         (equalp body-cjk noto-cjk))
  (check "正文的「中」真画出来了、有墨"
         (pattern-ink-p (render-glyph body #\中))))

(let* ((body (eikonal.clim:make-text-style :fix :roman 34))
       (latin (measure-width body "A"))
       (cjk (measure-width body "中"))
       (four (measure-width body "AAAA"))
       (m (measure-width body "M"))
       (i (measure-width body "i")))
  (check "拉丁是一个半宽格（34 号下 17 像素）" (eql latin 17)
         (format nil "~a" latin))
  (check "汉字是一整个全角（34 号下 34 像素）" (eql cjk 34)
         (format nil "~a" cjk))
  (check "全角 = 两个半宽（等宽网格不破）" (eql cjk (* 2 latin))
         (format nil "~a vs 2×~a" cjk latin))
  (check "四个拉丁正好四格" (eql four (* 4 latin))
         (format nil "~a vs 4×~a" four latin))
  (check "等宽：'M' 与 'i' 同宽" (eql m i)
         (format nil "M=~a i=~a" m i)))

;;; ---------------------------------------------------------------------------
;;; 6. :FIX :BOLD 是 Noto Mono 的真 Bold
;;; ---------------------------------------------------------------------------

(let* ((bold (render-glyph (eikonal.clim:make-text-style :fix :bold 34) #\A))
       (roman (render-glyph (eikonal.clim:make-text-style :fix :roman 34) #\A))
       (noto-bold (render-glyph (eikonal.clim:make-text-style :noto-mono :bold 34) #\A)))
  (check "正文 Bold 与 Noto Mono Bold 参考逐像素一致"
         (equalp (pattern-bits bold) (pattern-bits noto-bold)))
  (check "正文 Bold 比 Regular 暗像素多（真的是 Bold 字重）"
         (> (pattern-darkness bold) (pattern-darkness roman))
         (format nil "Bold ~d vs Regular ~d"
                 (pattern-darkness bold) (pattern-darkness roman))))

;;; ---------------------------------------------------------------------------
;;; 7. Noto Mono 没有的图标仍画得出来，且是 DejaVu 画的（缺字退回）
;;; ---------------------------------------------------------------------------

(dolist (char (list #\u269B #\u2315 #\u276F #\u270E #\u2726))
  (let* ((body (eikonal.clim:make-text-style :fix :roman 34))
         (icon (render-glyph body char))
         (dejavu (render-glyph (eikonal.clim:make-text-style :dejavu-mono :roman 34) char)))
    (check (format nil "图标 ~s 仍有墨（缺字退回接住了）" char)
           (pattern-ink-p icon))
    (check (format nil "图标 ~s 与 DejaVu 参考逐像素一致" char)
           (equalp (pattern-bits icon) (pattern-bits dejavu)))))

;;; ---------------------------------------------------------------------------
;;; 8. 其余 zpb-ttf 主字体（斜体）的汉字退回照旧：:FIX :ITALIC 的「中」== Noto SC Regular
;;; ---------------------------------------------------------------------------

(let ((source eikonal.mcclim.truetype:*freetype-fallback-font-source*))
  (check "zpb-ttf 主字体的汉字退回仍装着（*FREETYPE-FALLBACK-FONT-SOURCE* 非空）"
         (not (null source))
         (format nil "~s" source))
  (check "汉字退回指到 NotoSansCJK-Regular.ttc 脸 2（Noto Sans CJK SC Regular）"
         (and source
              (search "NotoSansCJK-Regular" (namestring (car source)))
              (eql (cdr source) 2))
         (format nil "~s" source)))

(let ((italic-cjk (pattern-bits (render-glyph (eikonal.clim:make-text-style :fix :italic 34)
                                              #\中)))
      (noto-cjk (pattern-bits (render-glyph (eikonal.clim:make-text-style :noto-reg :roman 34)
                                            #\中))))
  (check "斜体正文（DejaVu 主字体）的「中」== Noto Sans CJK SC Regular 画的"
         (equalp italic-cjk noto-cjk)))

;;; ---------------------------------------------------------------------------
;;; 9. Noto 与 DejaVu 都没有的字（emoji）照旧不炸
;;; ---------------------------------------------------------------------------

(check "Noto / DejaVu 都没有的 emoji 量宽度不报错（退回老路，宽度可以是 0）"
       (handler-case
           (let ((w (measure-width (eikonal.clim:make-text-style :fix :roman 34)
                                   (string (code-char #x1F600)))))
             (integerp w))
         (error (c) (format t "~&@@@   ~a~%" c) nil)))

(format t "~&@@@ ===== 合计 ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
