;;; 图片对象：文档里的第四类对象（文本、富文本、公式之外）。
;;;
;;; 它只记**来源**（路径或后来可扩展的 bytes），位图在第一次度量/绘制时才解码并缓存。
;;; 这样打开一个 .eikon 不要求本机装了 bitmap reader，也不要求图片文件就在手边：读回来是
;;; 一个 image-object，画的时候解不出来就画一个占位框，另存时仍写回原来的来源。
;;;
;;; 位图解码交给 CLIM 的 MAKE-PATTERN-FROM-BITMAP-FILE；它需要的 bitmap reader 由
;;; EIKONAL.CLIM.BITMAPS（opticl / XPM）提供，不在核心默认构建里。没有 reader 时
;;; 这里不崩，只是没有像素。
(cl:in-package #:eikonal.image)

(defclass image-object ()
  ((source :initarg :source :reader image-object-source
           :documentation "路径名/字符串，或 (unsigned-byte 8) 向量（嵌入字节）。")
   (format :initarg :format :initform nil :reader %image-object-format
           :documentation "显式格式；NIL 时由来源（扩展名/源码标记）推断。")
   (page :initarg :page :initform 1 :accessor image-object-page
         :documentation "PDF 来源的页号；其他格式忽略。")
   (dpi :initarg :dpi :initform 96 :accessor image-object-dpi
        :documentation "PDF 屏幕栅格化/度量用的 DPI。")
   (alt :initarg :alt :initform nil :accessor image-object-alt
        :documentation "缺图/无障碍替代文本；写进 .eikon 时保留。")
   (width :initarg :width :initform nil :accessor image-object-width
          :documentation "显示宽度（像素）；NIL 用原图宽。")
   (max-width :initarg :max-width :initform nil :accessor image-object-max-width
              :documentation "显示宽度上限（像素）；原图更宽时按比例缩。")
   ;; 创建时按当时的 *DEFAULT-PATHNAME-DEFAULTS* 解一次并记住：载入 .eikon 时它指向
   ;; 文档目录，之后绘制/度量不再受进程 cwd 影响。SOURCE 本身保持原样，写回 .eikon 的
   ;; 仍是相对路径。
   (%resolved :initform nil :accessor %resolved)
   ;; DD1.1: DS1 data declarations resolve relative paths against the directory
   ;; of the document that created/loaded the drawing (runtime only, never saved).
   (%data-directory :initarg :data-directory :initform nil
                    :accessor image-object-data-directory)
   (%pattern :initform nil :accessor %pattern)
   ;; RD3.1: the display-size pixel copy.  One entry per image object,
   ;; keyed by the source pattern (its identity is the generation), target
   ;; size and page/DPI.  REFRESH-IMAGE-OBJECT clears it; animated objects
   ;; never enter this cache.
   (%display-pattern :initform nil :accessor %display-pattern)
   (%display-pattern-key :initform nil :accessor %display-pattern-key)
   ;; Last candidate that existed; avoids re-statting every candidate on refresh.
   (%candidate-path :initform nil :accessor %candidate-path)
   (%pattern-tried-p :initform nil :accessor %pattern-tried-p)
   ;; 最近一次解码失败的原因（缺后端/缺文件/格式不支持/解码错误）；占位框会显示。
   (%failure :initform nil :accessor image-object-failure-reason)
   ;; I5 第 2 步：后台解码。异步对象第一次要画时只画占位，线程解完再请编辑器重画。
   (%async-p :initarg :async :initform nil :accessor image-object-async-p)
   (%decode-state :initform :idle :accessor image-object-decode-state)
   (%decode-thread :initform nil :accessor %decode-thread)
   ;; APNG：解码后的动画、播放时钟与暂停状态。动画只是显示层状态，不进文档。
   (%animation :initform nil :accessor %animation)
   ;; :UNKNOWN / T / NIL；懒扫文件头，画之前就知道要不要异步解码。
   (%apng-source-p :initform :unknown :accessor %apng-source-p)
   ;; 最近一次 provider 渲染用的缓存键；刷新时按它摘缓存（源码字符串没有路径键）。
   (%cache-key :initform nil :accessor %cache-key)
   ;; provider 给出的固有尺寸缓存：避免每次度量都重开 PDF/解析 DSL。
   (%intrinsic-size :initform nil :accessor %intrinsic-size))
  (:documentation "一个图片，作为 buffer 行里的一个对象存在；见文件头。"))

(defmethod api:document-object-kind ((object image-object))
  :image)

(api:register-document-object-kind :image :package "eikonal.image"
                                         :capability :inline.image
                                         :documentation "图片对象：来自文件/剪贴板，按盒渲染。")

(defun %svg-source-string-p (source)
  "SOURCE 是不是一段 SVG 源码（以 <svg 开头，忽略前导空白）。"
  (and (stringp source)
       (let* ((text (string-left-trim '(#\Space #\Tab #\Newline #\Return)
                                      source))
              (length (length text)))
         (and (>= length 4)
              (string-equal "<svg" (subseq text 0 4))))))

(defun %drawing-source-p (object)
  (eq (%image-object-format object) :dsl))

(defmethod api:document-object-display-text ((object image-object))
  "An image reads as its alt text (or file name) in rendered text (CM3 T5).

The content projection stays empty: a picture contributes no characters to
DOCUMENT-PLAIN-TEXT / DOCUMENT-CHARACTER-COUNT."
  (image-object-placeholder-label object))

(defun image-object-placeholder-label (object)
  "缺图占位框/无障碍文字：ALT，否则来源路径的文件名；无路径来源给 \"image\"。"
  (or (image-object-alt object)
      (let ((source (image-object-source object)))
        (cond
          ((image-object-candidates-p object)
           (let ((first (first source)))
             (and (or (stringp first) (pathnamep first))
                  (file-namestring first))))
          ((image-object-bytes-p object) nil)
          ((%svg-source-string-p source) nil)
          ((%drawing-source-p object) nil)
          ((or (stringp source) (pathnamep source)) (file-namestring source))
          (t nil)))
      "image"))

(defun image-object-placeholder-label-position
    (x top width height text-width text-ascent text-descent)
  "占位框内居中标签的 (values 基线 x 基线 y)。

X/TOP 是框左上角；TEXT-ASCENT/TEXT-DESCENT 是文字基线上下占的高度。
文字比框宽时退回左边距 4px。"
  (values (max (+ x 4)
               (+ x (round (- width text-width) 2)))
          (round (+ top (/ (+ height text-ascent (- text-descent)) 2)))))

(defun %image-placeholder-text-metrics (stream text)
  "占位标签在 STREAM 上的 (values 宽 ascent descent)；量不到按字号估算。"
  ; swallow-ok: placeholder label metrics are display-only; fall back to font-size estimate
  (let* ((style (ignore-errors (eikonal.clim:medium-text-style stream)))
         ; swallow-ok: placeholder label metrics are display-only; fall back to font-size estimate
         (size (or (ignore-errors (eikonal.clim:text-style-size style)) 12)))
    (handler-case
        (values (eikonal.clim:stream-string-width stream text)
                (eikonal.clim:text-style-ascent style stream)
                (eikonal.clim:text-style-descent style stream))
      (error ()
        (values (* size (length text) 0.5)
                (* size 0.75)
                (* size 0.25))))))

(defun image-object-format (object)
  "OBJECT 的有效格式：显式 FORMAT 优先，否则由源码/扩展名推断。

路径由扩展名推断（.png/.jpg/.svg/.pdf…），SVG 源码字符串按 :SVG，
DSL 源码由 MAKE-DRAWING 显式标成 :DSL，嵌入字节默认 :PNG。"
  (let ((explicit (%image-object-format object))
        (source (image-object-source object)))
    (or explicit
        (cond
          ((image-object-bytes-p object) :png)
          ((%svg-source-string-p source) :svg)
          ((stringp source) (or (pathname-image-format (pathname source)) :unknown))
          ((listp source)
           (or (and (first source)
                    (pathname-image-format (pathname (first source))))
               :unknown))
          (t :unknown)))))

(defun make-image (source &key alt format width max-width async page dpi)
  "SOURCE 指向的图片，作为文档对象。

SOURCE 是字符串/路径名（按路径延迟解码），或一个 `(unsigned-byte 8)` 向量
（嵌入字节，按 FORMAT 解码，默认 :PNG）。"
  (make-instance 'image-object :source source :alt alt
                 :width width :max-width max-width
                 :async async
                 :format format :page (or page 1) :dpi (or dpi 96)))

(defun image (source &key alt format width max-width async page dpi)
  "MAKE-IMAGE 的短别名：`.eikon` 页面与文档里写图片对象用这个。

`MAKE-IMAGE` 仍是 Lisp 构造器，但不再是页面操作符：旧页面写 `make-image` 会得到占位，
读入时打一次退役告警；迁移脚本见 `tools/migrate-page-dialect.py`。
"
  (make-image source :alt alt :format format :width width :max-width max-width
              :async async :page page :dpi dpi))

(defun make-image-from-bytes (bytes &key (format :png) alt)
  "嵌入 BYTES（octet 向量）的图片对象；.eikon 会把它写成 `#(...)`。"
  (make-image bytes :format format :alt alt))

(defun image-object-bytes-p (object)
  "OBJECT 是嵌入字节而不是路径？"
  (let ((source (image-object-source object)))
    (and (vectorp source) (not (stringp source)))))

(defun image-object-candidates-p (object)
  "OBJECT 的 SOURCE 是不是一组候选路径？"
  (and (listp (image-object-source object))
       (not (null (image-object-source object)))))

(defmethod initialize-instance :after ((object image-object) &key &allow-other-keys)
  (setf (%resolved object)
        (cond
          ((image-object-bytes-p object) nil)
          ;; SVG 源码 / DSL 源码不是路径：不按 *DEFAULT-PATHNAME-DEFAULTS* 解。
          ((or (%svg-source-string-p (image-object-source object))
               (%drawing-source-p object))
           nil)
          ((image-object-candidates-p object)
           (mapcar (lambda (candidate)
                     (merge-pathnames (pathname candidate)
                                      *default-pathname-defaults*))
                   (image-object-source object)))
          (t
           (merge-pathnames (pathname (image-object-source object))
                            *default-pathname-defaults*))))
  (when (and (eq (image-object-format object) :dsl)
             (null (image-object-data-directory object)))
    (setf (image-object-data-directory object)
          (uiop:pathname-directory-pathname *default-pathname-defaults*))))

(defmethod print-object ((object image-object) stream)
  (print-unreadable-object (object stream :type t)
    (if (image-object-bytes-p object)
        (format stream "<~d bytes ~(~a~)>~@[ ~s~]"
                (length (image-object-source object))
                (image-object-format object)
                (image-object-alt object))
        (format stream "~s~@[ ~s~]" (image-object-source object)
                (image-object-alt object)))))

(defun %resolved-source (object)
  "SOURCE 在创建时按 `*DEFAULT-PATHNAME-DEFAULTS*' 解出的路径；见 `%RESOLVED'."
  (%resolved object))

(defun image-object-resolved-source (object)
  "OBJECT 的路径来源（绝对路径）；SVG/DSL 源码与嵌入字节给 NIL。

创建时已按当时的 `*DEFAULT-PATHNAME-DEFAULTS*' 解析并记住；PDF/位图 provider
用它找文件，不再依赖进程 cwd。"
  (cond
    ((image-object-bytes-p object) nil)
    ((%svg-source-string-p (image-object-source object)) nil)
    ((eq (%image-object-format object) :dsl) nil)
    (t (%object-image-path object))))

(defun (setf image-object-source) (value object)
  "替换 OBJECT 的来源并清掉解析路径/缓存；DSL 编辑命令用。"
  (setf (slot-value object 'source) value)
  (setf (%resolved object)
        (cond
          ((image-object-bytes-p object) nil)
          ((or (%svg-source-string-p value)
               (eq (%image-object-format object) :dsl))
           nil)
          ((image-object-candidates-p object)
           (mapcar (lambda (candidate)
                     (merge-pathnames (pathname candidate)
                                      *default-pathname-defaults*))
                   value))
          (t (merge-pathnames (pathname value) *default-pathname-defaults*))))
  (refresh-image-object object)
  value)

(defun %first-existing-candidate (paths)
  "The first path in PATHS that exists, or NIL."
  (find-if #'probe-file paths))

(defvar *image-candidate-cache* (make-hash-table :test #'equal)
  "候选路径列表（namestring 列表）→ 第一个存在的路径；跨对象共享。")

(defparameter +image-format-extensions+
  '((:png . "png") (:jpeg . "jpg") (:jpg . "jpg") (:gif . "gif")
    (:bmp . "bmp") (:tiff . "tif") (:tif . "tif") (:xpm . "xpm"))
  "嵌入字节支持的位图格式 → 临时文件后缀；CLIM 的 reader 按后缀分派。")

(defparameter +raster-image-formats+
  '(:png :jpeg :jpg :gif :bmp :tiff :tif :tga :pbm :pgm :ppm :pnm :xpm)
  "image 包自己解码的栅格格式；其余格式必须由 provider 接手。")

(defun image-format-extension (format)
  "字节格式 FORMAT 的临时文件后缀；不支持的格式给 NIL（调用方画占位）。"
  (cdr (assoc format +image-format-extensions+ :test #'eq)))

(defvar *image-pattern-cache* (make-hash-table :test #'equal)
  "解码后的路径 → CLIM pattern；跨对象共享，按 FIFO 限长。")

(defvar *image-pattern-cache-order* '()
  "缓存键的插入顺序（最旧在前）。")

(defparameter +image-pattern-cache-limit+ 32
  "最多缓存多少张解码后的位图；超过就丢最旧的。")

(defparameter +image-pattern-cache-byte-limit+ (* 64 1024 1024)
  "解码后位图缓存的总字节预算（按 宽×高×4 估算）；超过就丢最旧的。")

(defvar *image-pattern-cache-sizes* (make-hash-table :test #'equal)
  "缓存键 → 估算字节数。")

(defvar *image-pattern-cache-bytes* 0
  "当前缓存占用的估算字节数。")

(defun pattern-approx-bytes (pattern)
  "PATTERN 的像素内存估算；不认识的对象给 0（测试桩）。"
  (handler-case
      (* 4 (eikonal.clim:pattern-width pattern)
         (eikonal.clim:pattern-height pattern))
    (error () 0)))

(defun clear-image-pattern-cache ()
  "清空解码缓存；返回清掉的张数。"
  (let ((count (hash-table-count *image-pattern-cache*)))
    (clrhash *image-pattern-cache*)
    (clrhash *image-pattern-cache-sizes*)
    (setf *image-pattern-cache-order* '()
          *image-pattern-cache-bytes* 0)
    count))

(defvar *drawing-render-generation* 0
  "DSL 绘图渲染实现（含数学字体配置）的代际，缓存键带上它。

渲染代码在运行中被重载时，DSL 的 SVG 输出可能变了，而源码字符串没变；没有这个
代际，旧 pattern 会一直留在对象和共享缓存里，只能重启编辑器才能清掉。
INVALIDATE-DRAWING-RENDER-CACHE 递增它；下次绘制时旧代际的 drawing 自动重算。")

(defvar *drawing-math-font-family* :unknown
  "图里 :font-family \"math\" 解析出的族名；渲染代码重载时由下面的失效函数重置。")

(defun invalidate-drawing-render-cache ()
  "DSL 渲染实现或字体配置变了：递增代际并清掉共享/工具缓存。

不清对象自己的 %PATTERN：由 IMAGE-OBJECT-PATTERN 在下次绘制时按代际发现过期并
REFRESH，所以调用方只要让窗格重画（Api:REFRESH-CURRENT-PANE）即可，不必重启。
返回新的代际。"
  (incf *drawing-render-generation*)
  (clear-image-pattern-cache)
  (when (fboundp 'clear-drawing-data-cache)
    (funcall 'clear-drawing-data-cache))
  (setf *drawing-math-font-family* :unknown
        *svg-tool-state* :unknown
        *svg-fontconfig-file* :unknown)
  *drawing-render-generation*)

(defun %image-cache-key (path &optional variant)
  ; swallow-ok: 图片缓存键/mtime/临时文件/刷新当前 pane 的可选/清理路径
  (list (namestring path) (ignore-errors (file-write-date path)) variant))

(defun cached-image-pattern-by-key (key)
  "按任意缓存键查解码结果；命中也更新 FIFO 顺序。"
  (let ((pattern (gethash key *image-pattern-cache*)))
    (when pattern
      (setf *image-pattern-cache-order*
            (append (remove key *image-pattern-cache-order* :test #'equal)
                    (list key))))
    pattern))

(defun cache-image-pattern-by-key (key pattern)
  "按任意缓存键放解码结果；超过张数或字节预算时丢最旧的键。"
  (let ((bytes (pattern-approx-bytes pattern)))
    (when (gethash key *image-pattern-cache*)
      (decf *image-pattern-cache-bytes*
            (gethash key *image-pattern-cache-sizes* 0)))
    (setf (gethash key *image-pattern-cache*) pattern
          (gethash key *image-pattern-cache-sizes*) bytes
          *image-pattern-cache-order*
          (append (remove key *image-pattern-cache-order* :test #'equal)
                  (list key)))
    (incf *image-pattern-cache-bytes* bytes)
    (loop while (or (> (length *image-pattern-cache-order*)
                       +image-pattern-cache-limit+)
                    (> *image-pattern-cache-bytes*
                       +image-pattern-cache-byte-limit+))
          for oldest = (pop *image-pattern-cache-order*)
          do (when oldest
               (decf *image-pattern-cache-bytes*
                     (gethash oldest *image-pattern-cache-sizes* 0))
               (remhash oldest *image-pattern-cache*)
               (remhash oldest *image-pattern-cache-sizes*)))
    pattern))

(defun cached-image-pattern (path &optional variant)
  "PATH 的解码缓存；命中也更新 FIFO 顺序。"
  (cached-image-pattern-by-key (%image-cache-key path variant)))

(defun cache-image-pattern (path pattern &optional variant)
  "把 PATH → PATTERN 放进缓存；超过张数或字节预算时丢最旧的键。"
  (cache-image-pattern-by-key (%image-cache-key path variant) pattern))

;;; ---------------------------------------------------------------------------
;;; 动画缓存 / 播放
;;; ---------------------------------------------------------------------------

(defvar *image-animation-cache* (make-hash-table :test #'equal)
  "已解码动画的共享缓存：文件身份 → IMAGE-ANIMATION。")

(defvar *image-animation-cache-order* '()
  "动画缓存键的插入顺序（最旧在前）。")

(defvar *image-animation-cache-sizes* (make-hash-table :test #'equal)
  "动画缓存键 → 估算字节数。")

(defvar *image-animation-cache-bytes* 0
  "当前动画缓存占用的估算字节数。")

(declaim (special *image-animation-playback*))

(defun clear-image-animation-cache ()
  "清空动画缓存；返回清掉的动画数。"
  (let ((count (hash-table-count *image-animation-cache*)))
    (clrhash *image-animation-cache*)
    (clrhash *image-animation-cache-sizes*)
    (when (boundp '*image-animation-playback*)
      (clrhash *image-animation-playback*))
    (setf *image-animation-cache-order* '()
          *image-animation-cache-bytes* 0)
    count))

(defun %file-size (path)
  ; swallow-ok: 图片缓存键/mtime/临时文件/刷新当前 pane 的可选/清理路径
  (ignore-errors
    (with-open-file (in path :element-type '(unsigned-byte 8))
      (file-length in))))

(defun %image-animation-cache-key (path)
  (list (namestring path)
        ; swallow-ok: 图片缓存键/mtime/临时文件/刷新当前 pane 的可选/清理路径
        (ignore-errors (file-write-date path))
        (%file-size path)))

(defun cached-image-animation (path)
  "PATH 的已解码动画缓存；命中也更新 LRU 顺序。"
  (let* ((key (%image-animation-cache-key path))
         (animation (gethash key *image-animation-cache*)))
    (when animation
      (setf *image-animation-cache-order*
            (append (remove key *image-animation-cache-order* :test #'equal)
                    (list key))))
    animation))

(defun %drop-oldest-image-animation ()
  (let ((oldest (pop *image-animation-cache-order*)))
    (when oldest
      (decf *image-animation-cache-bytes*
            (gethash oldest *image-animation-cache-sizes* 0))
      (let ((animation (gethash oldest *image-animation-cache*)))
        (when (and animation (boundp '*image-animation-playback*))
          (remhash animation *image-animation-playback*)))
      (remhash oldest *image-animation-cache*)
      (remhash oldest *image-animation-cache-sizes*))))

(defun cache-image-animation (path animation)
  "把 PATH → ANIMATION 放进共享缓存，按预算淘汰最旧的。"
  (let* ((key (%image-animation-cache-key path))
         (bytes (image-animation-byte-size animation)))
    (when (gethash key *image-animation-cache*)
      (decf *image-animation-cache-bytes*
            (gethash key *image-animation-cache-sizes* 0)))
    (setf (gethash key *image-animation-cache*) animation
          (gethash key *image-animation-cache-sizes*) bytes
          *image-animation-cache-order*
          (append (remove key *image-animation-cache-order* :test #'equal)
                  (list key)))
    (incf *image-animation-cache-bytes* bytes)
    (loop while (or (> (length *image-animation-cache-order*)
                       +image-animation-cache-limit+)
                    (> *image-animation-cache-bytes*
                       +image-animation-cache-byte-limit+))
          do (%drop-oldest-image-animation))
    animation))

(defstruct (%animation-playback
             (:constructor %make-animation-playback))
  "共享播放时钟：同一个已解码动画被多个 image-object（builder 重建）复用时，
新对象接着旧时钟走，而不是从第 0 帧重来。"
  start
  paused-p
  (paused-at 0d0))

(defvar *image-animation-playback* (make-hash-table :test #'eq)
  "IMAGE-ANIMATION → %ANIMATION-PLAYBACK。")

(defun %playback-state (animation)
  (or (gethash animation *image-animation-playback*)
      (setf (gethash animation *image-animation-playback*)
            (%make-animation-playback))))

(defun remove-image-animation-cache (path)
  "丢掉 PATH 的动画缓存项；RELOAD 用。"
  (let ((key (%image-animation-cache-key path)))
    (let ((animation (gethash key *image-animation-cache*)))
      (when animation
        (decf *image-animation-cache-bytes*
              (gethash key *image-animation-cache-sizes* 0))
        (when (boundp '*image-animation-playback*)
          (remhash animation *image-animation-playback*))))
    (remhash key *image-animation-cache*)
    (remhash key *image-animation-cache-sizes*)
    (setf *image-animation-cache-order*
          (remove key *image-animation-cache-order* :test #'equal))
    path))

(defparameter *image-animation-enabled* t
  "NIL 时所有图片只画第 0 帧；命令仍可暂停/恢复单项。")

(defun %object-image-path (object)
  (cond
    ((image-object-bytes-p object) nil)
    ((image-object-candidates-p object) (image-object-candidate-path object))
    (t (%resolved-source object))))

(defun image-object-missing-file-p (object)
  "OBJECT 是路径来源而文件不在？嵌入字节 / SVG 源码 / DSL 源码不算。

缺图占位框只显示文件名（IMAGE-OBJECT-PLACEHOLDER-LABEL），不再画解码器
给的失败原因一行；解码也在这里短路，不把 provider 的缺文件报错记成原因。"
  (and (not (image-object-bytes-p object))
       (not (%svg-source-string-p (image-object-source object)))
       (not (%drawing-source-p object))
       (let ((path (%object-image-path object)))
         (or (null path) (not (probe-file path))))))

(defun image-object-apng-source-p (object)
  "OBJECT 的来源是不是 APNG（只扫文件头）；结果按对象缓存。

SVG/PDF/DSL 不是 PNG，直接 NIL；避免把源码字符串当路径去打开。"
  (unless (member (image-object-format object) +raster-image-formats+ :test #'eq)
    (return-from image-object-apng-source-p nil))
  (let ((cached (%apng-source-p object)))
    (if (eq cached :unknown)
        (let* ((source (if (image-object-bytes-p object)
                           (image-object-source object)
                           (%object-image-path object)))
               (value (and source (apng-source-p source))))
          (setf (%apng-source-p object) value)
          value)
        cached)))

(defun %image-animation-for-object (object)
  "解 OBJECT 的 APNG；返回 (values animation reason)。"
  (if (image-object-bytes-p object)
      (decode-apng-bytes (image-object-source object))
      (let ((path (if (image-object-candidates-p object)
                      (image-object-candidate-path object)
                      (%resolved-source object))))
        (if (or (null path)
                (not (probe-file path))
                (not (apng-source-p path)))
            (values nil nil)
            (progn
              (ensure-bitmap-backend)
              (let ((cached (cached-image-animation path)))
                (if cached
                    (values cached nil)
                    (multiple-value-bind (animation reason)
                        (decode-apng-file path)
                      (when animation
                        (cache-image-animation path animation))
                      (values animation reason)))))))))

(defun %install-image-animation (object animation)
  (setf (%animation object) animation
        (%display-pattern object) nil
        (%display-pattern-key object) nil
        (%pattern object)
        (and animation
             (plusp (image-animation-frame-count animation))
             (aref (image-animation-frames animation) 0)))
  (%playback-state animation)
  (%pattern object))

(defun %animation-elapsed (object)
  "OBJECT 的播放时钟已经走了多少秒；暂停时停在暂停点，没启动给 0。"
  (let* ((animation (%animation object))
         (state (and animation (%playback-state animation))))
    (cond
      ((null state) 0d0)
      ((%animation-playback-paused-p state) (%animation-playback-paused-at state))
      (t
       (let ((start (%animation-playback-start state)))
         (if start
             (coerce (/ (- (get-internal-real-time) start)
                        (coerce internal-time-units-per-second 'double-float))
                     'double-float)
             0d0))))))

(defun image-object-animation (object)
  "OBJECT 的动画；不是 APNG 给 NIL。第一次调用会触发解码。"
  (unless (%pattern-tried-p object)
    (image-object-pattern object))
  (%animation object))

(defun image-object-animated-p (object)
  "OBJECT 有不止一帧动画吗？不触发解码。"
  (let ((animation (%animation object)))
    (and animation (> (image-animation-frame-count animation) 1))))

(defun image-object-animation-frame-index (object)
  "OBJECT 当前该显示的帧下标；不是动画给 NIL。全局关闭动画时给 0。"
  (let ((animation (image-object-animation object)))
    (when animation
      (if *image-animation-enabled*
          (image-animation-frame-at animation (%animation-elapsed object))
          0))))

(defun image-object-current-pattern (object)
  "OBJECT 当前该画的 pattern：动画按播放时钟选帧，静态就是解码后的图。"
  (let ((animation (image-object-animation object)))
    (if (and animation
             (> (image-animation-frame-count animation) 1)
             *image-animation-enabled*)
        (progn
          (let ((state (%playback-state animation)))
            (unless (or (%animation-playback-start state)
                        (%animation-playback-paused-p state))
              (setf (%animation-playback-start state) (get-internal-real-time))))
          (let ((index (image-animation-frame-at animation
                                                 (%animation-elapsed object))))
            (or (and index
                     (aref (image-animation-frames animation) index))
                (%pattern object))))
        ;; 走 IMAGE-OBJECT-PATTERN 而不是直接取 %PATTERN：DSL 绘图缓存要能按
        ;; 渲染代际发现过期（见 *DRAWING-RENDER-GENERATION*）。
        (image-object-pattern object))))

(defun image-object-animation-next-delay (object)
  "OBJECT 到下一帧还有多少秒；暂停/播完/关闭动画给 NIL。"
  (let ((animation (%animation object)))
    (when (and animation
               (> (image-animation-frame-count animation) 1)
               *image-animation-enabled*)
      (let ((state (%playback-state animation)))
        (unless (%animation-playback-paused-p state)
          (let ((elapsed (%animation-elapsed object)))
            (unless (image-animation-finished-p animation elapsed)
              (unless (%animation-playback-start state)
                (setf (%animation-playback-start state)
                      (get-internal-real-time)))
              (image-animation-next-frame-delay
               animation (%animation-elapsed object)))))))))

(defun image-object-animation-reset (object)
  "把 OBJECT 的播放时钟拨回第 0 帧并清暂停；同动画的其他对象一起回第 0 帧。"
  (let* ((animation (%animation object))
         (state (and animation (%playback-state animation))))
    (when state
      (setf (%animation-playback-start state) nil
            (%animation-playback-paused-p state) nil
            (%animation-playback-paused-at state) 0d0)))
  object)

(defun image-object-animation-pause (object)
  "暂停 OBJECT 的动画；返回是否本来就在播。"
  (let* ((animation (%animation object))
         (state (and animation (%playback-state animation))))
    (when (and state
               (image-object-animated-p object)
               (not (%animation-playback-paused-p state)))
      (setf (%animation-playback-paused-at state) (%animation-elapsed object)
            (%animation-playback-paused-p state) t)
      t)))

(defun image-object-animation-resume (object)
  "恢复 OBJECT 的动画；从暂停的那一帧继续。"
  (let* ((animation (%animation object))
         (state (and animation (%playback-state animation))))
    (when (and state
               (image-object-animated-p object)
               (%animation-playback-paused-p state))
      (let ((units (coerce internal-time-units-per-second 'double-float)))
        (setf (%animation-playback-start state)
              (round (- (get-internal-real-time)
                        (* (%animation-playback-paused-at state) units)))
              (%animation-playback-paused-p state) nil))
      t)))

(defun %image-animation-pending-p (object)
  "APNG 已识别但还没解完：先让 surface 把占位框登记成动画，定时重画等它。"
  (and (image-object-apng-source-p object)
       (null (%animation object))
       (member (image-object-decode-state object) '(:idle :running))))

;;; image 包是可选后端：base 只定义协议，这里给 image-object 补实现。
(defmethod eikonal.editor.api:animated-inline-object-p ((object image-object))
  (or (image-object-animated-p object)
      (%image-animation-pending-p object)))

(defmethod eikonal.editor.api:animated-inline-object-frame-token ((object image-object))
  (let ((animation (%animation object)))
    (and animation
         (if *image-animation-enabled*
             (image-animation-frame-at animation (%animation-elapsed object))
             0))))

(defmethod eikonal.editor.api:animated-inline-object-next-delay ((object image-object))
  (or (image-object-animation-next-delay object)
      (and (%image-animation-pending-p object) 0.05)))

(defun %image-candidate-key (object)
  (mapcar #'namestring (%resolved-source object)))

(defun image-object-candidate-path (object)
  "The first existing candidate path for OBJECT, caching the answer.

NIL when OBJECT is not a candidate list or none exists.  The cache is cleared by
REFRESH-IMAGE-OBJECT so a file that appears later is found on the next attempt.
"
  (when (image-object-candidates-p object)
    (let* ((key (%image-candidate-key object))
           (shared (gethash key *image-candidate-cache*))
           (cached (%candidate-path object)))
      (or (and shared (probe-file shared) shared)
          (and cached (probe-file cached) cached)
          (let ((found (%first-existing-candidate (%resolved-source object))))
            (setf (%candidate-path object) found)
            (when found (setf (gethash key *image-candidate-cache*) found))
            found)))))

(defvar *bitmap-backend-state* :unknown
  "EIKONAL.CLIM.BITMAPS 的加载状态：:UNKNOWN / :OK / :FAILED。只试一次。")

(defun ensure-bitmap-backend ()
  "首次解码时尝试加载位图后端；成功/失败都记住，RELOAD 会重置后再试。"
  (when (eq *bitmap-backend-state* :unknown)
    (setf *bitmap-backend-state*
          (handler-case
              (progn (asdf:load-system "eikonal.clim.bitmaps") :ok)
            (error () :failed))))
  (eq *bitmap-backend-state* :ok))

(defparameter +pathname-image-formats+
  '(("png" . :png) ("jpg" . :jpeg) ("jpeg" . :jpeg) ("gif" . :gif)
    ("tif" . :tiff) ("tiff" . :tiff) ("tga" . :tga)
    ("pbm" . :pbm) ("pgm" . :pgm) ("ppm" . :ppm) ("pnm" . :pnm)
    ("xpm" . :xpm) ("bmp" . :bmp) ("svg" . :svg) ("pdf" . :pdf))
  "扩展名 → 解码格式；显式传给 MAKE-PATTERN-FROM-BITMAP-FILE，不靠扩展名分派。")

(defun pathname-image-format (pathname)
  (cdr (assoc (string-downcase (or (pathname-type pathname) ""))
              +pathname-image-formats+ :test #'string=)))

(defun sniff-image-format (pathname)
  "读文件头认 PNG/JPEG/GIF/TIFF/BMP；认不出给 NIL。"
  (handler-case
      (with-open-file (in pathname :element-type '(unsigned-byte 8))
        (let ((head (make-array 12 :element-type '(unsigned-byte 8)
                                   :fill-pointer 0)))
          (loop repeat 12
                for byte = (read-byte in nil nil)
                while byte
                do (vector-push byte head))
          (labels ((prefix-at-p (string start)
                     (and (>= (length head) (+ start (length string)))
                          (loop for i below (length string)
                                always (= (aref head (+ start i))
                                          (char-code (char string i))))))
                   (prefix-p (string)
                     (prefix-at-p string 0)))
            (cond ((and (>= (length head) 8)
                        (= (aref head 0) #x89)
                        (prefix-at-p
                         (format nil "PNG~c~c~c" #\Return #\Newline #\Sub)
                         1))
                   :png)
                  ((and (>= (length head) 3)
                        (= (aref head 0) #xFF) (= (aref head 1) #xD8)
                        (= (aref head 2) #xFF))
                   :jpeg)
                  ((prefix-p "GIF8") :gif)
                  ((or (prefix-p "II*") (prefix-p "MM")) :tiff)
                  ((prefix-p "BM") :bmp)
                  (t nil)))))
    (error () nil)))

(defun %decode-image-path (pathname)
  "按扩展名/文件头解码 PATHNAME；返回 pattern。"
  (ensure-bitmap-backend)
  (let ((format (or (pathname-image-format pathname)
                    (sniff-image-format pathname))))
    (if format
        (eikonal.clim:make-pattern-from-bitmap-file pathname :format format)
        (eikonal.clim:make-pattern-from-bitmap-file pathname))))

(defparameter +max-image-file-bytes+ (* 32 1024 1024)
  "单个图片文件的大小上限；超过不读像素，直接占位。")

(defparameter +max-image-pixels+ (* 64 1000 1000)
  "解码后的像素数上限（宽×高）；超过不读像素，直接占位。")

(defun image-dimensions-from-header (pathname)
  "从 PNG/GIF/JPEG 文件头读 (values 宽 高)；认不出给 NIL。"
  (handler-case
      (with-open-file (in pathname :element-type '(unsigned-byte 8))
        (let ((first (make-array 8 :element-type '(unsigned-byte 8)
                                   :fill-pointer 0)))
          (loop repeat 8
                for byte = (read-byte in nil nil)
                while byte
                do (vector-push byte first))
          (flet ((u16-be (a b) (logior (ash a 8) b))
                 (u32-be (a b c d) (logior (ash a 24) (ash b 16) (ash c 8) d)))
            (cond
              ((and (= (length first) 8)
                    (= (aref first 0) #x89))
               (let ((header (make-array 16 :element-type '(unsigned-byte 8))))
                 (read-sequence header in)
                 (values (u32-be (aref header 8) (aref header 9)
                                 (aref header 10) (aref header 11))
                         (u32-be (aref header 12) (aref header 13)
                                 (aref header 14) (aref header 15)))))
              ((and (= (length first) 8)
                    (= (aref first 0) (char-code #\G)))
               (values (logior (aref first 6) (ash (aref first 7) 8))
                       (logior (aref first 8) (ash (aref first 9) 8))))
              ((and (= (length first) 8)
                    (= (aref first 0) #xFF) (= (aref first 1) #xD8))
               (loop
                 (let ((marker (read-byte in nil nil)))
                   (unless marker (return nil))
                   (unless (= marker #xFF) (return nil))
                   (let ((code (read-byte in nil nil)))
                     (cond
                       ((null code) (return nil))
                       ((= code #xD8) nil)
                       ((= code #xD9) (return nil))
                       ((= code #xDA) (return nil))
                       ((member code '(#xC0 #xC1 #xC2 #xC3 #xC5 #xC6
                                       #xC7 #xC9 #xCA #xCB #xCD #xCE #xCF))
                        (read-byte in) (read-byte in)
                        (read-byte in)
                        (let ((height (logior (ash (read-byte in) 8)
                                              (read-byte in)))
                              (width (logior (ash (read-byte in) 8)
                                             (read-byte in))))
                          (return (values width height))))
                       (t (let ((length (logior (ash (read-byte in) 8)
                                                (read-byte in))))
                            (loop repeat (- length 2)
                                  do (read-byte in nil nil)))))))))
              (t nil)))))
    (error () nil)))

(defun %svg-object-source-string-p (object)
  (%svg-source-string-p (image-object-source object)))

(defun %render-svg-object (object)
  "SVG 路径或源码字符串 → pattern（按显示宽度栅格化，带缓存）。"
  (let* ((source (image-object-source object))
         (text-p (%svg-object-source-string-p object))
         (path (unless text-p (%object-image-path object))))
    (when (or text-p (and path (probe-file path)))
      (multiple-value-bind (natural-width natural-height)
          (if text-p
              (svg-intrinsic-size-from-string source)
              (svg-intrinsic-size path))
        (multiple-value-bind (target-width)
            (image-display-size-for
             natural-width natural-height
             (image-object-width object)
             (image-object-max-width object))
          (let ((key (if text-p
                         (list :svg-string (sxhash source) (length source)
                               target-width)
                         (%image-cache-key path (list :svg target-width)))))
            (setf (%cache-key object) key)
            (or (cached-image-pattern-by-key key)
                (cache-image-pattern-by-key
                 key
                 (if text-p
                     (svg-pattern-from-string source target-width)
                     (svg-pattern path target-width))))))))))

(defun %provider-intrinsic-size (object)
  "provider 给的 (values 宽 高)；没有 provider/钩子给 NIL。"
  (let* ((format (image-object-format object))
         (provider (find-image-format-provider format)))
    (when (and provider (image-provider-intrinsic-size provider))
      (multiple-value-bind (width height)
          (funcall (image-provider-intrinsic-size provider) object)
        (when (and width height (plusp width) (plusp height))
          (setf (%intrinsic-size object) (cons width height))
          (values width height))))))

(defun %decode-raster-object (object)
  "栅格路径：APNG 优先，否则位图；体积/像素上限与失败原因保持原行为。"
  (let ((path (%object-image-path object)))
    (cond
      ((or (null path) (not (probe-file path)))
       (setf (image-object-failure-reason object) "文件不存在")
       nil)
      ((> (with-open-file (in path :element-type '(unsigned-byte 8))
            (file-length in))
          +max-image-file-bytes+)
       (setf (image-object-failure-reason object) "文件太大")
       nil)
      (t
       (multiple-value-bind (animation reason)
           (%image-animation-for-object object)
         (if animation
             (%install-image-animation object animation)
             (progn
               (when reason
                 (setf (image-object-failure-reason object) reason))
               (let ((cached (cached-image-pattern path)))
                 (or cached
                     (multiple-value-bind (width height)
                         (image-dimensions-from-header path)
                       (if (and width height
                                (> (* width height) +max-image-pixels+))
                           (progn
                             (setf (image-object-failure-reason object)
                                   (format nil "图片太大（~dx~d）"
                                           width height))
                             nil)
                           (let ((pattern (%decode-image-path path)))
                             (cache-image-pattern path pattern)
                             pattern))))))))))))

(defun %decode-bytes-object (object provider format)
  "嵌入字节：APNG 优先，否则 provider / 位图 reader。"
  (multiple-value-bind (animation reason)
      (%image-animation-for-object object)
    (if animation
        (%install-image-animation object animation)
        (progn
          (when reason
            (setf (image-object-failure-reason object) reason))
          (if (and provider (image-provider-render-screen provider))
              (funcall (image-provider-render-screen provider) object)
              (%pattern-from-bytes (image-object-source object) format))))))

(defun %decode-image-object (object)
  "OBJECT 第一次解码：先试 APNG，再按格式走 provider / 位图回退。"
  (setf (%pattern-tried-p object) t)
  (when (image-object-missing-file-p object)
    (setf (%pattern object) nil
          (image-object-failure-reason object) "文件不存在")
    (return-from %decode-image-object nil))
  (handler-case
      (setf (%pattern object)
            (let* ((format (image-object-format object))
                   (provider (find-image-format-provider format)))
              (cond
                ((image-object-bytes-p object)
                 (%decode-bytes-object object provider format))
                ((and provider (image-provider-render-screen provider))
                 (funcall (image-provider-render-screen provider) object))
                ((member format '(:svg :pdf :dsl) :test #'eq)
                 (setf (image-object-failure-reason object)
                       (format nil "没有 ~(~a~) 屏幕 provider" format))
                 nil)
                (t
                 (%decode-raster-object object)))))
    (error (condition)
      (setf (%pattern object) nil
            (image-object-failure-reason object)
            (princ-to-string condition))))
  (when (and (null (%pattern object))
             (null (image-object-failure-reason object)))
    (setf (image-object-failure-reason object) "没有可用的图片解码器"))
  (%pattern object))

(defun %drawing-pattern-stale-p (object)
  "OBJECT 是按旧 DSL 渲染代际解出的 drawing pattern？"
  (and (eq (image-object-format object) :dsl)
       (%pattern-tried-p object)
       (let ((key (%cache-key object)))
         (and key
              (not (eql (fourth key) *drawing-render-generation*))))))

(defun image-object-pattern (object)
  "OBJECT 解码后的 CLIM pattern；解码不了给 NIL，并把原因记在 FAILURE-REASON。"
  (when (%drawing-pattern-stale-p object)
    (refresh-image-object object))
  (unless (%pattern-tried-p object)
    (%decode-image-object object))
  (%pattern object))

(defun %pattern-from-bytes (bytes format)
  "Decode BYTES by writing them to a short-lived file for CLIM's reader.

The bitmap API takes a path, not a byte vector; the temporary file lives only for
the call, so the pattern must already hold the decoded pixels (it does).
"
  (ensure-bitmap-backend)
  (let* ((extension (or (image-format-extension format)
                        (error "不支持的图片字节格式：~s" format)))
         (temporary (merge-pathnames
                     (format nil "eikonal-image-~d-~d.~a"
                             (get-universal-time) (random 1000000) extension)
                     (uiop:temporary-directory))))
    (unwind-protect
         (progn
           (with-open-file (out temporary :direction :output
                                          :if-exists :supersede
                                          :element-type '(unsigned-byte 8))
             (write-sequence bytes out))
           (eikonal.clim:make-pattern-from-bitmap-file temporary))
      ; swallow-ok: 图片缓存键/mtime/临时文件/刷新当前 pane 的可选/清理路径
      (ignore-errors (delete-file temporary)))))

(defun refresh-image-object (object)
  "Drop OBJECT's decoded pattern and failure cache so the next draw retries.

Useful after the file appears, changes, or a bitmap reader is loaded.
"
  (setf (%pattern object) nil
        (%display-pattern object) nil
        (%display-pattern-key object) nil
        (%pattern-tried-p object) nil
        (%candidate-path object) nil
        (%animation object) nil
        (%apng-source-p object) :unknown
        (%intrinsic-size object) nil
        (image-object-decode-state object) :idle
        (%decode-thread object) nil
        (image-object-failure-reason object) nil)
  (when (%cache-key object)
    (decf *image-pattern-cache-bytes*
          (gethash (%cache-key object) *image-pattern-cache-sizes* 0))
    (remhash (%cache-key object) *image-pattern-cache*)
    (remhash (%cache-key object) *image-pattern-cache-sizes*)
    (setf *image-pattern-cache-order*
          (remove (%cache-key object) *image-pattern-cache-order* :test #'equal))
    (setf (%cache-key object) nil))
  (setf *bitmap-backend-state* :unknown)
  (when (image-object-candidates-p object)
    (remhash (%image-candidate-key object) *image-candidate-cache*))
  (let ((path (if (image-object-candidates-p object)
                  (image-object-candidate-path object)
                  (%resolved-source object))))
    (when path
      (remove-image-animation-cache path)
      (let ((key (%image-cache-key path)))
        (when (gethash key *image-pattern-cache*)
          (decf *image-pattern-cache-bytes*
                (gethash key *image-pattern-cache-sizes* 0)))
        (remhash key *image-pattern-cache*)
        (remhash key *image-pattern-cache-sizes*)
        (setf *image-pattern-cache-order*
              (remove key *image-pattern-cache-order* :test #'equal)))))
  object)

(defconstant +placeholder-width+ 160)
(defconstant +placeholder-height+ 100)

(defvar *auto-fit-width* nil
  "排版给出的可用宽度；对象没有显式 WIDTH/MAX-WIDTH 时按它等比缩小，画的时候也用
同一个宽度。绑定是动态的：typeset 在量盒时绑栏宽，画盒时绑盒宽。")

(defun image-display-size-for (natural-width natural-height width max-width)
  "按 WIDTH/MAX-WIDTH 算显示尺寸；保持宽高比，至少 1 像素高。"
  (let* ((target (or width
                     (and max-width
                          (> natural-width max-width)
                          max-width))))
    (if (and target (plusp target) (plusp natural-width))
        (let ((scale (/ target natural-width)))
          (values target (max 1 (round (* natural-height scale)))))
        (values natural-width natural-height))))

(defparameter +image-display-pattern-byte-limit+ (* 64 1024 1024)
  "Target-size display patterns larger than this are not cached.

The display copy lives in the image object itself, so the bound is per
object; that makes page replay reuse it instead of allocating another copy on
every paint while keeping any one object from pinning an unbounded bitmap.")

(defun %scaled-image-pattern (pattern width height)
  "A nearest-neighbour copy of PATTERN at WIDTH x HEIGHT, or NIL.

The current MEDIUM-DRAW-PATTERN* path draws a transformed-pattern by mapping
each destination pixel through the inverse transform and rounding with
FLOOR[...+0.5].  Use the same mapping here, clamping at the last source pixel
so the target edge does not read past the array.  Return NIL for any pattern
that is not a plain ARGB image-pattern, or when the target exceeds the byte
budget; the caller then keeps the old transformed-pattern fallback."
  (when (and (typep pattern 'eikonal.clim.extensions:image-pattern)
             (integerp width) (integerp height)
             (plusp width) (plusp height)
             (<= (* width height 4) +image-display-pattern-byte-limit+))
    (let* ((source (eikonal.clim.extensions:pattern-array pattern))
           (source-height (array-dimension source 0))
           (source-width (array-dimension source 1)))
      (when (and (plusp source-width) (plusp source-height))
        (let ((destination (make-array (list height width)
                                       :element-type (array-element-type source)))
              (xmap (make-array width :element-type 'fixnum))
              (ymap (make-array height :element-type 'fixnum)))
          (dotimes (x width)
            (setf (aref xmap x)
                  (min (1- source-width)
                       (floor (+ (* 2 x source-width) width)
                              (* 2 width)))))
          (dotimes (y height)
            (setf (aref ymap y)
                  (min (1- source-height)
                       (floor (+ (* 2 y source-height) height)
                              (* 2 height)))))
          (dotimes (y height)
            (let ((sy (aref ymap y)))
              (dotimes (x width)
                (setf (aref destination y x)
                      (aref source sy (aref xmap x))))))
          (make-instance (class-of pattern) :array destination))))))

(defun %image-display-pattern (object pattern width height)
  "Return OBJECT's cached display-size PATTERN for WIDTH x HEIGHT, or NIL.

The key includes the source pattern itself (a new decode is a new generation),
the target size and the PDF page/DPI.  Animated objects return NIL: a fixed
frame must not become the per-object display cache."
  (when (and (null (%animation object))
             (integerp width) (integerp height)
             (plusp width) (plusp height)
             (not (and (= width (eikonal.clim:pattern-width pattern))
                       (= height (eikonal.clim:pattern-height pattern)))))
    (let* ((key (list pattern width height
                      (image-object-page object)
                      (image-object-dpi object)))
           (cached (and (equal key (%display-pattern-key object))
                        (%display-pattern object))))
      (or cached
          (let ((scaled (%scaled-image-pattern pattern width height)))
            (when scaled
              (setf (%display-pattern object) scaled
                    (%display-pattern-key object) key)
              scaled))))))

;;; ---------------------------------------------------------------------------
;;; 行内对象协议
;;; ---------------------------------------------------------------------------

(defmethod api:inline-object-p ((object image-object))
  (declare (ignore object))
  t)

(defun %object-provider-size (object)
  "provider 给的固有尺寸 (WIDTH . HEIGHT)，带对象缓存；没有给 NIL。"
  (or (%intrinsic-size object)
      (multiple-value-bind (width height) (%provider-intrinsic-size object)
        (when (and width height)
          (cons width height)))))

(defun image-object-natural-size (object)
  "OBJECT 的原图像素尺寸。

**不解码像素**也算得出来：位图路径读文件头，SVG/PDF/DSL 问 provider；
异步解码还没完成时版面已经能按正确的宽高排好。字节来源只能真解码。"
  (let ((animation (%animation object))
        (provider-size (%object-provider-size object)))
    (cond
      (animation
       (values (image-animation-canvas-width animation)
               (image-animation-canvas-height animation)))
      (provider-size
       (values (car provider-size) (cdr provider-size)))
      ((%pattern object)
       (values (eikonal.clim:pattern-width (%pattern object))
               (eikonal.clim:pattern-height (%pattern object))))
      ((member (image-object-format object) '(:svg :pdf :dsl) :test #'eq)
       (values nil nil))
      (t
       (let ((path (%object-image-path object)))
         (multiple-value-bind (width height)
             (if (and path (probe-file path))
                 (image-dimensions-from-header path)
                 (values nil nil))
           (if (and width height)
               (values width height)
               (let ((decoded (image-object-pattern object)))
                 (if decoded
                     (values (eikonal.clim:pattern-width decoded)
                             (eikonal.clim:pattern-height decoded))
                     (values nil nil))))))))))

(defun %call-refresh-current-pane ()
  "解码线程里请编辑器重画一次；没有编辑器（headless 测试）就算了。"
  (let ((symbol (find-symbol "REFRESH-CURRENT-PANE" "EIKONAL.API")))
    (when (and symbol (fboundp symbol))
      ; swallow-ok: 图片缓存键/mtime/临时文件/刷新当前 pane 的可选/清理路径
      (ignore-errors (funcall symbol)))))

(defun image-object-start-async-decode (object)
  "异步解码 OBJECT：后台线程解完把状态置 :DONE/:ERROR 并请编辑器重画。"
  (unless (member (image-object-decode-state object) '(:running :done :error))
    (setf (image-object-decode-state object) :running)
    (setf (%decode-thread object)
          (bordeaux-threads:make-thread
           (lambda ()
             (unwind-protect
                  (progn
                    (image-object-pattern object)
                    (setf (image-object-decode-state object)
                          (if (%pattern object) :done :error)))
               (unless (member (image-object-decode-state object) '(:done :error))
                 (setf (image-object-decode-state object) :error))
               (%call-refresh-current-pane)))
           :name "eikonal-image-decode")))
  object)

(defun image-object-wait (object &key (timeout 30))
  "等 OBJECT 的异步解码结束（最多 TIMEOUT 秒）；返回解码状态。"
  (let ((deadline (+ (get-internal-real-time)
                     (* timeout internal-time-units-per-second))))
    (loop while (eq (image-object-decode-state object) :running)
          until (> (get-internal-real-time) deadline)
          do (sleep 0.01))
    (image-object-decode-state object)))

(defmethod api:inline-object-metrics ((object image-object) stream)
  (declare (ignore stream))
  (multiple-value-bind (natural-width natural-height)
      (image-object-natural-size object)
    (if (and natural-width natural-height)
        (multiple-value-bind (width height)
            (image-display-size-for
             natural-width natural-height
             (image-object-width object)
             (or (image-object-max-width object) *auto-fit-width*))
          (values width height 0))
        (values +placeholder-width+ +placeholder-height+ 0))))

(defparameter *auto-async-image-formats* '(:pdf :dsl :svg)
  "GUI 里第一次画就自动放到后台解码的向量格式。

PDF 页栅格化和 DSL/SVG 绘图渲染实测都能到半秒以上（2026-12-17 main_v2 的
PDF 图 660ms、DSL 图 585ms），而且整页录制阶段会提前碰到屏外的图：同步解码
会让一次滚轮换页卡住整秒。先占位、后台解完再重画，滚动就不等它。

导出（SVG/PNG/PDF）走非 output-recording stream，不会进这里，仍同步解完再画。")

(defun %auto-async-image-p (object stream)
  "OBJECT 在 STREAM 上是否应该自动进入后台解码。"
  (or (image-object-apng-source-p object)
      (and (eikonal.clim:output-recording-stream-p stream)
           (member (image-object-format object)
                   *auto-async-image-formats* :test #'eq))))

(defmethod api:draw-inline-object ((object image-object) stream x y ascent)
  ;; APNG 解码比静态 PNG 重：第一次画之前先扫头，认出 APNG 就自动走异步，
  ;; 先用 IHDR 的尺寸占位，后台解完再重画。普通静态图片仍走原来的同步路径。
  ;; 2026-12-17：PDF/DSL/SVG 在 GUI 里也自动异步——整页录制会预解屏外的图，
  ;; 同步解会让换页卡住半秒到一秒。导出流不受影响。
  (when (and (null (%pattern object))
             (null (%pattern-tried-p object))
             (not (image-object-async-p object))
             (%auto-async-image-p object stream))
    (setf (image-object-async-p object) t))
  ;; 异步对象：没解码就启动线程并画占位（版面尺寸已由文件头给出），解完会重画。
  (when (and (image-object-async-p object)
             (null (%pattern object)))
    (image-object-start-async-decode object))
  (unless (%pattern-tried-p object)
    (unless (image-object-async-p object)
      (image-object-pattern object)))
  (let ((pattern (if (%animation object)
                     (image-object-current-pattern object)
                     (%pattern object))))
    (if pattern
        (multiple-value-bind (width height)
            (image-display-size-for
             (eikonal.clim:pattern-width pattern)
             (eikonal.clim:pattern-height pattern)
             (image-object-width object)
             (or (image-object-max-width object) *auto-fit-width*))
          (if (and (= width (eikonal.clim:pattern-width pattern))
                   (= height (eikonal.clim:pattern-height pattern)))
              (eikonal.clim:draw-pattern* stream pattern x (- y ascent))
              ;; RD3.1: reuse a nearest-neighbour copy at the display size.
              ;; The old transformed-pattern path re-samples the whole source
              ;; bitmap on every paint; the cached copy is drawn natively.
              ;; Patterns that cannot be copied (non-image or huge) keep the
              ;; transformed-pattern fallback.
              (let ((display (%image-display-pattern object pattern width height)))
                (if display
                    (eikonal.clim:draw-pattern* stream display x (- y ascent))
                    ;; MEDIUM-DRAW-PATTERN* 的变换坐标实现会先变换 x/y、再把 medium
                    ;; 恢复成 identity；pattern 自身不会随 :TRANSFORMATION 缩放，结果
                    ;; 图片总以原生像素尺寸画在目标框左上角。必须把 pattern 包成
                    ;; transformed-pattern，再在目标位置、identity 变换下画。
                    (let* ((scale-x (/ width (eikonal.clim:pattern-width pattern)))
                           (scale-y (/ height (eikonal.clim:pattern-height pattern)))
                           (scaled (eikonal.clim:transform-region
                                    (eikonal.clim:make-scaling-transformation*
                                     scale-x scale-y 0 0)
                                    pattern)))
                      (eikonal.clim:draw-pattern* stream scaled x (- y ascent)))))))
        (progn
          (multiple-value-bind (width height)
              (let ((natural (multiple-value-list
                              (image-object-natural-size object))))
                (if (and (first natural) (second natural))
                    (multiple-value-bind (w h)
                        (image-display-size-for
                         (first natural) (second natural)
                         (image-object-width object)
                         (or (image-object-max-width object) *auto-fit-width*))
                      (values w h))
                    (values +placeholder-width+ +placeholder-height+)))
            (eikonal.clim:draw-rectangle* stream x (- y ascent)
                                          (+ x width)
                                          (+ (- y ascent) height)
                                          :filled nil)
            ;; 缺图占位的文件名在框内居中（用户要求）。
            (let* ((label (image-object-placeholder-label object))
                   (top (- y ascent)))
              (multiple-value-bind (text-width text-ascent text-descent)
                  (%image-placeholder-text-metrics stream label)
                (multiple-value-bind (label-x label-y)
                    (image-object-placeholder-label-position
                     x top width height text-width text-ascent text-descent)
                  (eikonal.clim:draw-text* stream label label-x label-y)))))
          (when (and (image-object-async-p object)
                     (member (image-object-decode-state object) '(:idle :running)))
            (eikonal.clim:draw-text* stream "decoding…" (+ x 8) (+ (- y ascent) 16)))
          (when (and (image-object-failure-reason object)
                     (not (image-object-missing-file-p object)))
            (eikonal.clim:draw-text* stream
                                     (image-object-failure-reason object)
                                     (+ x 8) (+ (- y ascent) 34)))))))

;;; presentation 类型与类同名会撞，所以叫 image-object-type（与 rich-text-run 同理）。
(eval-when (:compile-toplevel :load-toplevel :execute)
  (eikonal.clim:define-presentation-type image-object-type ()
    :inherit-from t))

(defmethod api:inline-object-presentation-type ((object image-object))
  (declare (ignore object))
  'image-object-type)

;;; ---------------------------------------------------------------------------
;;; 进缓冲区 / 进 .eikon
;;; ---------------------------------------------------------------------------

(defmethod api:insert-document-object (buffer cursor (object image-object))
  "A picture is one item: the editing commands move over it as a unit."
  (api:insert-nodes-at-cursor
   buffer cursor (list (api:make-inline-object object)))
  :object)

(defmethod make-load-form ((object image-object) &optional environment)
  (declare (ignore environment))
  (let* ((format (image-object-format object))
         (source (image-object-source object))
         ;; PF1.2 写端：嵌入字节可以由写端收进 (pagedata …)，正文只留 (data-ref NAME)。
         (source-form
           (or (and (image-object-bytes-p object)
                    (eikonal.page:page-payload-reference format source))
               (api:document-value-form source))))
    `(image ,source-form
            :format ,(api:document-value-form format)
            ,@(when (and (eq format :pdf) (image-object-page object))
                (list :page (image-object-page object)))
            ,@(when (and (eq format :pdf)
                         (/= (or (image-object-dpi object) 96) 96))
                (list :dpi (image-object-dpi object)))
            ,@(when (image-object-alt object)
                (list :alt (api:document-value-form (image-object-alt object))))
            ,@(when (image-object-width object)
                (list :width (image-object-width object)))
            ,@(when (image-object-max-width object)
                (list :max-width (image-object-max-width object))))))

