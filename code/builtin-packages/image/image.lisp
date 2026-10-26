;;; 图片对象：文档里的第四类对象（文本、富文本、公式之外）。
;;;
;;; 它只记**来源**（路径或后来可扩展的 bytes），位图在第一次度量/绘制时才解码并缓存。
;;; 这样打开一个 .eik 不要求本机装了 bitmap reader，也不要求图片文件就在手边：读回来是
;;; 一个 image-object，画的时候解不出来就画一个占位框，另存时仍写回原来的来源。
;;;
;;; 位图解码交给 CLIM 的 MAKE-PATTERN-FROM-BITMAP-FILE；它需要的 bitmap reader 由
;;; EIKONAL.CLIM.BITMAPS（opticl / XPM）提供，不在核心默认构建里。没有 reader 时
;;; 这里不崩，只是没有像素。
(cl:in-package #:eikonal.image)

(defclass image-object (api:image-object)
  ((source :initarg :source :reader image-object-source
           :documentation "路径名/字符串，或 (unsigned-byte 8) 向量（嵌入字节）。")
   (format :initarg :format :initform :png :reader image-object-format
           :documentation "字节来源的解码格式；路径来源由扩展名决定。")
   (alt :initarg :alt :initform nil :accessor image-object-alt
        :documentation "缺图/无障碍替代文本；写进 .eik 时保留。")
   ;; 创建时按当时的 *DEFAULT-PATHNAME-DEFAULTS* 解一次并记住：载入 .eik 时它指向
   ;; 文档目录，之后绘制/度量不再受进程 cwd 影响。SOURCE 本身保持原样，写回 .eik 的
   ;; 仍是相对路径。
   (%resolved :initform nil :accessor %resolved)
   (%pattern :initform nil :accessor %pattern)
   ;; Last candidate that existed; avoids re-statting every candidate on refresh.
   (%candidate-path :initform nil :accessor %candidate-path)
   (%pattern-tried-p :initform nil :accessor %pattern-tried-p))
  (:documentation "一个图片，作为 cluffer 的一个 item 存在；见文件头。"))

(defun make-image (source &key alt format)
  "SOURCE 指向的图片，作为文档对象。

SOURCE 是字符串/路径名（按路径延迟解码），或一个 `(unsigned-byte 8)` 向量
（嵌入字节，按 FORMAT 解码，默认 :PNG）。"
  (make-instance 'image-object :source source :alt alt
                 :format (or format :png)))

(defun make-image-from-bytes (bytes &key (format :png) alt)
  "嵌入 BYTES（octet 向量）的图片对象；.eik 会把它写成 `#(...)`。"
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
          ((image-object-candidates-p object)
           (mapcar (lambda (candidate)
                     (merge-pathnames (pathname candidate)
                                      *default-pathname-defaults*))
                   (image-object-source object)))
          (t
           (merge-pathnames (pathname (image-object-source object))
                            *default-pathname-defaults*)))))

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

