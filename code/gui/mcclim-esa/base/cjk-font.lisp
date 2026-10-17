;;; 正文字体：中英文**同一套** —— 系统里的 Noto Sans CJK SC（黑体，和思源黑体
;;; 是同一套设计）。
;;;
;;; 正文（编辑器、聊天、迷你缓冲）的族是 McCLIM 那个 :FIX。原来它映射到 cl-dejavu
;;; 的 DejaVu Sans Mono：拉丁走 DejaVu，DejaVu 没有的汉字才由退回字体补 —— 两套
;;; 设计混在一行里。现在把 :FIX 的 :ROMAN / :BOLD 直接注册到 **Noto Sans Mono CJK
;;; SC** 上（Regular / Bold），拉丁与汉字同族：拉丁半宽（500/1000）、汉字全宽
;;; （1000/1000），等宽网格不破，中英并排也不再换脸。
;;;
;;; 为什么是 **Mono** 那一张脸：Noto Sans CJK SC（比例那张）的拉丁宽度不一，正文
;;; 是逐字等宽的网格（见 motion-table.lisp），换了它列就对不齐。.ttc 里 Mono SC 是
;;; 第 7 张脸（JP 5 / KR 6 / SC 7 / TC 8 / HK 9），Bold 那份同序。
;;;
;;; 为什么不能只靠 zpb-ttf 改映射：Noto Sans CJK 是 OpenType/PostScript（CFF）的
;;; .ttc，zpb-ttf 打不开。字体层为此有 FreeType 那条路（*FREETYPE-FAMILIES/FACES*），
;;; 这里只定「:FIX 的哪几个 face 用哪一份」。
;;;
;;; Noto Mono 没有的字符（面板那几个单字符图标 ⚛ ⌕ ❯ ✎ ✦、emoji）退回 **DejaVu
;;; Sans Mono**（zpb-ttf 的 .ttf）：这条「FreeType 主字体缺字 → zpb-ttf 退回」是
;;; 2026-10-16 随这次换字体一起加的（见 mcclim 的 freetype-font.lisp 与
;;; *TRUETYPE-FALLBACK-FONT-PATHNAME*）。
;;;
;;; 斜体仍是 DejaVu 的 Oblique：Noto CJK 没有斜体那张脸，映射过去只能拿 Regular
;;; 硬顶（斜体记号就没了）。所以 :FIX 的 :ITALIC / (:BOLD :ITALIC) 不在这里注册，
;;; 照旧走 zpb-ttf 的 DejaVu Oblique；其中的汉字再走下面那条 FreeType 逐字退回。
;;;
;;; 机器上没有这些文件时不装，行为与从前一样（正文退回 DejaVu；汉字退回 GBSN00LP
;;; 宋体）。
(cl:in-package #:eikonal.clim.base)

;;; ---------------------------------------------------------------------------
;;; 正文的 :FIX 族：拉丁也换成 Noto Sans Mono CJK SC
;;; ---------------------------------------------------------------------------

(defparameter *body-font-source*
  (cons #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc" 7)
  "正文 :FIX :ROMAN 用哪份字体：(路径 . 集合内的脸序号)。Noto Sans Mono CJK SC 的
Regular 是 /usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc 里的脸 7
（JP 5 / KR 6 / SC 7 / TC 8 / HK 9）。")

(defparameter *body-bold-font-source*
  (cons #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc" 7)
  "正文 :FIX :BOLD 用哪份字体：(路径 . 集合内的脸序号)。Noto Sans Mono CJK SC 的
Bold 是 /usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc 里的脸 7。")

(defparameter *body-fallback-font-pathname*
  #p"/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"
  "正文里 Noto Mono 没有的字由谁画：zpb-ttf 的 DejaVu Sans Mono。面板那几个单字符
图标（⚛ ⌕ ❯ ✎ ✦）与 emoji 都不在 Noto Sans CJK 里，换字体前它们在 DejaVu 里；
这条退回让它们照旧画得出来（见 mcclim 的 freetype-font.lisp）。")

(defun install-body-font ()
  "把正文的 :FIX :ROMAN / :BOLD 指到 Noto Sans Mono CJK SC，并装好它的缺字退回。

两个 .ttc 都在才换；缺一份就那一份不换（照旧 zpb-ttf 的 DejaVu）。缺字退回那份
是 zpb-ttf 的 .ttf，文件不在就不装（Noto 没有的字画成 .notdef 空框，与从前一样）。"
  (let ((regular (and (probe-file (car *body-font-source*)) *body-font-source*))
        (bold (and (probe-file (car *body-bold-font-source*)) *body-bold-font-source*)))
    (when regular
      (pushnew (cons '(:fix :roman)
                     (list :path (car regular) :index (cdr regular)))
               eikonal.mcclim.truetype:*freetype-families/faces*
               :test #'equal :key #'car))
    (let ((bold-source (or bold regular)))
      (when bold-source
        (pushnew (cons '(:fix :bold)
                       (list :path (car bold-source) :index (cdr bold-source)))
                 eikonal.mcclim.truetype:*freetype-families/faces*
                 :test #'equal :key #'car)))
    (setf eikonal.mcclim.truetype:*truetype-fallback-font-pathname*
          (and (probe-file *body-fallback-font-pathname*)
               *body-fallback-font-pathname*))
    (not (null regular))))

;;; ---------------------------------------------------------------------------
;;; 其余 zpb-ttf 主字体（斜体、:SERIF / :SANS-SERIF）的汉字退回
;;; ---------------------------------------------------------------------------

(defparameter *cjk-fallback-font-source*
  (cons #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc" 2)
  "缺字时用哪份字体补：(路径 . 集合内的脸序号)。Noto Sans CJK SC 的 Regular 是
/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc 里的脸 2（JP 0 / KR 1 /
SC 2 / TC 3 / HK 4）。")

(defun install-cjk-fallback-font ()
  "把 *CJK-FALLBACK-FONT-SOURCE* 装进字体层的 FreeType 逐字退回，返回装上了没有。
文件不在就什么都不装（正文退回 zpb-ttf 那份宋体）。"
  (setf eikonal.mcclim.truetype:*freetype-fallback-font-source*
        (and (probe-file (car *cjk-fallback-font-source*))
             *cjk-fallback-font-source*))
  (not (null eikonal.mcclim.truetype:*freetype-fallback-font-source*)))

;;; 加载即装两件事：正文的族换成 Noto Mono、缺字退回装好。想再换字体：改上面的
;;; 参数，再调 INSTALL-BODY-FONT / INSTALL-CJK-FALLBACK-FONT（在
;;; ~/.eikonal.d/config.lisp 里也行）。
(install-cjk-fallback-font)
(install-body-font)