;;; ---------------------------------------------------------------------------
;;; 导出 spec / 资源（IMG-R5）：导出层只消费这些，不按具体格式分派
;;; ---------------------------------------------------------------------------

(define-condition image-export-error (error)
  ((message :initarg :message :initform "" :reader image-export-error-message))
  (:report (lambda (condition stream)
             (format stream "图片导出失败：~a"
                     (image-export-error-message condition)))))

(defun image-object-provider (object)
  "OBJECT 的有效格式 provider；没有给 NIL。"
  (find-image-format-provider (image-object-format object)))

(defun image-object-export-spec (object)
  "导出层消费的描述（plist）。

有 provider 时问 provider；否则给通用描述：格式、来源、解析路径、PDF 页号、
显示宽度。导出层不再按类/具体格式写死分支。"
  (let* ((format (image-object-format object))
         (provider (find-image-format-provider format)))
    (or (and provider
             (image-provider-export-spec provider)
             (funcall (image-provider-export-spec provider) object))
        (list :format format
              :source (image-object-source object)
              :resolved (and (not (image-object-bytes-p object))
                             (not (%svg-object-source-string-p object))
                             (%object-image-path object))
              :page (image-object-page object)
              :dpi (image-object-dpi object)
              :width (image-object-width object)
              :max-width (image-object-max-width object)
              :alt (image-object-alt object)))))

