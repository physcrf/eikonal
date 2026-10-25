;;; 审计：Phase 2 —— annotation 协议与 `.eik` 作为 document 的规范序列化。
;;;
;;; 验证的承诺（documentation/document-model.md §6 Phase 2）：
;;;
;;;   * 纯文本是退化的 document：写出来只有文本 run 与 `:LINE`，读回来正文不变；
;;;   * `.eik` 从 document 层投影（节点 + 注解），不是 Cluffer 的行/装饰细节：
;;;     富文本样式与链接、公式、图片都在原位存活；
;;;   * 注解协议可写：DOCUMENT-ADD-ANNOTATION 落成 decoration、
;;;     DOCUMENT-CLEAR-ANNOTATIONS 清掉；非文档性注解（没有 :PRESENTATION）不进 .eik；
;;;   * 带有 :PRESENTATION 的注解在序列化时合回对象，并用**当前正文**重建
;;;     （在富文本中间打字后写的是改过的正文）；
;;;   * `buffer-modified-p` 仍靠「当前页面形式 vs 落盘那份」比较：存盘后为假、
;;;     改一下为真、撤销回来又为假；
;;;   * `.eik` 仍然**可运行**：真文件用 load-document 读回来是页面。
;;;
;;;   sbcl --non-interactive --load check-document-eik.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.rich-text" :silent t)
  (ql:quickload "eikonal.image" :silent t))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun pos (index &optional (offset 0))
  (eikonal.document:make-document-position index offset))

(defun make-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream (eikonal.text.editing:point buffer) stream))
    (eikonal.base:clear-undo-history buffer)
    buffer))

(defun page-of (buffer)
  (eikonal.base:document-of-buffer buffer))

(defun document-string (buffer)
  "把 BUFFER 写成 .eik 的那串文本（走真流，不开文件）。"
  (with-output-to-string (stream)
    (eikonal.base:write-document-to-stream buffer stream)))

(defun load-string (string)
  "把 STRING 当成一个 .eik 载入（读就是跑）。"
  (with-input-from-string (stream string)
    (eikonal.base:load-document-from-stream stream)))

(defun buffer-of-page (page)
  (let ((buffer (make-buffer "")))
    (eikonal.editor.base:insert-document buffer (eikonal.base:document-elements page))
    buffer))

(defun items-of (buffer line)
  (coerce (eikonal.cluffer:items
           (eikonal.cluffer:find-line buffer line))
          'list))

;;; ---------------------------------------------------------------------------
;;; 1. 纯文本是退化的 document
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer (format nil "abc~%def")))
       (text (document-string buffer))
       (page (load-string text))
       (elements (eikonal.base:document-elements page))
       (back (buffer-of-page page)))
  (check "纯文本的页面元素只有文本与 :LINE"
         (equal (page-of buffer) (list "abc" :line "def"))
         (format nil "~s" (page-of buffer)))
  (check "写出来的 .eik 是 EIKONAL.BASE:DOCUMENT 形式"
         (and (search "(eikonal.base:document" text)
              (search ":line" text)))
  (check "纯文本页面里没有对象，只有字符串与 :LINE"
         (every (lambda (element)
                  (or (stringp element) (eq element :line)))
                elements))
  (check "载入后再插进缓冲区，正文不变"
         (string= (eikonal.base:buffer-text back) (format nil "abc~%def")))
  (check "载入回来的页面形式与写出去之前一致"
         (equal (eikonal.base:document-form (page-of back))
                (eikonal.base:document-form (page-of buffer)))))

