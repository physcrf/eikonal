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

(defparameter *prose-font-source*
  (cons #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc" 2)
  "比例正文用的 Noto Sans CJK **SC** 比例脸（JP 0 / KR 1 / SC 2 / TC 3 / HK 4）。")

(defparameter *prose-bold-font-source*
  (cons #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Bold.ttc" 2)
  "比例正文的粗体：同一份 .ttc 里的 SC 比例脸。")

(defparameter *body-fallback-font-pathnames*
  (list #p"/usr/share/fonts/truetype/dejavu/DejaVuSansMono.ttf"
        #p"/usr/share/fonts/truetype/noto/NotoSansSymbols2-Regular.ttf"
        #p"/usr/share/fonts/truetype/ancient-scripts/Symbola_hint.ttf")
  "正文里主字体没有的字按顺序试这些 zpb-ttf 字体：DejaVu 先补面板图标/emoji，
Noto Sans Symbols2 与 Symbola 再补符号。文件不在就跳过（CG4.5 多级链）。")

(defparameter *body-fallback-font-pathname*
  (first *body-fallback-font-pathnames*)
  "旧单值别名（已退役为 *BODY-FALLBACK-FONT-PATHNAMES* 的第一项）；只为旧读者保留。")

; 正文族名改读 (UI-BODY-FONT-FAMILY)，见 APPEARANCE-UI.LISP。

(defun %register-body-face (key path &optional (index 0))
  "把 KEY 换成 PATH（集合内 INDEX），已有条目就地替换而不是再 push 一条。"
  (let ((entry (assoc key eikonal.clim.truetype:*freetype-families/faces*
                      :test #'equal)))
    (if entry
        (setf (cdr entry) (list :path path :index index))
        (push (cons key (list :path path :index index))
              eikonal.clim.truetype:*freetype-families/faces*))))

(defun %unregister-body-face (key)
  "去掉 KEY 的 FreeType 映射，让 :FIX 斜体回到 zpb-ttf 的 DejaVu。"
  (setf eikonal.clim.truetype:*freetype-families/faces*
        (remove key eikonal.clim.truetype:*freetype-families/faces*
                :key #'car :test #'equal)))

(defvar *fontconfig-face-cache* (make-hash-table :test #'equal)
  "查询串 → (:path 文件 :index 序号)。

`fc-match` 是**一次进程**（fork + exec + fontconfig 配置扫描，实测 ~23ms/次），而
每次：apply-theme、字体作用域重装、换主题，都会把同一批查询再问一遍。用户
2026-12-14「刚启动 eikonal 的时候输入框会很卡顿」的冷启动停顿就是这段：frame 线程在
启动那一秒里连着 fork 了 20+ 次 fc-match（打断采样抓到
`(UIOP/LAUNCH-PROGRAM \"fc-match\" \"-f\" \"%{file}\t%{index}\" \"Noto Sans CJK SC\")`）。

这里按查询串记住结果；成功的再落到状态目录，冷启动连第一次都不必再等子进程。")

(defun fontconfig-face-cache-file ()
  (merge-pathnames "font-match-cache.sexp"
                   ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
                   (or (ignore-errors (editor-state-directory))
                       (merge-pathnames ".eikonal.d/" (user-homedir-pathname)))))

(defun load-fontconfig-face-cache ()
  "把落盘的查询结果读回来；文件已经不在的条目丢掉（字体卸了/换了要重问）。"
  ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
  (ignore-errors
   (let ((file (fontconfig-face-cache-file)))
     (when (probe-file file)
       (with-open-file (in file :direction :input :if-does-not-exist nil)
         (let ((data (and in (read in nil nil))))
           (dolist (entry data)
             (let ((query (first entry))
                   (path (second entry))
                   (index (third entry)))
               (when (and (stringp query) (stringp path))
                 ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
                 (let ((true (ignore-errors (probe-file path))))
                   (when true
                     (setf (gethash query *fontconfig-face-cache*)
                           (list :path true :index (or index 0))))))))))))))

(defun save-fontconfig-face-cache ()
  "整表写回（最多几十条，整写比增量维护便宜）。"
  ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
  (ignore-errors
   (let* ((file (fontconfig-face-cache-file))
          (entries '()))
     (ensure-directories-exist file)
     (maphash (lambda (query entry)
                (let ((path (getf entry :path)))
                  (when path
                    (push (list query (namestring path) (getf entry :index 0)) entries))))
              *fontconfig-face-cache*)
     (with-open-file (out file :direction :output :if-exists :supersede
                               :if-does-not-exist :create)
       (with-standard-io-syntax (write entries :stream out))))))

(defun %fontconfig-face-query (query)
  "真的去问 fontconfig：QUERY → (values 文件 脸序号)，见 `%fontconfig-face'。"
  (let ((format-string (concatenate 'string "%{file}" (string #\Tab) "%{index}")))
    (multiple-value-bind (output errors code)
        ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
        (ignore-errors
          (uiop:run-program (list "fc-match" "-f" format-string query)
                            :output :string :input nil :error-output nil
                            :ignore-error-status t))
      (declare (ignore errors))
      (when (and output (eql code 0))
        (let ((tab (position #\Tab output)))
          (when tab
            ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
            (values (ignore-errors
                      (probe-file (string-trim '(#\Space #\Newline #\Return)
                                               (subseq output 0 tab))))
                    ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
                    (or (ignore-errors
                          (parse-integer output :start (1+ tab)
                                                :junk-allowed t))
                        0))))))))

(defun %fontconfig-face (query)
  "FONTCONFIG 查询串 QUERY → (values 文件 脸序号)。

和 EIKONAL.CLIM 的 FIND-FONTCONFIG-FONT 不同，这里一并取回集合内的 index：
Noto CJK 是 .ttc，SC 那张是 index 2（JP 是 0），只按 0 打开会拿到日文字形
（见 ~/.eikonal.d/config.lisp 里 :fix 的注释）。fc-match 的 `-f' 输出是
「文件<TAB>index」；fc-match 不在/查询失败时给 (values NIL 0)。

**同一查询只 fork 一次**：结果进 `*fontconfig-face-cache*` 并落盘。缓存里的路径先
probe 一遍，字体被卸掉就重新去问，不会拿着一条死路径不放。"
  (multiple-value-bind (entry found) (gethash query *fontconfig-face-cache*)
    (let ((path (and found (getf entry :path))))
      (cond
        ((and found (or (null path) (probe-file path)))
         (values path (getf entry :index 0)))
        (t
         (multiple-value-bind (path index) (%fontconfig-face-query query)
           (setf (gethash query *fontconfig-face-cache*)
                 (list :path path :index (or index 0)))
           (when path (save-fontconfig-face-cache))
           (values path (or index 0))))))))

(eval-when (:load-toplevel :execute)
  (load-fontconfig-face-cache))

;;; `EIKONAL.CLIM.TRUETYPE:FIND-FONTCONFIG-FONT` 是**另一条**查询（`fc-match -v 族名`，
;;; 输出整个字体信息，一次进程 ~50ms），它没有任何缓存 —— 上面那套只管 `-f`。启动时
;;; emoji 回退链按三个族各问一次，而 EMOJI-FALLBACK-FONT-PATHNAMES 又被两处调用
;;; （FONT-FALLBACK-SOURCES / INSTALL-EMOJI-FALLBACK-FONTS），冷启动那 1.2s 停顿里
;;; 6 份打断采样就落在它上面（startup-frame.txt 的 [启动采样]）。这里把答案按族名记
;;; 住（并落盘），和 `%FONTCONFIG-FACE` 一样：同一族只 fork 一次。

(defvar *fontconfig-font-path-cache* (make-hash-table :test #'equal)
  "族名 → 字体文件的绝对路径（NIL = 问过但没找到，也记住，免得反复 fork）。")

(defun fontconfig-font-path-cache-file ()
  (merge-pathnames "font-path-cache.sexp"
                   ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
                   (or (ignore-errors (editor-state-directory))
                       (merge-pathnames ".eikonal.d/" (user-homedir-pathname)))))

(defun load-fontconfig-font-path-cache ()
  "把落盘的查找结果读回来；文件已经不在的条目丢掉（字体卸了/换了要重问）。"
  ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
  (ignore-errors
   (let ((file (fontconfig-font-path-cache-file)))
     (when (probe-file file)
       (with-open-file (in file :direction :input :if-does-not-exist nil)
         (dolist (entry (and in (read in nil nil)))
           (let ((family (first entry))
                 (path (second entry)))
             (when (and (stringp family) (stringp path))
               ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
               (let ((true (ignore-errors (probe-file path))))
                 (when true
                   (setf (gethash family *fontconfig-font-path-cache*) true)))))))))))

(defun save-fontconfig-font-path-cache ()
  ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
  (ignore-errors
   (let* ((file (fontconfig-font-path-cache-file))
          (entries '()))
     (ensure-directories-exist file)
     (maphash (lambda (family path)
                (when path (push (list family (namestring path)) entries)))
              *fontconfig-font-path-cache*)
     (with-open-file (out file :direction :output :if-exists :supersede
                               :if-does-not-exist :create)
       (with-standard-io-syntax (write entries :stream out))))))

(defun %fontconfig-font-path (family)
  "族名 FAMILY 的字体文件路径（可能 NIL）；**同一族只 fork 一次** `fc-match -v'。

答案不一致时不缓存着改：命中的路径每次都 `probe-file' 验一遍，文件没了就重新问。"
  (let ((entry (gethash family *fontconfig-font-path-cache* 'missing)))
    (cond
      ((not (eq entry 'missing))
       (if (or (null entry) (probe-file entry))
           entry
           ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
           (let ((path (ignore-errors
                         (eikonal.clim.truetype:find-fontconfig-font family))))
             (setf (gethash family *fontconfig-font-path-cache*) path)
             (when path (save-fontconfig-font-path-cache))
             path)))
      (t
       ; swallow-ok: 字体发现/缓存未命中或失败时回落默认字体，下次重查
       (let ((path (ignore-errors
                     (eikonal.clim.truetype:find-fontconfig-font family))))
         (setf (gethash family *fontconfig-font-path-cache*) path)
         (when path (save-fontconfig-font-path-cache))
         path)))))

(eval-when (:load-toplevel :execute)
  (load-fontconfig-font-path-cache))

(defun %uninstall-font-family (family-key)
  "去掉 FAMILY-KEY 的全部 FreeType 映射，让该族回到 zpb-ttf/默认映射。"
  (dolist (face '(:roman :bold :italic :bold-italic
                  (:bold :italic) (:italic :bold)))
    (%unregister-body-face (list family-key face))))

(defun %install-font-family (family-key family)
  "按 FAMILY 解析 FAMILY-KEY 的四个 face；返回装上的不同文件数（0 = 一个都没找到）。

FAMILY 走 fc-match，**带上集合内的脸序号**（Noto CJK 的 SC 是 .ttc 里的 index 2；
按 0 打开会拿到日文字形）。

粗斜体在 CLIM 里有 :BOLD-ITALIC、(:BOLD :ITALIC)、(:ITALIC :BOLD) 三种写法（见
clim 的 fontconfig.lisp），三把键都要指到同一份文件，否则其中一种会掉回 DejaVu。

TF1.1：没有斜体脸的族（Noto Serif CJK 这类）fc-match 会把 `:style=Bold Italic`
退回 **Regular**；这时粗斜体改用 bold 那份脸，至少保住粗体。安装前先清掉旧映射，
部分 face 找不到时不会留下上一族的混搭。"
  (let* ((bold-query (format nil "~a:weight=bold" family))
         (italic-query (format nil "~a:style=Italic" family))
         (bold-italic-query (format nil "~a:style=Bold Italic" family)))
    (%uninstall-font-family family-key)
    (multiple-value-bind (roman-path roman-index)
        (%fontconfig-face family)
      (multiple-value-bind (bold-path bold-index)
          (%fontconfig-face bold-query)
        (multiple-value-bind (italic-path italic-index)
            (%fontconfig-face italic-query)
          (multiple-value-bind (bold-italic-path bold-italic-index)
              (%fontconfig-face bold-italic-query)
            ;; 没有斜体脸：粗斜体的查询回到 Regular，就用 bold 顶。
            (when (and bold-italic-path roman-path bold-path
                       (equal (cons bold-italic-path bold-italic-index)
                              (cons roman-path roman-index)))
              (setf bold-italic-path bold-path
                    bold-italic-index bold-index))
            (let ((faces (list (cons :roman (list roman-path roman-index))
                               (cons :bold (list bold-path bold-index))
                               (cons :italic (list italic-path italic-index))
                               (cons :bold-italic
                                     (list bold-italic-path bold-italic-index))))
                  (count 0)
                  (seen '()))
              (dolist (entry faces)
                (destructuring-bind (path index) (cdr entry)
                  (when (and path (probe-file path))
                    (%register-body-face (list family-key (car entry))
                                         path index)
                    (unless (member path seen :test #'equal)
                      (push path seen)
                      (incf count)))))
              ;; 三种粗斜体键写法都指到同一份。
              (let ((bi (assoc :bold-italic faces)))
                (when (and bi (first (cdr bi)) (probe-file (first (cdr bi))))
                  (%register-body-face (list family-key '(:bold :italic))
                                       (first (cdr bi)) (second (cdr bi)))
                  (%register-body-face (list family-key '(:italic :bold))
                                       (first (cdr bi)) (second (cdr bi)))))
              count)))))))


;;; ---------------------------------------------------------------------------
;;; Font profile（R-font-scopes P0）
;;; ---------------------------------------------------------------------------
;;;
;;; profile 是「一套字体」的命名：CLIM family 关键字（也是 profile 名）、四个 face
;;; 的映射、逐字回退链、度量策略。分区/buffer/mode 只存 profile 名，排版时解析成
;;; text-style；字体层仍然只认 family。这样 profile 不需要新的 text-style 类型，
;;; metrics / run 缓存按 family 天然分开。
;;;
;;; 回退链现在还是全局安装的；P4 才把 *FALLBACK* 换成按 profile 查。这里先把链
;;; 记在 profile 上，P4 直接用。

(defstruct (font-profile (:constructor %make-font-profile))
  (name nil :read-only t)
  (family nil :read-only t)
  (match nil :read-only t)
  (fallback nil :read-only t)
  (metrics :monospace :read-only t)
  ;; `:CODE` run 用哪个 family；NIL 表示默认 :FIX。聊天 profile 指到 :CHAT，
  ;; 让代码块跟聊天字体走（R 的 code 分支不再硬编码 :FIX）。
  (code-family nil :read-only t)
  ;; TF1.1：用户/插件用 DEFINE-FONT-PROFILE 显式定义的 profile；
  ;; APPLY-APPEARANCE 不再用“无设置时的默认”把它重置回去。
  (manual nil :read-only t))

(defvar *font-profiles* nil
  "NAME -> FONT-PROFILE 的 alist。写时换新表；display 线程只读。")

(defvar *font-epoch* 0
  "字体配置代数：改 profile / 字号后递增。")

(defvar *style-epoch* 0
  "版面样式总代数：字体、字号、主题/face 变化都递增。

版面缓存有三层（窗格 layout / typeset 外层 / 段落），任何一层只看自己的键都会漏；
这个代数是三层共用的唯一“样式变了”信号。")

(defvar *style-state-lock*
  (eikonal.clim.sys:make-lock "eikonal style state")
  "保护 *FONT-EPOCH* / *STYLE-EPOCH* 的写；读侧只读整数，容忍短暂旧值。")

(defun bump-style-epoch (&key font-p)
  "样式状态变了：递增总代数；FONT-P 时也递增字体代数。"
  (eikonal.clim.sys:with-lock-held (*style-state-lock*)
    (incf *style-epoch*)
    (when font-p
      (incf *font-epoch*))
    (values *font-epoch* *style-epoch*)))

(defun font-profile (name)
  "NAME 的 profile；没有就 NIL。"
  (cdr (assoc name *font-profiles* :test #'eq)))

(defun (setf font-profile) (profile name)
  (setf *font-profiles*
        (acons name profile
               (remove name *font-profiles* :key #'car :test #'eq)))
  (bump-style-epoch :font-p t)
  profile)

(defun %set-font-profile (name &key family match fallback (metrics :monospace)
                                          code-family manual)
  "记录/更新 NAME 的 profile；face 映射由调用方先装好。

MANUAL 为真表示这是用户显式定义（TF1.1）：后续 APPLY-APPEARANCE 只更新派生
profile（:FIX/:CHAT/:PROSE），不覆盖它。"
  (setf (font-profile name)
        (%make-font-profile :name name
                            :family (or family name)
                            :match match
                            :fallback fallback
                            :metrics metrics
                            :code-family code-family
                            :manual manual)))

(defun font-profile-family-name (name)
  "NAME 解析成 text-style 的 family 关键字；没注册的名字原样返回。"
  (let ((profile (font-profile name)))
    (or (and profile (font-profile-family profile)) name)))

(defun define-font-profile (name &key match faces fallback
                                  (as name) (metrics :monospace) code-family
                                  (manual t))
  "注册一个字体 profile；NAME 是 family 关键字，也是 profile 名。

MATCH 是 fontconfig 族名（fc-match 查询串），会装 roman/bold/italic/bold-italic
四个 face；FACES 是显式 ((FACE . (PATH INDEX)) ...)，给了就不查 fontconfig。
AS 是 text-style 里实际用的 family（别名用，默认 NAME）。返回装上的 face 数。

MANUAL（缺省 T）表示这是用户显式定义：APPLY-APPEARANCE 不会把它重置回默认
（TF1.1）。内部派生 :UI/:PROSE profile 时传 :MANUAL NIL。"
  (let ((count 0))
    (cond
      (faces
       (dolist (pair faces)
         (let* ((source (cdr pair))
                (path (if (consp source) (car source) source))
                ;; FACES 的文档写法是 (PATH INDEX)，探针里也有 (PATH . INDEX)。
                ;; 对前者 (CDR SOURCE) 是 (INDEX) 而非整数，先取列表第一个元素。
                (index (if (consp source)
                           (let ((rest (cdr source)))
                             (cond ((null rest) 0)
                                   ((consp rest) (or (car rest) 0))
                                   (t rest)))
                           0)))
           (when (and path (probe-file path))
             (%register-body-face (list name (car pair)) path index)
             (incf count)))))
      (match
       (setf count (%install-font-family name match))))
    (%set-font-profile name :family as :match match
                            :fallback fallback :metrics metrics
                            :code-family code-family :manual manual)
    (eikonal.clim.truetype:register-font-fallback name fallback)
    (unless (eq as name)
      (eikonal.clim.truetype:register-font-fallback as fallback))
    (when (fboundp 'refresh-font-state-after-change)
      (refresh-font-state-after-change))
    count))

(defun install-body-font ()
  "装正文 :FIX :ROMAN/:BOLD（有 *BODY-FONT-FAMILY* 时还有斜体/粗斜体）。

没设 *BODY-FONT-FAMILY* 时沿用 Noto Sans Mono CJK SC 的 .ttc 规则：两个文件都在
才换，缺一份就那一份不换（照旧 zpb-ttf 的 DejaVu）。设了族名则用 fc-match 解析；
一个 face 都找不到时退回 Noto 规则，不会把正文留成无字体。缺字退回始终是 zpb-ttf
的那份 .ttf，文件不在就不装（主字体没有的字画成 .notdef 空框，与从前一样）。"
  ;; TF1.1：用户 DEFINE-FONT-PROFILE 手工定义了 :FIX、又没设正文族时，
  ;; APPLY-APPEARANCE 不能把 face 映射重置回 Noto 默认。
  (when (and (null (ui-body-font-family))
             (let ((profile (font-profile :fix)))
               (and profile (font-profile-manual profile))))
    (return-from install-body-font 0))
  (let ((family-count (and (ui-body-font-family)
                           (%install-font-family :fix (ui-body-font-family)))))
    (unless (and family-count (plusp family-count))
      ;; 从某个族换回默认时，斜体也要回到 zpb-ttf 的 DejaVu，不能留着上一族的。
      (dolist (key '((:fix :italic) (:fix :bold-italic)
                     (:fix (:bold :italic)) (:fix (:italic :bold))))
        (%unregister-body-face key))
      (let ((regular (and (probe-file (car *body-font-source*)) *body-font-source*))
            (bold (and (probe-file (car *body-bold-font-source*)) *body-bold-font-source*)))
        (when regular
          (%register-body-face '(:fix :roman) (car regular) (cdr regular)))
        (let ((bold-source (or bold regular)))
          (when bold-source
            (%register-body-face '(:fix :bold) (car bold-source) (cdr bold-source))))
        (setf family-count (if regular 2 0))))
    (let ((fallbacks (remove-if-not #'probe-file *body-fallback-font-pathnames*)))
      (setf eikonal.clim.truetype:*truetype-fallback-font-pathname*
            (first fallbacks)
            eikonal.clim.truetype:*truetype-fallback-font-pathnames*
            (rest fallbacks)))
    family-count))

(defun set-body-font-family (family &key (metrics :monospace))
  "把正文换成 fontconfig 族名 FAMILY（如 “JetBrains Mono”），并立即重装 face。

METRICS 取 :MONOSPACE（缺省，等宽族）或 :PROPORTIONAL（Noto Serif/Sans 这类比例
族）：它决定 :FIX profile 的行距与阅读版心，不参与 face 解析。

在用户初始化文件里、造 frame 之前调用（见 ~/.eikonal.d/config.lisp）。返回装上的
face 数；FAMILY 为 NIL 时回到默认的 Noto/DejaVu 规则。"
  (check-type metrics (member :monospace :proportional))
  (eikonal.appearance:set-setting :body-font-family family)
  (eikonal.appearance:set-setting :body-font-metrics metrics)
  (prog1 (install-body-font)
    (when (fboundp 'install-font-profiles)
      (install-font-profiles))
    (when (fboundp 'apply-font-state-to-panes)
      (apply-font-state-to-panes))))

; 聊天族名改读 (UI-CHAT-FONT-FAMILY)，见 APPEARANCE-UI.LISP。

(defun install-chat-font ()
  "装聊天框 :CHAT 的四个 face；没设 *CHAT-FONT-FAMILY* 或一个都没找到时清掉映射。
返回装上的 face 数。"
  (when (and (null (ui-chat-font-family))
             (let ((profile (font-profile :chat)))
               (and profile (font-profile-manual profile))))
    (return-from install-chat-font 0))
  (let ((count (and (ui-chat-font-family)
                    (%install-font-family :chat (ui-chat-font-family)))))
    (unless (and count (plusp count))
      (%uninstall-font-family :chat))
    count))

(defun install-chat-code-font ()
  "装聊天代码族 :CHAT-CODE（代码块/行内代码）；没设或一个 face 都没找到时清掉映射。
返回装上的 face 数。"
  (when (and (null (ui-chat-code-font-family))
             (let ((profile (font-profile :chat-code)))
               (and profile (font-profile-manual profile))))
    (return-from install-chat-code-font 0))
  (let ((count (and (ui-chat-code-font-family)
                    (%install-font-family :chat-code
                                          (ui-chat-code-font-family)))))
    (unless (and count (plusp count))
      (%uninstall-font-family :chat-code))
    count))

;;; ---------------------------------------------------------------------------
;;; 其余 zpb-ttf 主字体（斜体、:SERIF / :SANS-SERIF）的汉字退回
;;; ---------------------------------------------------------------------------

(defparameter *cjk-fallback-font-sources*
  (list (cons #p"/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc" 2)
        (cons #p"/usr/share/fonts/truetype/noto/NotoSansSymbols2-Regular.ttf" 0)
        (cons #p"/usr/share/fonts/truetype/ancient-scripts/Symbola_hint.ttf" 0))
  "缺字时按顺序用这些 FreeType 字体补：(路径 . 集合内的脸序号)。
Noto Sans CJK SC 的 Regular 是 .ttc 里的脸 2（JP 0 / KR 1 / SC 2 / TC 3 / HK 4）；
后面两级补 CJK 也没有的符号/emoji。文件不在就跳过（CG4.5 多级链）。")

(defun install-cjk-fallback-font ()
  "把 *CJK-FALLBACK-FONT-SOURCES* 装进字体层的 FreeType 逐字退回。

第一项进单值槽（CLIM 的旧接口），其余进 `*FREETYPE-FALLBACK-FONT-SOURCES*`；
emoji 安装随后追加，保持「CJK → 符号 → emoji」的顺序。文件不在就跳过；返回装了
几级。"
  (let ((sources (remove-if-not (lambda (source)
                                  (probe-file (if (consp source)
                                                  (car source)
                                                  source)))
                                *cjk-fallback-font-sources*)))
    (setf eikonal.clim.truetype:*freetype-fallback-font-source* (first sources)
          eikonal.clim.truetype:*freetype-fallback-font-sources* (rest sources))
    (length sources)))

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
                  for path = (%fontconfig-font-path family)
                  when (and path
                            (probe-file path)
                            (not (search "ColorEmoji" (namestring path)
                                         :test #'char-equal)))
                    collect path)))
   :test #'equal))

(defun install-emoji-fallback-fonts ()
  "把单色 emoji/符号字体追加到 FreeType 逐字退回链的尾部；返回整条链的长度。

CG4.5：CJK 那几级已经在 `*FREETYPE-FALLBACK-FONT-SOURCES*` 里，这里只能追加，
不能覆盖；去重后 emoji 永远排在 CJK/符号之后。"
  (let ((paths (emoji-fallback-font-pathnames)))
    (setf eikonal.clim.truetype:*freetype-fallback-font-sources*
          (remove-duplicates
           (append (copy-list eikonal.clim.truetype:*freetype-fallback-font-sources*)
                   (mapcar (lambda (path) (cons path 0)) paths))
           :test #'equal))
    (+ (length paths)
       (if eikonal.clim.truetype:*freetype-fallback-font-source* 1 0))))

(defun font-fallback-sources ()
  "当前全局回退链的有序列表：zpb-ttf 多级 → FreeType CJK/符号 → emoji。

CG4.5 起三层都来自列表；旧单值变量只是第一项的别名。"
  (remove-duplicates
   (remove nil
           (append
            (loop for path in *body-fallback-font-pathnames*
                  when (probe-file path) collect (cons path 0))
            (loop for source in *cjk-fallback-font-sources*
                  when (probe-file (if (consp source) (car source) source))
                    collect source)
            (mapcar (lambda (path) (cons path 0))
                    (emoji-fallback-font-pathnames))))
   :test #'equal))

(defun install-font-profiles ()
  "把当前装好的 face 记成 :FIX / :CHAT 的 profile（:UI 由 UI-FONT.LISP 注册）。

字体安装函数仍负责映射；这里只登记「这套字体叫什么、回退链是什么」。返回 :FIX
的 profile。

:CHAT 的 metrics 读 `:CHAT-FONT-METRICS'（默认 :MONOSPACE）：聊天正文改成
Noto Serif 这类比例族时要 :PROPORTIONAL，行距才走 0.45 那一档。code-family 在
装了 :CHAT-CODE 时指它（代码块/行内代码），否则仍是 :CHAT（旧行为）。"
  (let ((fallback (font-fallback-sources))
        (chat-installed (and (assoc '(:chat :roman)
                                    eikonal.clim.truetype:*freetype-families/faces*
                                    :test #'equal)
                             t))
        (chat-code-installed (and (assoc '(:chat-code :roman)
                                         eikonal.clim.truetype:*freetype-families/faces*
                                         :test #'equal)
                                  t)))
    (unless (let ((profile (font-profile :fix)))
              (and profile (font-profile-manual profile)))
      (%set-font-profile :fix :family :fix :match (ui-body-font-family)
                         :fallback fallback :metrics (ui-body-font-metrics)
                         :code-family :fix))
    (unless (let ((profile (font-profile :chat)))
              (and profile (font-profile-manual profile)))
      (%set-font-profile :chat
                         :family (if chat-installed :chat :fix)
                         :match (ui-chat-font-family)
                         :fallback fallback
                         :metrics (ui-chat-font-metrics)
                         :code-family (if chat-code-installed :chat-code :chat)))
    ;; GM1.1：文档/帮助/聊天正文的比例字体 profile。族名可经
    ;; :PROSE-FONT-FAMILY 覆盖；字体找不到时不注册，DOCUMENT-SURFACE 会回 :fix。
    (let ((prose-family (ui-prose-font-family))
          (regular *prose-font-source*)
          (bold *prose-bold-font-source*)
          (prose-profile (font-profile :prose)))
      (when (or (null prose-profile)
                (not (font-profile-manual prose-profile)))
      (cond
        ;; 默认族用显式 .ttc 脸：fontconfig 只给路径，index 0 是 JP，不是 SC。
        ((and (equal prose-family "Noto Sans CJK SC")
              (probe-file (car regular))
              (probe-file (car bold)))
         (define-font-profile :prose
           ;; Noto CJK 没有斜体脸；斜体用 DejaVu Oblique 保留 Latin 强调，汉字走回退。
           :faces `((:roman . (,(car regular) ,(cdr regular)))
                    (:bold . (,(car bold) ,(cdr bold)))
                    (:italic . (#p"/usr/share/fonts/truetype/dejavu/DejaVuSans-Oblique.ttf" 0))
                    (:bold-italic . (#p"/usr/share/fonts/truetype/dejavu/DejaVuSans-BoldOblique.ttf" 0)))
           :fallback fallback
           :metrics :proportional
           :code-family (if chat-code-installed :chat-code :fix)
           :manual nil))
        ((and prose-family
              (%fontconfig-font-path prose-family))
         (define-font-profile :prose
           :match prose-family
           :fallback fallback
           :metrics :proportional
           :code-family (if chat-code-installed :chat-code :fix)
           :manual nil)))))
    (eikonal.clim.truetype:register-font-fallback :fix fallback)
    (eikonal.clim.truetype:register-font-fallback :chat fallback)
    (eikonal.clim.truetype:register-font-fallback :chat-code fallback)
    (when (fboundp 'refresh-font-state-after-change)
      (refresh-font-state-after-change))
    (font-profile :fix)))

;;; 加载即装三件事：正文的族换成 Noto Mono、缺字退回装好、emoji 退回装好。
;;; 想再换字体：改上面的参数，再调 INSTALL-BODY-FONT / INSTALL-CJK-FALLBACK-FONT /
;;; INSTALL-EMOJI-FALLBACK-FONTS（在 ~/.eikonal.d/config.lisp 里也行）。
(install-cjk-fallback-font)
(install-body-font)
(install-emoji-fallback-fonts)
(install-font-profiles)
