;;;; CLIM 度量后端：引擎只拿 measure-run 的结果，不依赖 CLIM。
;;;
;;;; 逐字符宽度按 (text-style, char) 记忆；整段宽度 = 各字符 advance 之和，与旧
;;;; TEXT-RENDER-METRICS 的整段 stream-string-width 可能有 1–2px 差异，T5a 先保留
;;;; 逐字一致，T5b/T6 再按 raster 对照决定是否整段量。
(cl:in-package #:eikonal.editor.base)

(defvar *clim-run-cache* (make-hash-table :test #'equal :synchronized t)
  "整段 measure-run 缓存：key 是 (text-style . string)。

:Synchronized——多个文档窗口的 display 线程会同时读写它（SBCL 的
Unsafe concurrent operations 检查在 check-document-window 上抓到过）。")

(defvar *clim-run-cache-limit* 8192
  "整段缓存的上限；超过就整表丢掉。键是任意正文串，不设上限的话长会话/长文档会一直涨。")

(defvar *clim-char-width-cache* (make-hash-table :test #'equal :synchronized t)
  "跨 metrics 实例的字符宽度缓存；key 是 (text-style . char)。

:Synchronized——这是真正被两个 frame 的 display 线程同时命中的那张表；
check-document-window 的 Unsafe concurrent operations（COUNT 43）就是它。")

(defvar *clim-char-width-cache-limit* 65536
  "字符宽度缓存上限；中文/emoji 多、样式多时会累积，超过就整表丢掉重算。")

(defclass clim-metrics ()
  ((stream :initarg :stream :reader clim-metrics-stream)
   (cache :initform (make-hash-table :test #'equal)
          :reader clim-metrics-cache)))

(defvar *clim-metrics-by-stream*
  (make-hash-table :test #'eq :weakness :key :synchronized t)
  "同一个 stream 复用 metrics 实例，让 TYPESET-DOCUMENT 的 layout 缓存在
连续排版/绘制调用间命中。")

(declaim (special *document-surface-style-stream*
                  *document-surface-style-base-context*))

(defmethod eikonal.typesetting:with-metrics-environment ((metrics clim-metrics)
                                                         thunk)
  "惰性盒恢复在绘制/查询之外发生时，重新绑定样式流和基准上下文。"
  (let ((*document-surface-style-stream* (clim-metrics-stream metrics))
        (*document-surface-style-base-context* nil))
    (funcall thunk)))

(defun make-clim-metrics (stream)
  (or (gethash stream *clim-metrics-by-stream*)
      (setf (gethash stream *clim-metrics-by-stream*)
            (make-instance 'clim-metrics :stream stream))))

(defun %clim-metrics-style (metrics style)
  (or style (eikonal.clim:medium-text-style (clim-metrics-stream metrics))))

(defun %clim-char-width (metrics style character)
  (let* ((style (%clim-metrics-style metrics style))
         (key (cons style character))
         (cache (clim-metrics-cache metrics)))
    (or (gethash key *clim-char-width-cache*)
        (gethash key cache)
        (let ((width
                (eikonal.clim:with-drawing-options
                    ((clim-metrics-stream metrics) :text-style style)
                  (eikonal.clim:stream-string-width (clim-metrics-stream metrics)
                                             (string character)))))
          (when (>= (hash-table-count *clim-char-width-cache*)
                    *clim-char-width-cache-limit*)
            (clrhash *clim-char-width-cache*))
          (setf (gethash key *clim-char-width-cache*) width
                (gethash key cache) width)
          width))))

(defmethod eikonal.typesetting:measure-run
    ((metrics clim-metrics) style string)
  (let* ((style (%clim-metrics-style metrics style))
         (key (cons style string))
         (cached (gethash key *clim-run-cache*)))
    (if cached
        (apply #'values cached)
        (let ((advances (make-array (length string))))
          (loop for character across string
                for index from 0
                do (setf (aref advances index)
                         (%clim-char-width metrics style character)))
          (let ((result
                  (list (loop for advance across advances sum advance)
                        (eikonal.clim:text-style-ascent
                         style (clim-metrics-stream metrics))
                        (eikonal.clim:text-style-descent
                         style (clim-metrics-stream metrics))
                        advances)))
            (when (>= (hash-table-count *clim-run-cache*)
                      *clim-run-cache-limit*)
              (clrhash *clim-run-cache*))
            (setf (gethash key *clim-run-cache*) result)
            (apply #'values result))))))

(defmethod eikonal.typesetting:style-ascent ((metrics clim-metrics) style)
  (eikonal.clim:text-style-ascent
   (%clim-metrics-style metrics style) (clim-metrics-stream metrics)))

(defmethod eikonal.typesetting:style-descent ((metrics clim-metrics) style)
  (eikonal.clim:text-style-descent
   (%clim-metrics-style metrics style) (clim-metrics-stream metrics)))

(defmethod eikonal.typesetting:style-height ((metrics clim-metrics) style)
  (+ (eikonal.typesetting:style-ascent metrics style)
     (eikonal.typesetting:style-descent metrics style)))