;;; ---------------------------------------------------------------------------
;;; 2. 富文本：字符 + 装饰 → 对象 → 字符 + 装饰
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer ""))
       (style (eikonal.clim:make-text-style :serif :bold 14)))
  (eikonal.rich-text:insert-rich-text buffer "styled" :ink :red
                                                :text-style style
                                                :link "https://example.invalid")
  ;; 缓冲区里是字符 + 装饰；页面形式里必须是对象。
  (let ((elements (page-of buffer)))
    (check "富文本在页面形式里是对象，不是字符"
           (and (= (length elements) 1)
                (typep (first elements) 'eikonal.rich-text:rich-text))))
  (let* ((text (document-string buffer))
         (page (load-string text))
         (elements (eikonal.base:document-elements page))
         (object (find-if (lambda (element)
                            (typep element 'eikonal.rich-text:rich-text))
                          elements))
         (attributes (and object
                          (eikonal.rich-text:rich-text-attributes object))))
    (check "写在 .eik 里的是构造函数加参数，不是 #<...>"
           (and (search "eikonal.rich-text:make-rich-text" text)
                (null (search "#<" text))))
    (check "富文本正文往返"
           (equal (and object (eikonal.rich-text:rich-text-text object)) "styled"))
    (check "富文本 :INK 往返"
           (equal (getf attributes :ink) :red))
    (check "富文本 :LINK 往返"
           (equal (getf attributes :link) "https://example.invalid"))
    (check "富文本 :TEXT-STYLE 往返（字族/字面/字号）"
           (let ((back (getf attributes :text-style)))
             (and back
                  (eq (eikonal.clim:text-style-family back)
                      (eikonal.clim:text-style-family style))
                  (eq (eikonal.clim:text-style-face back)
                      (eikonal.clim:text-style-face style))
                  (equal (eikonal.clim:text-style-size back)
                         (eikonal.clim:text-style-size style)))))
    (let* ((back (buffer-of-page page))
           (decoration (first (eikonal.base:buffer-decorations back)))
           (back-attributes (and decoration
                                 (eikonal.base:decoration-attributes decoration))))
      (check "插回缓冲区后正文相同"
             (string= (eikonal.base:buffer-text back) "styled"))
      (check "插回后装饰覆盖整段，属性也回来了"
             (and decoration
                  (= (eikonal.base:decoration-start-line decoration) 0)
                  (= (eikonal.base:decoration-start-column decoration) 0)
                  (= (eikonal.base:decoration-end-column decoration) 6)
                  (equal (getf back-attributes :ink) :red)
                  (equal (getf back-attributes :link)
                         "https://example.invalid")))
      (check "再序列化一次，页面形式不变"
             (equal (eikonal.base:document-form (page-of back))
                    (eikonal.base:document-form (page-of buffer)))))))

;;; ---------------------------------------------------------------------------
;;; 2a. 同一 text-run 里有多个页面元素：顺序与端点
;;; ---------------------------------------------------------------------------

;; 富文本在缓冲区里是「字符 + 装饰」；当同一行还有普通文本时，投影会给出多个
;; 页面元素。这里的顺序曾经被反转，存出去就是对象跑到普通文本前面。
(let ((buffer (make-buffer "abc")))
  (let ((object (eikonal.rich-text:make-rich-text "a" :ink :red)))
    (eikonal.document:document-add-annotation
     buffer
     (eikonal.document:make-annotation
      (pos 0 0) (pos 0 1)
      (list :presentation object :ink :red)))
    (let ((elements (eikonal.base:document-of-buffer buffer)))
      (check "同一 text-run 的普通文本与富文本顺序不反转"
             (and (= (length elements) 2)
                  (typep (first elements) 'eikonal.rich-text:rich-text)
                  (equal (eikonal.rich-text:rich-text-text (first elements)) "a")
                  (equal (second elements) "bc"))
             (format nil "~s" elements))
      (let* ((page (load-string (document-string buffer)))
             (back (buffer-of-page page)))
        (check "混合 run 的 .eik 往返正文不变"
               (string= (eikonal.base:buffer-text back) "abc")
               (eikonal.base:buffer-text back))))))

;; 富文本末尾再输入普通文本：端点留在外面，普通文本不能并进对象。
(let ((buffer (make-buffer "")))
  (eikonal.rich-text:insert-rich-text buffer "bold" :ink :red)
  (eikonal.editor.base::insert-node-at-point
   buffer (eikonal.document:make-text-run " tail"))
  (let ((elements (eikonal.base:document-of-buffer buffer)))
    (check "富文本之后输入普通文本：对象不吞掉后面的字"
           (and (= (length elements) 2)
                (typep (first elements) 'eikonal.rich-text:rich-text)
                (equal (eikonal.rich-text:rich-text-text (first elements)) "bold")
                (equal (second elements) " tail"))
           (format nil "~s" elements))))

;;; ---------------------------------------------------------------------------
;;; 2b. 内置链接对象：对象 → .eik → 对象
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer ""))
       (link (eikonal.document:make-link "label" "https://example.com"
                                         :title "title")))
  (eikonal.editor.base:insert-document buffer (list link))
  (let ((elements (page-of buffer)))
    (check "链接对象在页面形式里是 link-object"
           (and (= (length elements) 1)
                (typep (first elements) 'eikonal.document:link-object))))
  (let* ((text (document-string buffer))
         (page (load-string text))
         (loaded (find-if (lambda (element)
                            (typep element 'eikonal.document:link-object))
                          (eikonal.base:document-elements page)))
         (back (buffer-of-page page)))
    (check "链接写成 make-link 构造形式"
           (search "eikonal.document:make-link" text)
           text)
    (check "链接 label/url/title 往返"
           (and loaded
                (string= (eikonal.document:link-object-label loaded) "label")
                (string= (eikonal.document:link-object-url loaded)
                         "https://example.com")
                (string= (eikonal.document:link-object-title loaded) "title")))
    (let ((items (items-of back 0)))
      (check "链接对象插回缓冲区后仍是对象"
             (and (= (length items) 1)
                  (typep (first items) 'eikonal.document:link-object))))))

;;; ---------------------------------------------------------------------------
;;; 3. 公式与图片：位置与对象本身
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer ""))
       (formula (eikonal.math:make-math-formula '(= x 1))))
  (eikonal.editor.base:insert-document buffer (list "left " formula " right"))
  (let* ((text (document-string buffer))
         (page (load-string text))
         (elements (eikonal.base:document-elements page))
         (back (buffer-of-page page)))
    (check "公式在元素序列里占一个位置"
           (let ((position (position-if (lambda (element)
                                          (typep element 'eikonal.math:formula))
                                        elements)))
             (= position 1))
           (format nil "~s" (mapcar #'type-of elements)))
    (check "公式的位置在 .eik 里保留（前后文本都在）"
           (and (string= (first elements) "left ")
                (string= (third elements) " right")))
    (check "公式往返后仍是公式对象"
           (not (null (find-if (lambda (element)
                                 (typep element 'eikonal.math:formula))
                               (eikonal.base:document-elements page)))))
    (check "插回缓冲区后公式在原来的 item 列"
           (let ((items (items-of back 0)))
             (and (= (length items) 12)
                  (typep (nth 5 items) 'eikonal.math:formula))))
    (check "公式不算字符：插回来的正文是前后两段文本"
           (string= (eikonal.document:document-plain-text back) "left  right"))))

(let* ((buffer (make-buffer ""))
       (image (eikonal.image:make-image "missing.png" :alt "alt text")))
  (eikonal.editor.base:insert-document buffer (list "see " image " end"))
  (let* ((page (load-string (document-string buffer)))
         (elements (eikonal.base:document-elements page))
         (back (buffer-of-page page))
         (back-image (find-if (lambda (element)
                                (typep element 'eikonal.image:image-object))
                              elements)))
    (check "图片往返后仍是 image-object"
           (typep back-image 'eikonal.image:image-object))
    (check "图片的相对来源与 alt 都保留"
           (and (string= (eikonal.image:image-object-source back-image) "missing.png")
                (string= (eikonal.image:image-object-alt back-image) "alt text")))
    (check "插回缓冲区后图片在原来的 item 列"
           (typep (nth 4 (items-of back 0)) 'eikonal.image:image-object))))

;;; ---------------------------------------------------------------------------
;;; 4. 注解协议：可写、可清，但只有文档性注解进 .eik
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abcdef")))
  (eikonal.document:document-add-annotation
   buffer
   (eikonal.document:make-annotation (pos 0 1) (pos 0 4) '(:ink :blue)))
  (let ((annotations (eikonal.document:document-annotations buffer)))
    (check "注解协议写的注解能读回来"
           (and (= (length annotations) 1)
                (eikonal.document:position=
                 (eikonal.document:annotation-start (first annotations))
                 (pos 0 1))
                (eikonal.document:position=
                 (eikonal.document:annotation-end (first annotations))
                 (pos 0 4))))
    (check "注解协议写的注解落成了 decoration"
           (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
             (and (= (eikonal.base:decoration-start-column decoration) 1)
                  (= (eikonal.base:decoration-end-column decoration) 4)
                  (equal (eikonal.base:decoration-attributes decoration)
                         '(:ink :blue))))))
  (check "没有 :PRESENTATION 的注解是视图状态，不进 .eik"
         (equal (eikonal.base:document-of-buffer buffer) '("abcdef")))
  (eikonal.document:document-clear-annotations buffer)
  (check "清掉注解后 decorations 也空了"
         (and (null (eikonal.document:document-annotations buffer))
              (null (eikonal.base:buffer-decorations buffer)))))

;;; 带 :PRESENTATION 的注解（不经过 INSERT-RICH-TEXT，直接走注解协议）也会被
;;; 序列化层合回对象：这是「.eik 从 document 层投影」的直接证据。
(let ((buffer (make-buffer "bold")))
  (let ((object (eikonal.rich-text:make-rich-text "bold" :ink :red)))
    (eikonal.document:document-add-annotation
     buffer
     (eikonal.document:make-annotation
      (pos 0 0) (pos 1 0)
      (list :presentation object :ink :red)))
    (let ((elements (eikonal.base:document-of-buffer buffer)))
      (check "带 :PRESENTATION 的注解在页面形式里合回对象"
             (and (= (length elements) 1)
                  (typep (first elements) 'eikonal.rich-text:rich-text)
                  (equal (eikonal.rich-text:rich-text-text (first elements))
                         "bold"))))))

;;; ---------------------------------------------------------------------------
;;; 5. 序列化用的是当前正文，不是装饰/对象里那份旧文本
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "")))
  (eikonal.rich-text:insert-rich-text buffer "abcdef" :ink :red)
  (let ((point (eikonal.text.editing:point buffer)))
    (eikonal.text.editing:move-cursor-to-line point 0 3)
    (eikonal.text.editing:insert-item point #\X)
    (eikonal.base:adjust-decorations-for-insertion buffer 0 3 1))
  (let ((elements (eikonal.base:document-of-buffer buffer)))
    (check "在富文本中间打字后，.eik 写的是当前正文"
           (and (= (length elements) 1)
                (typep (first elements) 'eikonal.rich-text:rich-text)
                (equal (eikonal.rich-text:rich-text-text (first elements))
                       "abcXdef")))))

;;; ---------------------------------------------------------------------------
;;; 6. buffer-modified-p：和落盘那份页面形式比较
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "")))
  (eikonal.rich-text:insert-rich-text buffer "styled" :ink :red)
  (eikonal.base:note-buffer-saved buffer)
  (check "存盘之后不算改动"
         (not (eikonal.base:buffer-modified-p buffer)))
  (eikonal.base:with-undo-group
    (eikonal.text.editing:move-cursor-to-line
     (eikonal.text.editing:point buffer) 0 6)
    (eikonal.text.editing:insert-item (eikonal.text.editing:point buffer) #\!))
  (check "改一下就算改动"
         (eikonal.base:buffer-modified-p buffer))
  (check "撤销回到落盘那份，又变回没改"
         (and (eikonal.base:undo-once buffer)
              (not (eikonal.base:buffer-modified-p buffer)))))

;;; ---------------------------------------------------------------------------
;;; 7. 真文件：写完 load-document 读回来仍是页面
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer (format nil "第一行~%第二行")))
       (path (merge-pathnames "eikonal-phase2-audit.eik"
                              (uiop:temporary-directory))))
  (unwind-protect
       (progn
         (with-open-file (stream path :direction :output :if-exists :supersede
                                      :if-does-not-exist :create
                                      :external-format :utf-8)
           (eikonal.base:write-document-to-stream buffer stream))
         (let ((page (eikonal.base:load-document path)))
           (check "真文件 load-document 读回来是页面"
                  (typep page 'eikonal.base:document))
           (check "真文件往返正文不变"
                  (string= (eikonal.base:buffer-text (buffer-of-page page))
                           (format nil "第一行~%第二行")))))
    (ignore-errors (delete-file path))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(report-audit :label "Phase 2 检查")
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-EIK-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-EIK-FAILED~%") (uiop:quit 1)))