(defun %first-existing-candidate (paths)
  "The first path in PATHS that exists, or NIL."
  (find-if #'probe-file paths))

(defvar *image-candidate-cache* (make-hash-table :test #'equal)
  "候选路径列表（namestring 列表）→ 第一个存在的路径；跨对象共享。")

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

(defun image-object-pattern (object)
  "OBJECT 解码后的 CLIM pattern；解码不了（缺 reader/缺文件）给 NIL 并记住失败。"
  (unless (%pattern-tried-p object)
    (setf (%pattern-tried-p object) t)
    (handler-case
        (setf (%pattern object)
              (if (image-object-bytes-p object)
                  (%pattern-from-bytes (image-object-source object)
                                       (image-object-format object))
                  (let ((path (if (image-object-candidates-p object)
                                  (image-object-candidate-path object)
                                  (%resolved-source object))))
                    (and path
                         (eikonal.clim:make-pattern-from-bitmap-file path)))))
      (error () nil)))
  (%pattern object))

(defun %pattern-from-bytes (bytes format)
  "Decode BYTES by writing them to a short-lived file for CLIM's reader.

The bitmap API takes a path, not a byte vector; the temporary file lives only for
the call, so the pattern must already hold the decoded pixels (it does).
"
  (let* ((extension (ecase format
                      (:png "png")
                      ((:jpeg :jpg) "jpg")
                      (:xpm "xpm")))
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
      (ignore-errors (delete-file temporary)))))

(defun refresh-image-object (object)
  "Drop OBJECT's decoded pattern and failure cache so the next draw retries.

Useful after the file appears, changes, or a bitmap reader is loaded.
"
  (setf (%pattern object) nil
        (%pattern-tried-p object) nil
        (%candidate-path object) nil)
  (when (image-object-candidates-p object)
    (remhash (%image-candidate-key object) *image-candidate-cache*))
  object)

(defconstant +placeholder-width+ 160)
(defconstant +placeholder-height+ 100)

;;; ---------------------------------------------------------------------------
;;; 行内对象协议
;;; ---------------------------------------------------------------------------

(defmethod api:inline-object-p ((object image-object))
  (declare (ignore object))
  t)

(defmethod api:inline-object-metrics ((object image-object) stream)
  (declare (ignore stream))
  (let ((pattern (image-object-pattern object)))
    (if pattern
        (values (eikonal.clim:pattern-width pattern)
                (eikonal.clim:pattern-height pattern)
                0)
        (values +placeholder-width+ +placeholder-height+ 0))))

(defmethod api:draw-inline-object ((object image-object) stream x y ascent)
  (let ((pattern (image-object-pattern object)))
    (if pattern
        (eikonal.clim:draw-pattern* stream pattern x (- y ascent))
        (progn
          (eikonal.clim:draw-rectangle* stream x (- y ascent)
                                        (+ x +placeholder-width+)
                                        (+ (- y ascent) +placeholder-height+)
                                        :filled nil)
          (eikonal.clim:draw-text* stream
                                   (or (image-object-alt object) "image unavailable")
                                   (+ x 8) (+ (- y ascent) 16))))))

;;; presentation 类型与类同名会撞，所以叫 image-object-type（与 rich-text-run 同理）。
(eval-when (:compile-toplevel :load-toplevel :execute)
  (eikonal.clim:define-presentation-type image-object-type ()
    :inherit-from t))

(defmethod api:inline-object-presentation-type ((object image-object))
  (declare (ignore object))
  'image-object-type)

;;; ---------------------------------------------------------------------------
;;; 进缓冲区 / 进 .eik
;;; ---------------------------------------------------------------------------

(defmethod api:insert-document-object (buffer cursor (object image-object))
  "A picture is one item: the editing commands move over it as a unit."
  (api:insert-nodes-at-cursor
   buffer cursor (list (api:make-inline-object object)))
  :object)

(defmethod make-load-form ((object image-object) &optional environment)
  (declare (ignore environment))
  `(make-image ,(api:document-value-form (image-object-source object))
               :format ,(api:document-value-form (image-object-format object))
               ,@(when (image-object-alt object)
                   (list :alt (api:document-value-form (image-object-alt object))))))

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
        (eikonal.esclados.minibuffer:display-message "光标处没有图片。")
        (let ((alt (eikonal.clim:accept 'string :prompt "Alt text"
                                        :default (or (image-object-alt object) ""))))
          (setf (image-object-alt object) alt)
          (api:refresh-current-pane eikonal.clim:*application-frame*)
          alt))))

(api:define-internal-command (com-edit-image-alt
                                :name "Edit an image's alt text"
                                :command-table api:global-table)
    ((object 'image-object-type :prompt "image"))
  "改一张图片的无障碍/缺图替代文本；对象身份不变，文档形式因此变脏。"
  (let ((alt (eikonal.clim:accept 'string
                                  :prompt "Alt text"
                                  :default (or (image-object-alt object) ""))))
    (setf (image-object-alt object) alt)
    (api:refresh-current-pane eikonal.clim:*application-frame*)
    alt))

(api:define-internal-command (com-reload-image
                                :name "Reload an image"
                                :command-table api:global-table)
    ((object 'image-object-type :prompt "image"))
  "清掉图片的 pattern/失败缓存，下一次绘制重新解码。"
  (refresh-image-object object)
  (api:refresh-current-pane eikonal.clim:*application-frame*)
  object)

(eikonal.esclados.command-table-manipulation:set-key
 'edit-image-alt-at-point 'api:global-table '((#\c :control) (#\i :control)))
(eikonal.esclados.command-table-manipulation:set-key
 'reload-image 'api:global-table '((#\c :control) (#\d :control)))

(api:define-runtime-package "image"
    :version "0.1.0"
    :api-version 3
    :description "图片对象：文档里的 image-object，按路径延迟解码"
    :systems ("eikonal.image"))

;;; Markdown 图片：只有真实存在的本地路径才换成 image-object；远程 URL 仍显示 alt。
(defun markdown-image-object (url alt)
  (handler-case
      (when (and (stringp url) (probe-file url))
        (make-image url :alt alt))
    (error () nil)))

(let ((package (find-package "EIKONAL.CHAT")))
  (when package
    (let ((symbol (find-symbol "*MARKDOWN-IMAGE-RESOLVER*" package)))
      (when symbol
        (setf (symbol-value symbol) #'markdown-image-object)))))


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
