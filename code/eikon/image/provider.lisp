;;;; 图片 provider seam：格式（栅格 / SVG / PDF / DSL）的可替换后端。
;;;;
;;;; IMG-R1：IMAGE-OBJECT 仍是唯一的公共对象与 API；这里只登记“这个格式怎么量尺寸、
;;;; 怎么出屏幕 pattern、导出要什么资源”。eikonal.image 自己提供栅格和 SVG；
;;;; eikonal.pdf 在加载时登记 :PDF，dsl.lisp 登记 :DSL。
;;;;
;;;; provider 是数据（函数），不是 CLOS 子类：可选包只要在加载时登记，不需要
;;;; image 包反向依赖它。没有 provider 时对象仍可保存/度量占位，原因写进
;;;; IMAGE-OBJECT-FAILURE-REASON。
(cl:in-package #:eikonal.image)

(defstruct (image-provider (:constructor %make-image-provider))
  (name nil :type (or null string))
  (formats nil :type list)
  (package nil :type (or null string))
  ;; (lambda (object) (values width height)) —— 不解码像素也能量出版面。
  (intrinsic-size nil :type (or null function))
  ;; (lambda (object) pattern) —— 屏幕绘制用的 CLIM pattern。
  (render-screen nil :type (or null function))
  ;; (lambda (object) plist) —— 导出层消费的描述，例如
  ;; (:format :pdf :path #p"a.pdf" :page 3 :width 200)。
  (export-spec nil :type (or null function))
  ;; (lambda (object) list) —— 导出时要复制/生成的文件。
  (dependencies nil :type (or null function))
  ;; (lambda (object) list) —— 缓存身份（源码/路径/页号/宽度/工具版本）。
  (cache-key nil :type (or null function))
  ;; (lambda (object) object) —— 编辑源码/参数的入口（可缺省）。
  (edit-source nil :type (or null function)))

(defvar *image-providers* (make-hash-table :test #'eq)
  "格式关键字 → IMAGE-PROVIDER。后登记的覆盖先登记的（系统重载用得上）。")

(defun find-image-format-provider (format)
  "FORMAT（如 :PNG / :SVG / :PDF / :DSL）的 provider；没有给 NIL。"
  (and format (gethash format *image-providers*)))

(defun register-image-format-provider
    (format &key name package intrinsic-size render-screen export-spec
                 dependencies cache-key edit-source)
  "给 FORMAT（或 FORMAT 列表）登记一个 provider，返回 provider。

只给公共对象需要的钩子；没给的钩子由 IMAGE-OBJECT 退回栅格/占位路径。"
  (let* ((formats (if (listp format) format (list format)))
         (old (find-image-format-provider (first formats)))
         (provider
           (%make-image-provider
            :name (or name
                      (and old (image-provider-name old))
                      (and (first formats) (string-downcase (symbol-name (first formats)))))
            :formats formats
            :package package
            :intrinsic-size (or intrinsic-size
                               (and old (image-provider-intrinsic-size old)))
            :render-screen (or render-screen
                              (and old (image-provider-render-screen old)))
            :export-spec (or export-spec
                             (and old (image-provider-export-spec old)))
            :dependencies (or dependencies
                              (and old (image-provider-dependencies old)))
            :cache-key (or cache-key
                           (and old (image-provider-cache-key old)))
            :edit-source (or edit-source
                             (and old (image-provider-edit-source old))))))
    (dolist (one formats)
      (setf (gethash one *image-providers*) provider))
    provider))

(defun unregister-image-format-provider (format)
  "摘掉 FORMAT 的 provider（包卸载用）；返回原来是否有登记。"
  (let ((provider (find-image-format-provider format)))
    (when provider
      (dolist (one (image-provider-formats provider))
        (when (eq (find-image-format-provider one) provider)
          (remhash one *image-providers*)))
      t)))

(defun clear-image-providers ()
  "清空 provider 登记；测试/重载用。返回清掉的 provider 数。"
  (let ((count (hash-table-count *image-providers*)))
    (clrhash *image-providers*)
    count))
