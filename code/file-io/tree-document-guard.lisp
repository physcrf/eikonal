;;; tree document 的打开守卫：尺寸上限与两个 O(1) 的「改没改」标记。
;;;
;;; 单独一个文件是为了文件大小棘轮（TREE-DOCUMENT.LISP 已有 26 个列 0 定义）；
;;; 语义仍属于 TREE-DOCUMENT。
;;;
;;; 尺寸守卫：整份读入的页面在超限时**不解析**，让界面转成只读源码打开。解析
;;; 20MB 页面会把字符串、页面形式和节点三份同时留在堆上（2026-11-26 探针），
;;; 与其在排版里 `Heap exhausted`，不如先给一条明确的只读路径。
(cl:in-package #:eikonal.file-io)

(defparameter *tree-document-open-size-limit* (* 20 1024 1024)
  "可解析打开的 tree 页面大小上限（字节）；NIL 关闭守卫。

20MiB 是 BK1/EL1 的 20MB 设计点。超限时 TREE-DOCUMENT-LOAD 发
DOCUMENT-TOO-LARGE，界面应改用只读源码视图（见 `M-x open-raw-source` 那条路）。")

(defvar *tree-document-load-force* nil
  "T 时下一次 TREE-DOCUMENT-LOAD 跳过尺寸守卫（显式要求可编辑打开）。

不做成 TREE-DOCUMENT-LOAD 的 &key：它在 eikonal.api 的稳定面里，签名变更要走
API 版本/基线更新；守卫是行为开关，动态绑一次即可。")

(defparameter *tree-document-open-size-limit-env* "EIKONAL_OPEN_SIZE_LIMIT_MB"
  "用环境变量覆盖上限（兆字节，整数）；审计拿小页面验证守卫用。")

(define-condition document-too-large (error)
  ((path :initarg :path :reader document-too-large-path)
   (size :initarg :size :initform 0 :reader document-too-large-size)
   (limit :initarg :limit :initform 0 :reader document-too-large-limit))
  (:report
   (lambda (condition stream)
     (format stream
             "页面 ~a 有 ~,1fMB，超过可解析上限 ~,1fMB；请以只读源码打开（或调大 ~a / *TREE-DOCUMENT-OPEN-SIZE-LIMIT*）。"
             (document-too-large-path condition)
             (/ (document-too-large-size condition) 1024.0 1024.0)
             (/ (document-too-large-limit condition) 1024.0 1024.0)
             *tree-document-open-size-limit-env*)))
  (:documentation
   "TREE-DOCUMENT-LOAD 在页面超过打开尺寸上限时发出；调用方据此转只读源码。"))

(defun tree-document-open-size-limit ()
  "当前上限（字节）；环境变量 EIKONAL_OPEN_SIZE_LIMIT_MB 优先，NIL 表示不设限。"
  (let ((env (uiop:getenv *tree-document-open-size-limit-env*)))
    (cond
      ((and env (plusp (length (string-trim '(#\Space #\Tab) env))))
       (let ((mb (ignore-errors (parse-integer (string-trim '(#\Space #\Tab) env)))))
         (and mb (plusp mb) (* mb 1024 1024))))
      (t *tree-document-open-size-limit*))))

(defun document-file-size (path)
  "PATH 的字节数；文件不存在/读不到给 NIL。"
  (ignore-errors (with-open-file (in path :direction :input
                                          :element-type '(unsigned-byte 8))
                   (file-length in))))

(defun document-too-large-p (path &optional (limit (tree-document-open-size-limit)))
  "PATH 是否超过打开上限；LIMIT 为 NIL 时永远不超。"
  (let ((size (document-file-size path)))
    (and limit size (> size limit) size)))

(defun ensure-document-open-size (path &key force)
  "超过上限时发 DOCUMENT-TOO-LARGE；FORCE 跳过（显式要求可编辑打开）。

返回 PATH。"
  (unless force
    (let ((limit (tree-document-open-size-limit)))
      (when (document-too-large-p path limit)
        (error 'document-too-large
               :path path
               :size (document-file-size path)
               :limit limit))))
  path)
