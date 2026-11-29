;;; 正文字体：中英文**同一套** —— 系统里的 Noto Sans CJK SC（黑体，和思源黑体
;;; 是同一套设计）。
;;;
;;; 正文（编辑器、聊天、迷你缓冲）的族是 CLIM 那个 :FIX。原来它映射到 cl-dejavu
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
;;; 2026-10-16 随这次换字体一起加的（见 clim 的 freetype-font.lisp 与
;;; *TRUETYPE-FALLBACK-FONT-PATHNAME*）。
;;;
;;; 斜体仍是 DejaVu 的 Oblique：Noto CJK 没有斜体那张脸，映射过去只能拿 Regular
;;; 硬顶（斜体记号就没了）。所以 :FIX 的 :ITALIC / (:BOLD :ITALIC) 不在这里注册，
;;; 照旧走 zpb-ttf 的 DejaVu Oblique；其中的汉字再走下面那条 FreeType 逐字退回。
;;;
;;; 机器上没有这些文件时不装，行为与从前一样（正文退回 DejaVu；汉字退回 GBSN00LP
;;; 宋体）。
(cl:in-package #:eikonal.editor.base)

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
这条退回让它们照旧画得出来（见 clim 的 freetype-font.lisp）。")

(defun install-body-font ()
  "把正文的 :FIX :ROMAN / :BOLD 指到 Noto Sans Mono CJK SC，并装好它的缺字退回。

两个 .ttc 都在才换；缺一份就那一份不换（照旧 zpb-ttf 的 DejaVu）。缺字退回那份
是 zpb-ttf 的 .ttf，文件不在就不装（Noto 没有的字画成 .notdef 空框，与从前一样）。"
  (let ((regular (and (probe-file (car *body-font-source*)) *body-font-source*))
        (bold (and (probe-file (car *body-bold-font-source*)) *body-bold-font-source*)))
    (when regular
      (pushnew (cons '(:fix :roman)
                     (list :path (car regular) :index (cdr regular)))
               eikonal.clim.truetype:*freetype-families/faces*
               :test #'equal :key #'car))
    (let ((bold-source (or bold regular)))
      (when bold-source
        (pushnew (cons '(:fix :bold)
                       (list :path (car bold-source) :index (cdr bold-source)))
                 eikonal.clim.truetype:*freetype-families/faces*
                 :test #'equal :key #'car)))
    (setf eikonal.clim.truetype:*truetype-fallback-font-pathname*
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
  (setf eikonal.clim.truetype:*freetype-fallback-font-source*
        (and (probe-file (car *cjk-fallback-font-source*))
             *cjk-fallback-font-source*))
  (not (null eikonal.clim.truetype:*freetype-fallback-font-source*)))

;;; ---------------------------------------------------------------------------
;;; Emoji / 符号的 FreeType 退回
;;; ---------------------------------------------------------------------------
;;;
;;; Noto Sans CJK 不含 emoji；NotoColorEmoji 是 CBDT 彩色位图，FreeType 这条按 8 位
;;; 遮罩取字形的路画不出来。所以另外装两张**单色**字体：
;;;   - Noto Emoji（全量 emoji，单色，装在 ~/.local/share/fonts/）
;;;   - Symbola（Unicode 9 的 emoji + 大量符号，系统/用户字体目录）
;;; 再加系统自带的 Noto Sans Symbols2（单色符号）兜底。
;;;
;;; 顺序排在 CJK 退回之后：汉字不走这里，只有 CJK 也没有的字（emoji、杂项符号）
;;; 才轮到这里。
;;;
;;; 用 fc-match 按族名取文件，发行版换了文件名也能找到；取不到再用固定路径试。

(defparameter *emoji-fallback-font-families*
  '("Noto Emoji" "Symbola" "Noto Sans Symbols2")
  "缺 emoji/符号时按这个顺序找字体（fc-match 查询串）。")

(defparameter *emoji-fallback-font-pathnames*
  (list (merge-pathnames ".local/share/fonts/NotoEmoji.ttf"
                         (user-homedir-pathname))
        (merge-pathnames ".local/share/fonts/Symbola_hint.ttf"
                         (user-homedir-pathname))
        #p"/usr/share/fonts/truetype/ancient-scripts/Symbola_hint.ttf"
        #p"/usr/share/fonts/truetype/noto/NotoSansSymbols2-Regular.ttf")
  "fc-match 找不到时直接试的文件（用户字体目录优先）。")

(defun emoji-fallback-font-pathnames ()
  "一份去重后的 emoji/符号字体文件列表（单色优先，彩色位图字体跳过）。

NOTO COLOR EMOJI 是 CBDT 位图字体，FreeType 这条按任意像素大小取字形的路打不开
（error 23），放进链里会让整段文字渲染报错。按族名 fc-match 时 Noto Emoji 会
模糊命中它，所以显式路径排前面，并且按文件名把 ColorEmoji 排除掉。"
  (remove-duplicates
   (remove nil
           (append
            ;; 显式装好的单色字体优先：用户字体目录里的 Noto Emoji / Symbola。
            (loop for path in *emoji-fallback-font-pathnames*
                  when (probe-file path) collect path)
            (loop for family in *emoji-fallback-font-families*
                  for path = (ignore-errors
                               (eikonal.clim.truetype:find-fontconfig-font family))
                  when (and path
                            (probe-file path)
                            (not (search "ColorEmoji" (namestring path)
                                         :test #'char-equal)))
                    collect path)))
   :test #'equal))

(defun install-emoji-fallback-fonts ()
  "把单色 emoji/符号字体装进 FreeType 的逐字退回；返回装上了几张。"
  (let ((paths (emoji-fallback-font-pathnames)))
    (setf eikonal.clim.truetype:*freetype-fallback-font-sources*
          (mapcar (lambda (path) (cons path 0)) paths))
    (length paths)))

;;; 加载即装三件事：正文的族换成 Noto Mono、缺字退回装好、emoji 退回装好。
;;; 想再换字体：改上面的参数，再调 INSTALL-BODY-FONT / INSTALL-CJK-FALLBACK-FONT /
;;; INSTALL-EMOJI-FALLBACK-FONTS（在 ~/.eikonal.d/config.lisp 里也行）。
(install-cjk-fallback-font)
(install-body-font)
(install-emoji-fallback-fonts)