(defun image-object-dependencies (object)
  "导出 OBJECT 时需要复制/生成的来源文件列表。"
  (let* ((format (image-object-format object))
         (provider (find-image-format-provider format))
         (spec (image-object-export-spec object)))
    (or (and provider
             (image-provider-dependencies provider)
             (funcall (image-provider-dependencies provider) object))
        (let ((resolved (getf spec :resolved)))
          (cond
            (resolved (list resolved))
            ((image-object-bytes-p object) nil)
            (t nil))))))

(defun %fnv1a-64-bytes (bytes &optional (start 0) (end (length bytes)))
  (eikonal.util:fnv1a-64-octets bytes :start start :end end))

(defun %fnv1a-64-string (string)
  (eikonal.util:fnv1a-64 string))

(defun %file-content-hash (path)
  "文件的确定性 64 位内容哈希；读不了给 NIL。"
  (handler-case
      (with-open-file (in path :element-type '(unsigned-byte 8))
        (let ((buffer (make-array (* 64 1024) :element-type '(unsigned-byte 8)))
              (hash eikonal.util:+fnv-1a-64-offset+))
          (loop for count = (read-sequence buffer in)
                while (plusp count)
                do (setf hash (eikonal.util:fnv1a-64-update
                               hash buffer :end count)))
          hash))
    (error () nil)))

(defun image-object-export-hash (object)
  "同一份内容在多次导出中稳定的短哈希（用于 assets 去重/命名）。

Provider 的 :CACHE-KEY 钩子（如果提供）也进入哈希；DSL 用它把数据内容
身份纳入资源名，避免数据变化后复用旧资产。钩子报错时直接传播，导出入口会转成
IMAGE-EXPORT-ERROR。"
  (let* ((spec (image-object-export-spec object))
         (format (getf spec :format))
         (source (image-object-source object))
         (resolved (getf spec :resolved))
         (base-hash
           (cond
             ((and resolved (probe-file resolved))
              (or (%file-content-hash resolved)
                  (%fnv1a-64-string (namestring resolved))))
             ((image-object-bytes-p object)
              (%fnv1a-64-bytes source))
             ((stringp source) (%fnv1a-64-string source))
             (t (%fnv1a-64-string (princ-to-string source)))))
         (provider (image-object-provider object))
         (provider-key (and provider
                            (image-provider-cache-key provider)
                            (funcall (image-provider-cache-key provider) object)))
         (hash (if provider-key
                   (%fnv1a-64-string
                    (format nil "~a|~s" base-hash provider-key))
                   base-hash)))
    (format nil "~(~8,'0x~)" (logand #xFFFFFFFF hash))))

(defun %asset-extension (object)
  (let* ((format (image-object-format object))
         (spec (image-object-export-spec object))
         (resolved (getf spec :resolved)))
    (or (and resolved (pathname-type resolved))
        (image-format-extension format)
        "bin")))

(defun %write-bytes-to-file (bytes path)
  (ensure-directories-exist path)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :element-type '(unsigned-byte 8))
    (write-sequence bytes out))
  path)

(defun %copy-image-asset (object target)
  (let* ((spec (image-object-export-spec object))
         (resolved (getf spec :resolved)))
    (cond
      ((and resolved (probe-file resolved))
       (ensure-directories-exist target)
       (uiop:copy-file resolved target)
       target)
      ((image-object-bytes-p object)
       (%write-bytes-to-file (image-object-source object) target))
      (t
       (error 'image-export-error
              :message (format nil "来源不存在：~a"
                               (or resolved (image-object-source object))))))))

(defun %platform-pdf-page-count (path)
  "Ask eikonal.pdf's :pdf-page provider for the page count, if it is loaded.

The provider owns backend selection (pdfinfo/pdftoppm/mutool) and the path
fence; eikonal.image only needs the number."
  (handler-case
      (let* ((package (find-package "EIKONAL.EDITOR.API"))
             (finder (and package (find-symbol "FIND-PLATFORM-PROVIDER" package)))
             (provider (and finder (fboundp finder)
                            (funcall finder :pdf-page)))
             (counter (getf provider :page-count)))
        (and counter (funcall counter (namestring path))))
    (error () nil)))

(defun %pdf-page-count (path)
  "页数：优先走 eikonal.pdf 的 :pdf-page provider，pdf 包缺席时才探 pdfinfo。

工具缺失/失败给 NIL（导出仍保留页号，让 LaTeX 报错）。"
  (or (%platform-pdf-page-count path)
      (handler-case
          (let* ((output (uiop:run-program
                          (list "pdfinfo" (namestring path))
                          :output :string :error-output nil
                          :ignore-error-status t))
                 (position (search "Pages:" output)))
            (and position
                 (parse-integer output :start (+ position 6) :junk-allowed t)))
        (error () nil))))

(defun %check-pdf-page (path page)
  (unless (probe-file path)
    (error 'image-export-error :message (format nil "PDF 不存在：~a" path)))
  (let ((count (%pdf-page-count path)))
    (when (and count (or (< page 1) (> page count)))
      (error 'image-export-error
             :message (format nil "PDF ~a 只有 ~d 页，页号 ~d 越界"
                              (file-namestring path) count page)))))

(defun %image-asset-hash-or-error (object)
  (handler-case (image-object-export-hash object)
    (image-export-error (condition) (error condition))
    (error (condition)
      (error 'image-export-error
             :message (format nil "计算图像资源身份失败：~a" condition)))))

(defun image-object-latex-asset (object directory &key (prefix "img"))
  "把 OBJECT 变成 LaTeX 可 includegraphics 的 assets 文件。

DIRECTORY 是导出目录（绝对路径）；文件写进 DIRECTORY/assets/。返回 plist：
(:path assets/name.pdf :page N :format :pdf :vector T)。

- 位图复制原文件；
- PDF 复制原文件并保留页号（不先栅格化）；
- SVG / DSL 生成矢量 PDF；缺矢量工具时退回 PNG 并在 *error-output* 记明；
- 文件缺失、页号越界、转换失败明确报 IMAGE-EXPORT-ERROR。
"
  (let* ((spec (image-object-export-spec object))
         (format (getf spec :format))
         (source (image-object-source object))
         (resolved (getf spec :resolved))
         (hash (%image-asset-hash-or-error object))
         (base (format nil "~a-~a" prefix hash))
         (assets (merge-pathnames "assets/" (uiop:ensure-directory-pathname directory))))
    (ensure-directories-exist assets)
    (flet ((asset (name)
             (format nil "assets/~a" name)))
      (cond
        ((eq format :pdf)
         (%check-pdf-page resolved (or (getf spec :page) 1))
         (let ((target (merge-pathnames (format nil "~a.pdf" base) assets)))
           (%copy-image-asset object target)
           (list :path (asset (format nil "~a.pdf" base))
                 :page (or (getf spec :page) 1)
                 :format :pdf
                 :vector t)))
        ((eq format :svg)
         (let* ((target-pdf (merge-pathnames (format nil "~a.pdf" base) assets))
                (target-png (merge-pathnames (format nil "~a.png" base) assets))
                (svg-source (if (%svg-source-string-p source) source resolved)))
           (handler-case
               (progn
                 (svg-source->pdf svg-source target-pdf)
                 (list :path (asset (format nil "~a.pdf" base))
                       :format :pdf :vector t))
             (error (condition)
               (format *error-output*
                       "~&IMG1: SVG 矢量导出失败（~a），退回 PNG。~%" condition)
               (svg-source->png svg-source target-png
                                :width (or (getf spec :width) 800))
               (list :path (asset (format nil "~a.png" base))
                     :format :png :vector nil)))))
        ((eq format :dsl)
         (let* ((svg (handler-case
                         (drawing-source->svg
                          source
                          :base-directory (image-object-data-directory object))
                       (error (condition)
                         (error 'image-export-error
                                :message (format nil "DSL 数据/渲染失败：~a"
                                                 condition)))))
                (target-pdf (merge-pathnames (format nil "~a.pdf" base) assets))
                (target-png (merge-pathnames (format nil "~a.png" base) assets)))
           (handler-case
               (progn
                 (svg-source->pdf svg target-pdf)
                 (list :path (asset (format nil "~a.pdf" base))
                       :format :pdf :vector t))
             (error (condition)
               (format *error-output*
                       "~&IMG1: DSL 矢量导出失败（~a），退回 PNG。~%" condition)
               (svg-source->png svg target-png
                                :width (or (getf spec :width) 800))
               (list :path (asset (format nil "~a.png" base))
                     :format :png :vector nil)))))
        (t
         (let* ((extension (%asset-extension object))
                (name (format nil "~a.~a" base extension))
                (target (merge-pathnames name assets)))
           (%copy-image-asset object target)
           (list :path (asset name) :format format :vector nil)))))))

;;; 直接加载这个系统也登记清单；EIKONAL.PACKAGE.RUNTIME 里那份让未加载时也能枚举。
(defun image-object-at-point (&optional (buffer (api:current-buffer)))
  "The image item at BUFFER's point, or NIL."
  (let ((item (and buffer (api:item-at-point buffer))))
    (and (typep item 'image-object) item)))

(api:define-internal-command (com-edit-image-at-point
                            :name "Edit the image's alt text at point"
                            :command-table api:global-table) ()
  "改光标处图片的 alt；不需要 presentation 选择。"
  (let ((object (image-object-at-point)))
    (if (null object)
        (eikonal.clim.esa.minibuffer:display-message "光标处没有图片。")
        (let* ((before (image-object-alt object))
               (alt (eikonal.clim:accept 'string :prompt "Alt text"
                                         :default (or before "")))
               (document (api:current-buffer)))
          (unless (equal before alt)
            (setf (image-object-alt object) alt)
            (when document
              (api:note-document-object-edit
               document
               (lambda () (setf (image-object-alt object) before))
               (lambda () (setf (image-object-alt object) alt))))
            (api:refresh-current-pane eikonal.clim:*application-frame*))
          alt))))

(api:define-internal-command (com-edit-image-alt
                                :name "Edit an image's alt text"
                                :command-table api:global-table)
    ((object 'image-object-type :prompt "image"))
  "改一张图片的无障碍/缺图替代文本；对象身份不变，改动的撤销进 document 事务。"
  (let* ((before (image-object-alt object))
         (alt (eikonal.clim:accept 'string
                                   :prompt "Alt text"
                                   :default (or before "")))
         (document (api:current-buffer)))
    (unless (equal before alt)
      (setf (image-object-alt object) alt)
      (when document
        (api:note-document-object-edit
         document
         (lambda () (setf (image-object-alt object) before))
         (lambda () (setf (image-object-alt object) alt))))
      (api:refresh-current-pane eikonal.clim:*application-frame*))
    alt))

(api:define-internal-command (com-reload-image
                                :name "Reload an image"
                                :command-table api:global-table)
    ((object 'image-object-type :prompt "image"))
  "清掉图片的 pattern/失败缓存，下一次绘制重新解码。"
  (refresh-image-object object)
  (api:refresh-current-pane eikonal.clim:*application-frame*)
  object)

(api:define-user-command (insert-image :name "Insert an image"
                              :command-table api:global-table) ()
  "读一个本地图片路径（可选显示宽度），插到当前光标处。"
  (let* ((path-text (eikonal.clim:accept 'string :prompt "Image file"
                                         :default ""))
         (path (and (plusp (length path-text)) (probe-file path-text))))
    (if (null path)
        (progn
          (eikonal.clim.esa.minibuffer:display-message "没有这个文件：~a" path-text)
          nil)
        (let* ((width-text (eikonal.clim:accept
                            'string
                            :prompt "Width in pixels (blank = natural)"
                            :default ""))
               (width (and (plusp (length width-text))
                           (parse-integer width-text :junk-allowed t)))
               (object (make-image (namestring path)
                                   :alt (file-namestring path)
                                   :width (and width (plusp width) width))))
          (api:insert-document-object (api:current-buffer)
                                    (api:point (api:current-buffer))
                                    object)
          (api:refresh-current-pane eikonal.clim:*application-frame*)
          (eikonal.clim.esa.minibuffer:display-message
           "已插入图片：~a" (file-namestring path))
          object))))

(api:define-user-command (image-open :name "Open an image in a viewer"
                            :command-table api:global-table) ()
  "把本地图片开在只读 document 窗口里；不按文本读，也不占主编辑区。"
  (let* ((path-text (eikonal.clim:accept 'string :prompt "Image file"
                                         :default ""))
         (path (and (plusp (length path-text)) (probe-file path-text))))
    (if (null path)
        (progn
          (eikonal.clim.esa.minibuffer:display-message "没有这个文件：~a" path-text)
          nil)
        (let* ((name (file-namestring path))
               (object (make-image (namestring path) :alt name))
               (document (api:make-simple-document
                          :nodes (list (api:make-inline-object object)))))
          (api:open-document-window document :title name)
          object))))

(api:define-user-command (image-toggle-animation-at-point
                          :name "Pause or resume the animation at point"
                          :command-table api:global-table) ()
  "暂停/恢复光标处 APNG 的播放。"
  (let ((object (image-object-at-point)))
    (cond
      ((null object)
       (eikonal.clim.esa.minibuffer:display-message "光标处没有图片。")
       nil)
      ((null (image-object-animation object))
       (eikonal.clim.esa.minibuffer:display-message "这张图片没有动画。")
       nil)
      (t
       (if (image-object-animation-pause object)
           (eikonal.clim.esa.minibuffer:display-message "动画已暂停。")
           (progn
             (image-object-animation-resume object)
             (eikonal.clim.esa.minibuffer:display-message "动画继续。")))
       (api:refresh-current-pane eikonal.clim:*application-frame*)
       object))))

(api:define-user-command (image-restart-animation-at-point
                          :name "Restart the animation at point"
                          :command-table api:global-table) ()
  "把光标处 APNG 的播放时钟拨回第 0 帧。"
  (let ((object (image-object-at-point)))
    (cond
      ((null object)
       (eikonal.clim.esa.minibuffer:display-message "光标处没有图片。")
       nil)
      ((null (image-object-animation object))
       (eikonal.clim.esa.minibuffer:display-message "这张图片没有动画。")
       nil)
      (t
       (image-object-animation-reset object)
       (api:refresh-current-pane eikonal.clim:*application-frame*)
       (eikonal.clim.esa.minibuffer:display-message "动画从头播放。")
       object))))

;;; MG1：图片不再是独立的运行时包，现在是 core 内的内容子系统。加载
;;; `eikonal.image` 即注册 image object kind 与 Markdown 图片 resolver；
;;; `eikonal.pdf` 等包按 ASDF 系统名加载它，没有单独的包生命周期。

;;; Markdown 图片：只有真实存在的本地路径才换成 image-object；远程 URL 仍显示 alt。
(defvar *image-base-directory* nil
  "相对图片路径的基准目录：聊天按会话锚点绑定，文档按文件目录绑定。")

(defun %relative-image-url-p (url)
  (and (stringp url)
       (not (uiop:absolute-pathname-p (pathname url)))
       (not (search "://" url))))

(defun markdown-image-object (url alt &key base-directory)
  "Markdown 图片 URL → image-object；相对路径按 BASE-DIRECTORY 解析。

BASE-DIRECTORY 为 NIL 时回落到 *IMAGE-BASE-DIRECTORY*（兼容直接调用/旧测试）。
"
  (handler-case
      (let* ((directory (or base-directory *image-base-directory*))
             (path (if (and (%relative-image-url-p url) directory)
                       (merge-pathnames url directory)
                       url)))
        (when (and path (probe-file path))
          (make-image (namestring path) :alt alt)))
    (error () nil)))

(defun markdown-image-resolver (payload context)
  "Inline resolver for Markdown images; CONTEXT supplies the base directory."
  (markdown-image-object
   (getf payload :url)
   (getf payload :alt)
   :base-directory (and context
                        (api:inline-resolver-context-base-directory context))))

(api:register-inline-resolver :image #'markdown-image-resolver)


;;; 用户入口：图片命令。
(api:define-user-command (edit-image-alt-at-point
                          :name "Edit the image's alt text at point"
                          :command-table api:global-table) ()
  "用户入口：改光标处图片的 alt。"
  (com-edit-image-at-point))

(api:define-user-command (edit-image-alt :name "Edit an image's alt text"
                          :command-table api:global-table)
    ((object 'image-object-type :prompt "image"))
  "用户入口：改一张图片的 alt。"
  (com-edit-image-alt object))

(api:define-user-command (reload-image :name "Reload an image"
                          :command-table api:global-table)
    ((object 'image-object-type :prompt "image"))
  "用户入口：清掉图片缓存并重画。"
  (com-reload-image object))

(defun %svg-object-intrinsic-size (object)
  (let ((source (image-object-source object)))
    (if (%svg-source-string-p source)
        (svg-intrinsic-size-from-string source)
        (let ((path (%object-image-path object)))
          (if (and path (probe-file path))
              (svg-intrinsic-size path)
              (values +svg-default-width+ +svg-default-height+))))))

(defun %svg-object-export-spec (object)
  (list :format :svg
        :source (image-object-source object)
        :resolved (unless (%svg-source-string-p (image-object-source object))
                    (%object-image-path object))
        :width (image-object-width object)
        :max-width (image-object-max-width object)
        :alt (image-object-alt object)))

(register-image-format-provider
 :svg
 :name "svg"
 :package "eikonal.image"
 :intrinsic-size #'%svg-object-intrinsic-size
 :render-screen #'%render-svg-object
 :export-spec #'%svg-object-export-spec)

(api:define-user-command (edit-image-page-at-point
                          :name "Edit a PDF image's page/DPI"
                          :command-table api:global-table) ()
  "改光标处 PDF 图片对象的页号/DPI；其他格式给提示。"
  (let ((object (image-object-at-point)))
    (cond
      ((null object)
       (eikonal.clim.esa.minibuffer:display-message "光标处没有图片。")
       nil)
      ((not (eq (image-object-format object) :pdf))
       (eikonal.clim.esa.minibuffer:display-message "光标处不是 PDF 图片。")
       nil)
      (t
       (let* ((before-page (image-object-page object))
              (before-dpi (image-object-dpi object))
              (page-text (eikonal.clim:accept
                          'string :prompt "PDF page"
                          :default (princ-to-string before-page)))
              (page (parse-integer page-text :junk-allowed t))
              (dpi-text (eikonal.clim:accept
                         'string :prompt "DPI (blank = keep)"
                         :default (princ-to-string before-dpi)))
              (dpi (and (plusp (length dpi-text))
                        (parse-integer dpi-text :junk-allowed t)))
              (document (api:current-buffer)))
         (unless (and page (plusp page))
           (eikonal.clim.esa.minibuffer:display-message "页号必须是正整数。")
           (return-from edit-image-page-at-point nil))
         (unless (and dpi (plusp dpi))
           (setf dpi before-dpi))
         (unless (and (= page before-page) (= dpi before-dpi))
           (setf (image-object-page object) page
                 (image-object-dpi object) dpi)
           (refresh-image-object object)
           (when document
             (api:note-document-object-edit
              document
              (lambda ()
                (setf (image-object-page object) before-page
                      (image-object-dpi object) before-dpi)
                (refresh-image-object object))
              (lambda ()
                (setf (image-object-page object) page
                      (image-object-dpi object) dpi)
                (refresh-image-object object))))
           (api:refresh-current-pane eikonal.clim:*application-frame*))
         object)))))

;;; `.eikon` 页面构造器登记（EF1 §3.6）。
(eval-when (:load-toplevel :execute)
  (eikonal.page:define-page-operator 'image
                                     :provider :eikonal.image
                                     :documentation "造一个图片对象。"))
