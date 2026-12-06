;;; tree document 的打开守卫：尺寸上限与两个 O(1) 的「改没改」标记。
;;;
;;; 单独一个文件是为了文件大小棘轮（TREE-DOCUMENT.LISP 已有 26 个列 0 定义）；
;;; 语义仍属于 TREE-DOCUMENT。
;;;
;;; 尺寸守卫：整份读入的页面在超限时**不解析**，让界面转成只读源码打开。解析
;;; 20MB 页面会把字符串、页面形式和节点三份同时留在堆上（2026-11-26 探针），
;;; 与其在排版里 `Heap exhausted`，不如先给一条明确的只读路径。
(cl:in-package #:eikonal.file-io)

(defparameter *tree-document-open-size-limit* (* 48 1024 1024)
  "可解析打开的 tree 页面大小上限（字节）；NIL 关闭守卫。

48MiB 给 40MB 中文/混合页面留出解码余量；超限时 TREE-DOCUMENT-LOAD 发
DOCUMENT-TOO-LARGE，界面应改用只读源码视图（见 `M-x open-raw-source` 那条路）。
单段盒预算由 `*DOCUMENT-MAX-TEXT-RUN-CHARACTERS*` /
`*DOCUMENT-MAX-CJK-TEXT-RUN-CHARACTERS*` 另挡。")

(defvar *tree-document-load-force* nil
  "T 时下一次 TREE-DOCUMENT-LOAD 跳过尺寸守卫（显式要求可编辑打开）。

不做成 TREE-DOCUMENT-LOAD 的 &key：它在 eikonal.api 的稳定面里，签名变更要走
API 版本/基线更新；守卫是行为开关，动态绑一次即可。")

(defparameter *tree-document-small-size-limit* (* 4 1024 1024)
  "EL1 的 small 档上限（字节）：这一档继续走现行整篇路径。")

(defparameter *tree-document-large-size-limit* (* 48 1024 1024)
  "EL1 的 large 档上限（字节）。

P1 的行索引/惰性盒已落地，可编辑上限与 `*TREE-DOCUMENT-OPEN-SIZE-LIMIT*` 同为
48MiB；单段盒预算另由 `*DOCUMENT-MAX-TEXT-RUN-CHARACTERS*` /
`*DOCUMENT-MAX-CJK-TEXT-RUN-CHARACTERS*` 挡住。")

(defparameter *document-max-top-level-elements* 200000
  "可编辑页面的顶层元素上限（EL1 §3.1 的第二道守卫）。")

(defparameter *document-max-nodes* 400000
  "可编辑页面的节点总数上限（EL1 §3.1 的第二道守卫）。")

(defparameter *document-max-text-run-characters* (* 16 1024 1024)
  "单个段落（相邻 text-run 合计）的字符上限；超过则整页转只读。

惰性盒按「段」恢复，一个超大段仍要在一次段落排版里造出全部行盒，峰值没有下降；
16Mi 字符留出 ASCII 单段的余量，同时挡住超大单段的堆耗尽形状。")

(defparameter *document-max-cjk-text-run-characters* (* 1 1024 1024)
  "单个段落里 CJK 字符的上限；超过则整页转只读。

中文没有空格分词，一个 CJK 字符通常就是一个 text box；实测 1M CJK 单段在 1GB
堆下峰值约 550MB，2M 已接近 1GB。40MB 中文页面按多段处理；单个 40MB 中文
text-run 走只读，避免在 `%make-text-box` 堆耗尽。")

(defparameter *tree-document-open-size-limit-env* "EIKONAL_OPEN_SIZE_LIMIT_MB"
  "用环境变量覆盖上限（兆字节，整数）；审计拿小页面验证守卫用。")

(define-condition document-too-complex (eikonal.conditions:eikonal.error)
  ((path :initarg :path :reader document-too-complex-path)
   (elements :initarg :elements :initform 0 :reader document-too-complex-elements)
   (nodes :initarg :nodes :initform 0 :reader document-too-complex-nodes)
   (limit-elements :initarg :limit-elements :initform 0
                   :reader document-too-complex-limit-elements)
   (limit-nodes :initarg :limit-nodes :initform 0
                :reader document-too-complex-limit-nodes)
   (max-text :initarg :max-text :initform 0 :reader document-too-complex-max-text)
   (limit-text :initarg :limit-text :initform 0
               :reader document-too-complex-limit-text)
   (max-cjk :initarg :max-cjk :initform 0 :reader document-too-complex-max-cjk)
   (limit-cjk :initarg :limit-cjk :initform 0
              :reader document-too-complex-limit-cjk))
  (:report
   (lambda (condition stream)
     (format stream
             "页面 ~a 的元素/段落太大（顶层 ~d / 节点 ~d / 最长段落 ~d / 最长段落 CJK ~d；上限 ~d / ~d / ~d / ~d），放弃可编辑打开。"
             (document-too-complex-path condition)
             (document-too-complex-elements condition)
             (document-too-complex-nodes condition)
             (document-too-complex-max-text condition)
             (document-too-complex-max-cjk condition)
             (document-too-complex-limit-elements condition)
             (document-too-complex-limit-nodes condition)
             (document-too-complex-limit-text condition)
             (document-too-complex-limit-cjk condition))))
  (:documentation
   "EL1 的元素数守卫：文件字节数在可编辑档内，但元素/节点数量病态时放弃可编辑。"))

(define-condition document-too-large (eikonal.conditions:eikonal.error)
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
       (let ((mb (ignore-errors (parse-integer (string-trim '(#\Space #\Tab) env))))) ; swallow-ok: env
         (and mb (plusp mb) (* mb 1024 1024))))
      (t *tree-document-open-size-limit*))))

(defun document-file-size (path)
  "PATH 的字节数；文件不存在/读不到给 NIL。"
  (ignore-errors ; swallow-ok: optional size probe
   (with-open-file (in path :direction :input
                                          :element-type '(unsigned-byte 8))
                   (file-length in))))

(defun document-too-large-p (path &optional (limit (tree-document-open-size-limit)))
  "PATH 是否超过打开上限；LIMIT 为 NIL 时永远不超。"
  (let ((size (document-file-size path)))
    (and limit size (> size limit) size)))

(define-condition document-save-conflict (eikonal.conditions:eikonal.error)
  ((path :initarg :path :reader document-save-conflict-path)
   (saved-write-date :initarg :saved-write-date :initform nil
                     :reader document-save-conflict-saved-write-date)
   (disk-write-date :initarg :disk-write-date :initform nil
                    :reader document-save-conflict-disk-write-date))
  (:report
   (lambda (condition stream)
     (format stream
             "磁盘上的 ~a 在打开/上次保存之后被改过（盘上 ~a，本页基线 ~a）；保存会覆盖外部改动。用 C-x C-r 重读，或选 :overwrite 覆盖。"
             (document-save-conflict-path condition)
             (or (document-save-conflict-disk-write-date condition) "?")
             (or (document-save-conflict-saved-write-date condition) "?"))))
  (:documentation
   "L8：tree document 保存前发现盘上那份被外部改过；默认不静默覆盖。"))

(defun tree-document-external-change-p (document)
  "DOCUMENT 的盘上文件是否在载入/上次保存之后被外部改过。

只对已落盘（有路径且有基线 stat）的文档有意义。比较 write-date，并用字节数
兜住「同一秒内的外部编辑」；两者都没变才算没改。文件被删掉不算冲突——保存会
重新创建它。"
  (let* ((path (tree-document-path document))
         (saved-date (tree-document-saved-file-write-date document))
         (saved-size (tree-document-saved-file-size document)))
    (and path saved-date
         (let ((disk-date (ignore-errors ; swallow-ok: optional disk metadata
                            (file-write-date path)))
               (disk-size (document-file-size path)))
           (and disk-date
                (or (> disk-date saved-date)
                    (and disk-size saved-size (/= disk-size saved-size))))))))

(defun %cjk-character-p (character)
  "CJK/全角范围；与排版器的宽度判断保持同一组区间。"
  (let ((code (char-code character)))
    (or (<= #x3400 code #x4DBF)
        (<= #x4E00 code #x9FFF)
        (<= #xF900 code #xFAFF)
        (<= #x3040 code #x30FF)
        (<= #xAC00 code #xD7AF)
        (<= #xFF00 code #xFFEF))))

(defun %max-paragraph-metrics (document)
  "DOCUMENT 的 (values 最长段落字符数 最长段落 CJK 字符数)。

段落边界与排版器一致：`:line-break`、块都切段；相邻 text-run 不切段。这样
「40 个 1M 字 text-run 紧挨着」也会按 40M 字的一段被挡住，而不是每个 run 单独看。
CJK 计数只在整段上做；40MB 多段页每段很短，单个 40MB 中文段会在这里被数到。
"
  (let ((max-chars 0)
        (max-cjk 0))
    (labels ((flush (chars cjk)
               (setf max-chars (max max-chars chars)
                     max-cjk (max max-cjk cjk)))
             (walk (nodes)
               (let ((chars 0)
                     (cjk 0))
                 (flet ((flush-current ()
                          (flush chars cjk)
                          (setf chars 0
                                cjk 0)))
                   (dolist (node nodes)
                     (case (eikonal.document:node-kind node)
                       (:text
                        (let ((text (or (eikonal.document:node-text node) "")))
                          (incf chars (length text))
                          (incf cjk (count-if #'%cjk-character-p text))))
                       (:line-break
                        (flush-current))
                       (:block
                        (flush-current)
                        (walk (eikonal.document:node-children node)))
                       (t nil)))
                   (flush-current)))))
      (walk (eikonal.document:document-nodes document)))
    (values max-chars max-cjk)))

(defun %count-document-nodes (document)
  "DOCUMENT 的 (values 顶层元素数 节点总数 最长段落字符数 最长段落 CJK 字符数)。"
  (let ((top 0)
        (total 0))
    (labels ((walk (node)
               (1+ (if (and (typep node 'eikonal.document:block)
                            (eq (eikonal.document:node-kind node) :block))
                       (loop for child in (eikonal.document:node-children node)
                             sum (walk child))
                       0))))
      (dolist (node (eikonal.document:document-nodes document))
        (incf top)
        (incf total (walk node)))
      (multiple-value-bind (max-text max-cjk)
          (%max-paragraph-metrics document)
        (values top total max-text max-cjk)))))

(defun ensure-document-element-budget (document &key path)
  "元素/节点数超过上限时发 DOCUMENT-TOO-COMPLEX；返回 DOCUMENT。

这是 EL1 §3.1 的第二道守卫（第一道是文件字节数）：挡住「4MB 但有百万个小元素」的
病态形状。计数只在载入时做一次。"
  (multiple-value-bind (top total max-text max-cjk)
      (%count-document-nodes document)
    (when (or (> top *document-max-top-level-elements*)
              (> total *document-max-nodes*)
              (> max-text *document-max-text-run-characters*)
              (> max-cjk *document-max-cjk-text-run-characters*))
      (error 'document-too-complex
             :path (or path (ignore-errors (eikonal.document:document-pathname document))) ; swallow-ok: optional
             :elements top :nodes total :max-text max-text :max-cjk max-cjk
             :limit-elements *document-max-top-level-elements*
             :limit-nodes *document-max-nodes*
             :limit-text *document-max-text-run-characters*
             :limit-cjk *document-max-cjk-text-run-characters*)))
  document)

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
