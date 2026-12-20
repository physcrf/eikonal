;;; eikonal.image 子系统测试（MG1 起随 eikonal.eikon 分发）：
;;; 不依赖 bitmap reader（缺图时也应能存/读/度量）。
;;;
;;;   make test
;;;   sbcl --non-interactive --load tests/check-image.lisp
;;;
;;; 这里显式登记本仓库的 eikonal.image.asd 再加载：bootstrap 会把整个工作区注册给
;;; ASDF，显式 load-asd 保证拿到的是 eikonal.eikon 里的这份定义。
(cl:in-package #:cl-user)

;; --no-userinit 下 SBCL 不会自动加载 ASDF/UIOP；bootstrap 与下面的路径计算都要用。
(require :asdf)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))
(defparameter *bootstrap*
  (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))

(unless (probe-file *bootstrap*)
  (format *error-output*
          "~&找不到 eikonal 的 dev/bootstrap.lisp：~a~%~
           请把 eikonal.eikon 与 eikonal checkout 放在同一级。~%"
          *bootstrap*)
  (uiop:quit 2))
(load *bootstrap*)

;; bootstrap 默认把编译产物写进 ../eikonal/_eikonal-fasl/；本仓库独立构建，
;; 改落到自己的 _eikonal-fasl/，既符合“只写本仓库”的约束，也验证不依赖旧目录。
(let ((fasl (merge-pathnames "_eikonal-fasl/" *root*)))
  (ensure-directories-exist fasl)
  (setf asdf:*user-cache* (merge-pathnames "user-cache/" fasl))
  (asdf:initialize-output-translations
   `(:output-translations
     (,(merge-pathnames "**/*.*" *workspace*) ,(merge-pathnames "**/*.*" fasl))
     :inherit-configuration)))

;; 先显式登记新仓库的 .asd，再 load-system；不要用
;; eikonal.package:load-package —— 这里测的是普通 ASDF 系统。
(asdf:load-asd (merge-pathnames "eikonal.image.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (asdf:load-system "eikonal.image"))

(load (merge-pathnames "test-support.lisp"
                            (uiop:pathname-directory-pathname *load-truename*)))

(defun buffer-elements (buffer)
  "BUFFER 的页面元素：字符串、`:line` 与对象，按节点顺序（与 INSERT-DOCUMENT 同一套）。"
  (loop for index below (eikonal.document:document-node-count buffer)
        for node = (eikonal.document:document-node-at buffer index)
        for kind = (eikonal.document:node-kind node)
        collect (case kind
                  (:text (eikonal.document:node-text node))
                  (:line-break :line)
                  (:inline-object (eikonal.document:node-object node))
                  (t (eikonal.document:node-plain-text node)))))

(check "系统定义来自本仓库的 eikonal.image.asd"
       (let ((source (asdf:system-source-file "eikonal.image")))
         (and source
              (search (namestring (truename *root*))
                      (namestring (truename source))))))

;;; UD3.1b：eikonal.image 不再是可安装包，随 core 的 eikonal.eikon 系统分发。
(check "eikonal.eikon 没有安装清单"
       (null (probe-file (merge-pathnames "eikonal-package.sexp" *root*))))


(let* ((buffer (eikonal.base:make-empty-text-buffer))
       (image (eikonal.image:make-image "missing.png" :alt "alt text")))
  (eikonal.editor.api:insert-document buffer (list "see " image))
  (check "图片是缓冲区里的单个对象元素"
         (not (null (find-if (lambda (item)
                               (typep item 'eikonal.image:image-object))
                             (buffer-elements buffer)))))
  (multiple-value-bind (width height)
      (eikonal.editor.api:inline-object-metrics image nil)
    (check "缺图时给占位尺寸"
           (and (= 160 width) (= 100 height))
           (format nil "~dx~d" width height)))
  (let* ((text (with-output-to-string (stream)
                 (eikonal.editor.api:write-document-to-stream buffer stream)))
         (back (with-input-from-string (stream text)
                 (eikonal.editor.api:load-document-from-stream stream)))
         (element (find-if (lambda (item)
                             (typep item 'eikonal.image:image-object))
                           (eikonal.editor.api:document-elements back))))
    (check "写进 .eikon 再读回仍是 image-object" (not (null element)))
    (check "相对来源原样保留"
           (and element
                (string= "missing.png"
                         (eikonal.image:image-object-source element))))
    (check "alt 保留"
           (and element
                (string= "alt text" (eikonal.image:image-object-alt element))))
    ;; 旧审计用核心内部的 APPLY-EDITOR-TEXT-EDIT 验证对象缓冲区里的纯文本编辑。
    ;; 独立包不再引用核心内部符号，改走公共 API：在行尾追加纯字符段，图片对象
    ;; 仍是单个 item。
    (check "对象缓冲区里可以追加纯字符段"
           (let* ((object (eikonal.image:make-image "x.png" :alt "a"))
                  (buffer (eikonal.base:make-empty-text-buffer)))
             (eikonal.editor.api:insert-document buffer (list "see " object))
             (let ((cursor (eikonal.text.editing:point buffer)))
               (eikonal.text.editing:move-cursor-to-line cursor 0 :end)
               (eikonal.editor.api:insert-characters buffer cursor " tail")
               (let ((elements (buffer-elements buffer)))
                 (and (search " tail" (eikonal.editor.api:buffer-text buffer))
                      (= 1 (count-if (lambda (item)
                                       (typep item 'eikonal.image:image-object))
                                     elements)))))))
    (check "改 alt 只改对象字段，文档形式跟着变"
           (let ((object (eikonal.image:make-image "x.png" :alt "old")))
             (let ((before (eikonal.editor.api:document-form (list object))))
               (setf (eikonal.image:image-object-alt object) "new")
               (let ((after (eikonal.editor.api:document-form (list object))))
                 (and (not (equal before after))
                      (search "new" (princ-to-string after)))))))
    (check "候选路径解析缓存"
           (let ((path #p"/tmp/eikonal-audit-candidate.png"))
             (with-open-file (out path :direction :output :if-exists :supersede
                                       :element-type '(unsigned-byte 8))
               (write-sequence #(1 2 3) out))
             (let ((object (eikonal.image:make-image
                            (list "missing.png" "/tmp/eikonal-audit-candidate.png"))))
               (prog1 (string= "/tmp/eikonal-audit-candidate.png"
                               (namestring (eikonal.image:image-object-candidate-path object)))
                 (eikonal.image:refresh-image-object object)
                 (delete-file path)))))
    (check "候选路径跨对象共享"
           (let ((path #p"/tmp/eikonal-audit-shared.png"))
             (with-open-file (out path :direction :output :if-exists :supersede
                                       :element-type '(unsigned-byte 8))
               (write-sequence #(1 2 3) out))
             (let ((a (eikonal.image:make-image
                       (list "missing.png" "/tmp/eikonal-audit-shared.png")))
                   (b (eikonal.image:make-image
                       (list "missing.png" "/tmp/eikonal-audit-shared.png"))))
               (prog1 (equal (namestring (eikonal.image:image-object-candidate-path a))
                             (namestring (eikonal.image:image-object-candidate-path b)))
                 (delete-file path)))))
    (check "候选路径列表 round-trip"
           (let* ((object (eikonal.image:make-image
                           '("missing-a.png" "missing-b.png") :alt "x"))
                  (buffer (eikonal.base:make-empty-text-buffer)))
             (eikonal.editor.api:insert-document buffer (list object))
             (let* ((text (with-output-to-string (stream)
                            (eikonal.editor.api:write-document-to-stream buffer stream)))
                    (back (with-input-from-string (stream text)
                            (eikonal.editor.api:load-document-from-stream stream)))
                    (element (find-if (lambda (item)
                                        (typep item 'eikonal.image:image-object))
                                      (eikonal.editor.api:document-elements back))))
               (and element
                    (equal '("missing-a.png" "missing-b.png")
                           (eikonal.image:image-object-source element))))))
    (check "光标在图片前也能被找到"
           (let* ((object (eikonal.image:make-image "x.png" :alt "a"))
                  (buffer (eikonal.base:make-empty-text-buffer)))
             (eikonal.editor.api:insert-document buffer (list "x " object))
             (eikonal.text.editing:move-cursor-to-line
              (eikonal.text.editing:point buffer) 0 2)
             (eq object (eikonal.image:image-object-at-point buffer))))
    (check "光标处图片能被找到"
           (let* ((object (eikonal.image:make-image "x.png" :alt "a"))
                  (buffer (eikonal.base:make-empty-text-buffer)))
             (eikonal.editor.api:insert-document buffer (list "see " object))
             (eq object (eikonal.image:image-object-at-point buffer))))
    (check "刷新图片清掉解码失败缓存"
           (let ((object (eikonal.image:make-image "missing.png")))
             (eikonal.editor.api:inline-object-metrics object nil)
             (and (eikonal.image::%pattern-tried-p object)
                  (progn (eikonal.image:refresh-image-object object)
                         (not (eikonal.image::%pattern-tried-p object))))))
    (check "嵌入字节来源 round-trip"
           (let* ((bytes (vector 1 2 3 4))
                  (object (eikonal.image:make-image-from-bytes bytes :format :png))
                  (source (eikonal.base:make-empty-text-buffer)))
             (eikonal.editor.api:insert-document source (list object))
             (let* ((text (with-output-to-string (stream)
                            (eikonal.editor.api:write-document-to-stream source stream)))
                    (back (with-input-from-string (stream text)
                            (eikonal.editor.api:load-document-from-stream stream)))
                    (element (find-if (lambda (item)
                                        (typep item 'eikonal.image:image-object))
                                      (eikonal.editor.api:document-elements back))))
               (and element
                    (eikonal.image:image-object-bytes-p element)
                    (equalp bytes (eikonal.image:image-object-source element))
                    (eq :png (eikonal.image:image-object-format element))))))
    ;; 旧审计这里引用了上一段 LET* 里才绑定的 ELEMENT，实际会报未绑定变量；
    ;; 独立包测试改成直接对路径对象检查创建时解析出的绝对路径。
    (check "创建时把相对路径解析成绝对路径"
           (let ((object (eikonal.image:make-image "relative.png")))
             (uiop:absolute-pathname-p
              (eikonal.image::%resolved-source object))))))

;;; P0：格式分派、文件头 sniff、失败原因。

(check "扩展名映射到解码格式"
       (and (eq :png (eikonal.image::pathname-image-format #p"a.png"))
            (eq :jpeg (eikonal.image::pathname-image-format #p"a.JPG"))
            (eq :pnm (eikonal.image::pathname-image-format #p"a.pnm"))
            (null (eikonal.image::pathname-image-format #p"a.unknown"))))

(let ((dir (uiop:temporary-directory)))
  (flet ((write-bytes (name bytes)
           (let ((path (merge-pathnames name dir)))
             (with-open-file (out path :direction :output :if-exists :supersede
                                       :element-type '(unsigned-byte 8))
               (write-sequence bytes out))
             path)))
    (let ((png (write-bytes "eikonal-sniff.png"
                            (coerce #(137 80 78 71 13 10 26 10)
                                    '(vector (unsigned-byte 8)))))
          (gif (write-bytes "eikonal-sniff.gif"
                            (map 'vector #'char-code "GIF89a")))
          (bmp (write-bytes "eikonal-sniff.bmp"
                            (map 'vector #'char-code "BM0000")))
          (unknown (write-bytes "eikonal-sniff.bin"
                                (map 'vector #'char-code "hello"))))
      (unwind-protect
           (progn
             (check "文件头 sniff PNG"
                    (eq :png (eikonal.image::sniff-image-format png)))
             (check "文件头 sniff GIF"
                    (eq :gif (eikonal.image::sniff-image-format gif)))
             (check "文件头 sniff BMP"
                    (eq :bmp (eikonal.image::sniff-image-format bmp)))
             (check "认不出的文件头给 NIL"
                    (null (eikonal.image::sniff-image-format unknown))))
        (dolist (path (list png gif bmp unknown))
          ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
          (ignore-errors (delete-file path)))))))

(let* ((dir (uiop:temporary-directory))
       (png-bytes (coerce #(137 80 78 71 13 10 26 10
                            0 0 0 13 73 72 68 82
                            0 1 134 160 0 1 134 160)
                          '(vector (unsigned-byte 8))))
       (path (merge-pathnames "eikonal-huge.png" dir)))
  (with-open-file (out path :direction :output :if-exists :supersede
                            :element-type '(unsigned-byte 8))
    (write-sequence png-bytes out))
  (unwind-protect
       (progn
         (check "PNG 头读出尺寸"
                (multiple-value-bind (width height)
                    (eikonal.image:image-dimensions-from-header path)
                  (and (= width 100000) (= height 100000)))
                (multiple-value-list
                 (eikonal.image:image-dimensions-from-header path)))
         (let ((object (eikonal.image:make-image path)))
           (check "超大图直接占位并写原因"
                  (and (null (eikonal.image:image-object-pattern object))
                       (search "图片太大"
                               (or (eikonal.image:image-object-failure-reason object)
                                   "")))
                  (eikonal.image:image-object-failure-reason object)))
         (let ((eikonal.image:+max-image-file-bytes+ 1))
           (let ((object (eikonal.image:make-image path)))
             (check "超大小文件按大小上限占位"
                    (and (null (eikonal.image:image-object-pattern object))
                         (search "文件太大"
                                 (or (eikonal.image:image-object-failure-reason object)
                                     "")))))))
    ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
    (ignore-errors (delete-file path))))

(check "缺图解码失败带原因"
       (let ((object (eikonal.image:make-image "/definitely/not/here.png")))
         (and (null (eikonal.image:image-object-pattern object))
              (search "文件不存在"
                      (or (eikonal.image:image-object-failure-reason object) "")))))

;;; P2：显示尺寸（width / max-width）。

(check "没有 width/max-width 时用原图尺寸"
       (multiple-value-bind (width height)
           (eikonal.image::image-display-size-for 400 300 nil nil)
         (and (= width 400) (= height 300))))
(check "width 按比例缩放"
       (multiple-value-bind (width height)
           (eikonal.image::image-display-size-for 400 300 200 nil)
         (and (= width 200) (= height 150))))
(check "max-width 只在超宽时缩"
       (and (multiple-value-bind (width height)
                (eikonal.image::image-display-size-for 400 300 nil 200)
              (and (= width 200) (= height 150)))
            (multiple-value-bind (width height)
                (eikonal.image::image-display-size-for 100 50 nil 200)
              (and (= width 100) (= height 50)))))
(let ((object (eikonal.image:make-image "relative.png"
                                        :width 120 :max-width 300)))
  (check "width/max-width 存在对象上"
         (and (= 120 (eikonal.image:image-object-width object))
              (= 300 (eikonal.image:image-object-max-width object)))))

;;; P3：SVG 固有尺寸与 rsvg-convert 栅格化。

(let* ((dir (uiop:temporary-directory)))
  (flet ((write-svg (name content)
           (let ((path (merge-pathnames name dir)))
             (with-open-file (out path :direction :output :if-exists :supersede
                                       :external-format :utf-8)
               (write-string content out))
             path)))
    (let ((px (write-svg "eikonal-1.svg"
                         "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" height=\"50\"></svg>"))
          (mm (write-svg "eikonal-2.svg"
                         "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"10mm\" height=\"5mm\"></svg>"))
          (vb (write-svg "eikonal-3.svg"
                         "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 200 100\"></svg>"))
          (mix (write-svg "eikonal-4.svg"
                          "<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"100\" viewBox=\"0 0 200 100\"></svg>")))
      (unwind-protect
           (progn
             (check "SVG px 尺寸"
                    (multiple-value-bind (width height)
                        (eikonal.image::svg-intrinsic-size px)
                      (and (= width 100) (= height 50))))
             (check "SVG mm 尺寸换 px"
                    (multiple-value-bind (width height)
                        (eikonal.image::svg-intrinsic-size mm)
                      (and (= width 38) (= height 19)))
                    (multiple-value-list (eikonal.image::svg-intrinsic-size mm)))
             (check "SVG 只有 viewBox 时用 viewBox"
                    (multiple-value-bind (width height)
                        (eikonal.image::svg-intrinsic-size vb)
                      (and (= width 200) (= height 100))))
             (check "SVG width + viewBox 推高度"
                    (multiple-value-bind (width height)
                        (eikonal.image::svg-intrinsic-size mix)
                      (and (= width 100) (= height 50))))
             (check "SVG 认成 :svg 格式"
                    (eq :svg (eikonal.image::pathname-image-format px)))
             (when (eikonal.image::svg-tool-available-p)
               (let ((pattern (eikonal.image::svg-pattern px 40)))
                 (check "rsvg-convert 按目标宽栅格化"
                        (and (= 40 (eikonal.clim:pattern-width pattern))
                             (= 20 (eikonal.clim:pattern-height pattern)))
                        (format nil "~ax~a"
                                (eikonal.clim:pattern-width pattern)
                                (eikonal.clim:pattern-height pattern))))
               (let ((object (eikonal.image:make-image (namestring px) :width 60)))
                 (check "SVG 图片对象按 width 出 pattern"
                        (eikonal.image:image-object-pattern object))
                 (check "SVG 显示宽度生效"
                        (= 60 (eikonal.editor.api:inline-object-metrics object nil))))
               (let ((object (eikonal.image:make-image (namestring px))))
                 (let ((eikonal.image::*auto-fit-width* 20))
                   (multiple-value-bind (width height)
                       (eikonal.editor.api:inline-object-metrics object nil)
                     (check "没写 width 时按栏宽等比缩小"
                            (and (= 20 width) (= 10 height))
                            (format nil "~ax~a" width height))))
                 (let ((eikonal.image::*auto-fit-width* 20)
                       (explicit (eikonal.image:make-image (namestring px)
                                                          :width 60)))
                   (check "显式 width 优先于栏宽"
                          (= 60 (eikonal.editor.api:inline-object-metrics explicit nil)))))))
        (dolist (path (list px mm vb mix))
          ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
          (ignore-errors (delete-file path)))))))

;;; Markdown 图片的相对路径：按基准目录解析，远程/绝对路径不拼。
(let* ((dir (uiop:temporary-directory))
       (file (merge-pathnames "eikonal-md-pic.png" dir)))
  (with-open-file (out file :direction :output :if-exists :supersede)
    (write-string "x" out))
  (unwind-protect
       (progn
         (check "相对 markdown 图片按基准目录解析"
                (typep (let ((eikonal.image:*image-base-directory* dir))
                         (eikonal.image::markdown-image-object "eikonal-md-pic.png" nil))
                      'eikonal.image:image-object))
         (check "远程/绝对 URL 不拼基准目录"
                (and (null (let ((eikonal.image:*image-base-directory* dir))
                             (eikonal.image::markdown-image-object
                              "https://example.com/x.png" nil)))
                     (null (let ((eikonal.image:*image-base-directory* dir))
                             (eikonal.image::markdown-image-object
                              "/no/such/file.png" nil))))))
    ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
    (ignore-errors (delete-file file))))

(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%@@@ DONE~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
