;;; 审计（手动）：HX1 的 hyperlink core 组件 + cross-reference 改名。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load check-hyperlink.lisp
;;;
;;; 覆盖：
;;;   1. 对象/构造/序列化/节点/度量/绘制/插入；
;;;   2. document 上的 pure 查询与 follow 目标（M-n/M-p 的宽口径）；
;;;   3. 每窗状态互不影响；
;;;   4. 打开/编辑命令边界；
;;;   5. Markdown resolver；
;;;   6. 硬切：旧 eikonal.link 页面落占位、新 eikonal.hyperlink 页面往返。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t)
  (ql:quickload "eikonal.markdown" :silent t)
  (ql:quickload "eikonal.chat" :silent t)
  (asdf:load-system "eikonal.eikon")
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defun document-string (buffer)
  (with-output-to-string (stream)
    (eikonal.editor.api:write-document-to-stream buffer stream)))

(defun buffer-elements (buffer)
  (loop for index below (eikonal.document:document-node-count buffer)
        for node = (eikonal.document:document-node-at buffer index)
        for kind = (eikonal.document:node-kind node)
        collect (case kind
                  (:text (eikonal.document:node-text node))
                  (:line-break :line)
                  (:inline-object (eikonal.document:node-object node))
                  (t (eikonal.document:node-plain-text node)))))

(defun buffer-of-elements (elements)
  (let ((buffer (eikonal.editor.api:make-empty-standard-buffer)))
    (eikonal.editor.api:insert-document buffer elements)
    buffer))

(defun all-nodes (node)
  (cons node (mapcan #'all-nodes (eikonal.document:node-children node))))

(defun chat-nodes ()
  (let* ((session (eikonal.chat:make-chat-session))
         (message (eikonal.chat:chat-append-message
                   session :assistant "see [label](https://example.com/x)")))
    (declare (ignore message))
    (mapcan #'all-nodes
            (coerce (eikonal.document:document-nodes
                     (eikonal.chat:chat-session-document session))
                    'list))))

(defun find-kind (nodes kind)
  (find-if (lambda (node) (eq (eikonal.document:node-kind node) kind)) nodes))

;;; ---------------------------------------------------------------------------
;;; 1. 包与对象
;;; ---------------------------------------------------------------------------

(check "eikonal.hyperlink 是 core 包" (not (null (find-package "EIKONAL.HYPERLINK"))))
(check "旧 eikonal.link 包不存在" (null (find-package "EIKONAL.LINK")))
(check "hyperlink 随 editor 加载（不是运行时包）"
       (not (null (asdf:find-system "eikonal.editor.base" nil))))

(let* ((link (eikonal.hyperlink:make-hyperlink "label" "https://example.com"
                                               :title "title"))
       (printed (princ-to-string link)))
  (check "make-hyperlink 造出 hyperlink-object"
         (typep link 'eikonal.hyperlink:hyperlink-object))
  (check "label/url/title 可读"
         (and (string= "label" (eikonal.hyperlink:hyperlink-label link))
              (string= "https://example.com" (eikonal.hyperlink:hyperlink-url link))
              (string= "title" (eikonal.hyperlink:hyperlink-title link))))
  (check "print-object 写出 label 与 url"
         (and (search "label" printed) (search "https://example.com" printed))
         printed)
  (check "hyperlink-object-p"
         (and (eikonal.hyperlink:hyperlink-object-p link)
              (not (eikonal.hyperlink:hyperlink-object-p "x"))))
  (check "kind 是 :LINK" (eq (eikonal.document:document-object-kind link) :link))
  (check "纯文本投影是 label"
         (string= "label" (eikonal.document:document-object-plain-text link)))
  (check "可打开目标是 URL"
         (string= "https://example.com"
                  (eikonal.document:document-object-link-target link)))
  (check ":LINK 是登记 kind，登记包是 eikonal.hyperlink"
         (and (eikonal.document:document-object-kind-registered-p :link)
              (string= "eikonal.hyperlink"
                       (eikonal.document:document-object-kind-package :link))))
  (check "followable-p 认 hyperlink 对象"
         (eikonal.hyperlink:followable-p link))
  (let ((form (make-load-form link)))
    (check "load-form 写 eikonal.hyperlink:make-hyperlink"
           (eq (first form) 'eikonal.hyperlink:make-hyperlink)
           (format nil "~s" form))
    (check "load-form 求值重建对象"
           (let ((back (eval form)))
             (and (typep back 'eikonal.hyperlink:hyperlink-object)
                  (string= "title" (eikonal.hyperlink:hyperlink-title back))))))
  (eikonal.hyperlink:edit-hyperlink link :label "New" :url "https://example.com/b"
                                             :title nil)
  (check "edit-hyperlink 改字段并清空 title"
         (and (string= "New" (eikonal.hyperlink:hyperlink-label link))
              (string= "https://example.com/b" (eikonal.hyperlink:hyperlink-url link))
              (null (eikonal.hyperlink:hyperlink-title link)))))

;;; ---------------------------------------------------------------------------
;;; 2. 节点、度量、绘制、插入与 .eikon
;;; ---------------------------------------------------------------------------

(let* ((node (eikonal.hyperlink:make-hyperlink-node "label" "https://example.com"))
       (object (eikonal.document:node-object node)))
  (check "make-hyperlink-node 是 inline-object 节点"
         (eq (eikonal.document:node-kind node) :inline-object))
  (check "节点里的对象是 hyperlink-object"
         (typep object 'eikonal.hyperlink:hyperlink-object))
  (check "节点透传 kind :LINK"
         (eq (eikonal.document:document-object-kind node) :link))
  (check "节点纯文本是 label"
         (string= "label" (eikonal.document:node-plain-text node)))
  (eikonal.clim.raster-image:with-output-to-rgba-pattern (canvas :width 400 :height 80)
    (multiple-value-bind (width ascent descent)
        (eikonal.editor.api:inline-object-metrics object canvas)
      (check "度量给出正宽度与非负升降部"
             (and (plusp width) (>= ascent 0) (>= descent 0))
             (format nil "~ax~a/~a" width ascent descent)))
    (check "draw-inline-object 不报错并返回对象"
           (eq object
               (eikonal.editor.api:draw-inline-object object canvas 10 40 12)))))

(let* ((link (eikonal.hyperlink:make-hyperlink "label" "https://example.com"
                                               :title "title"))
       (buffer (buffer-of-elements (list "see " link)))
       (text (document-string buffer))
       (page (with-input-from-string (in text)
               (eikonal.editor.api:load-document-from-stream in)))
       (loaded (find-if (lambda (element)
                          (typep element 'eikonal.hyperlink:hyperlink-object))
                        (eikonal.editor.api:document-elements page))))
  (check ".eikon 写出真实构造形式"
         (search "eikonal.hyperlink:make-hyperlink" text)
         text)
  (check ".eikon 读回真实 hyperlink-object"
         (and loaded
              (string= "label" (eikonal.hyperlink:hyperlink-label loaded))
              (string= "https://example.com" (eikonal.hyperlink:hyperlink-url loaded))
              (string= "title" (eikonal.hyperlink:hyperlink-title loaded))))
  (check "页面 requires 写 eikonal.hyperlink"
         (search ";;; eikonal-requires: eikonal.hyperlink" text)
         (subseq text 0 (min 120 (length text)))))

;;; ---------------------------------------------------------------------------
;;; 3. 查询与 follow 目标
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "a ")
                               (eikonal.document:make-inline-object
                                (eikonal.hyperlink:make-hyperlink "one" "https://one"))
                               (eikonal.document:make-text-run " b ")
                               (eikonal.document:make-text-run
                                "two" :attributes '(:link "https://two")))))
       (links (eikonal.hyperlink:hyperlinks-in-document document))
       (follows (eikonal.hyperlink:follow-targets-in-document document)))
  (check "hyperlinks-in-document 找出对象链接与 text-run 链接"
         (equal '("https://one" "https://two")
                (mapcar (lambda (entry) (getf entry :target)) links))
         (format nil "~s" links))
  (check "follow-targets-in-document 同样覆盖两种链接"
         (equal '("https://one" "https://two")
                (mapcar (lambda (entry) (getf entry :target)) follows)))
  (multiple-value-bind (target object)
      (eikonal.hyperlink:hyperlink-at-position
       document (eikonal.document:make-document-position 1 0))
    (check "hyperlink-at-position 命中 hyperlink-object"
           (and (string= "https://one" target)
                (typep object 'eikonal.hyperlink:hyperlink-object))))
  (multiple-value-bind (target object)
      (eikonal.hyperlink:hyperlink-at-position
       document (eikonal.document:make-document-position 3 1))
    (check "hyperlink-at-position 命中 text-run 的 :LINK"
           (and (string= "https://two" target)
                (eq object (eikonal.document:document-node-at document 3)))))
  (check "hyperlink-target 规范化"
         (and (string= "https://one"
                       (eikonal.hyperlink:hyperlink-target
                        (eikonal.document:node-object
                         (eikonal.document:document-node-at document 1))))
              (string= "raw" (eikonal.hyperlink:hyperlink-target "raw"))
              (null (eikonal.hyperlink:hyperlink-target 42)))))

;;; ---------------------------------------------------------------------------
;;; 4. 每窗状态
;;; ---------------------------------------------------------------------------

(let* ((link (eikonal.hyperlink:make-hyperlink "label" "https://example.com"))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-inline-object link))))
       (session-one (eikonal.editor.api:make-document-session document))
       (session-two (eikonal.editor.api:make-document-session document))
       (view-one (eikonal.editor.api:session-view-state session-one))
       (view-two (eikonal.editor.api:session-view-state session-two))
       (state-one (eikonal.hyperlink:hyperlink-state view-one))
       (state-two (eikonal.hyperlink:hyperlink-state view-two)))
  (check "两个窗格各自有 hyperlink state"
         (and state-one state-two (not (eq state-one state-two))))
  (check "同一 view state 反复取到同一个 state"
         (eq state-one (eikonal.hyperlink:hyperlink-state view-one)))
  (check "新窗格状态是空的"
         (and (null (eikonal.hyperlink:hyperlink-view-state-hit state-two))
              (null (eikonal.hyperlink:hyperlink-view-state-selected state-two))
              (null (eikonal.hyperlink:hyperlink-view-state-edit state-two))
              (null (eikonal.hyperlink:hyperlink-view-state-history state-two))))
  (setf (eikonal.hyperlink:hyperlink-view-state-hit state-one) "https://example.com"
        (eikonal.hyperlink:hyperlink-view-state-selected state-one) link
        (eikonal.hyperlink:hyperlink-view-state-history state-one) '("https://back"))
  (check "窗格一记下了命中/选中/历史"
         (and (string= "https://example.com"
                       (eikonal.hyperlink:hyperlink-view-state-hit state-one))
              (eq link (eikonal.hyperlink:hyperlink-view-state-selected state-one))
              (equal '("https://back")
                     (eikonal.hyperlink:hyperlink-view-state-history state-one))))
  (check "窗格二不受影响"
         (and (null (eikonal.hyperlink:hyperlink-view-state-hit state-two))
              (null (eikonal.hyperlink:hyperlink-view-state-history state-two))))
  (check "对象仍是纯数据"
         (and (string= "label" (eikonal.hyperlink:hyperlink-label link))
              (string= "https://example.com" (eikonal.hyperlink:hyperlink-url link))))
  (check "清窗格一不影响窗格二"
         (and (eikonal.hyperlink:clear-hyperlink-state view-one)
              (null (eikonal.hyperlink:hyperlink-view-state-hit state-one))))
  (check "清一个没有状态的窗格返回 NIL"
         (null (eikonal.hyperlink:clear-hyperlink-state
                (eikonal.editor.api:make-view-state)))))

(dolist (package-name '("EIKONAL.HYPERLINK" "EIKONAL.DOCUMENT" "EIKONAL.API"
                        "EIKONAL.EDITOR.BASE" "EIKONAL.CHAT"))
  (let ((package (find-package package-name)))
    (check (format nil "~a 里没有 *ACTIVE-LINK*" package-name)
           (and package
                (null (find-symbol "*ACTIVE-LINK*" package))
                (null (find-symbol "*CURRENT-LINK*" package))))))

;;; ---------------------------------------------------------------------------
;;; 5. open-link / 导航 / Markdown resolver
;;; ---------------------------------------------------------------------------

(let* ((link (eikonal.hyperlink:make-hyperlink
              "Example" "https://example.com/a"))
       (opened nil))
  (let ((eikonal.editor.api:*open-link-function*
          (lambda (url) (setf opened url))))
    (check "open-link 对 hyperlink-object 调打开器并返回真"
           (and (eikonal.editor.api:open-link link)
                (equal opened "https://example.com/a")))))

(let* ((a (eikonal.hyperlink:make-hyperlink "A" "https://example.com/a"))
       (b (eikonal.hyperlink:make-hyperlink "B" "https://example.com/b"))
       (document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "x")
                               (eikonal.document:make-inline-object a)
                               (eikonal.document:make-text-run "y")
                               (eikonal.document:make-inline-object b))))
       (session (eikonal.editor.api:make-document-session document :backend :tree)))
  (check "M-n 从开头到第一个链接"
         (equal (eikonal.hyperlink::goto-follow-target session :next)
                "https://example.com/a"))
  (check "M-n 再到第二个链接"
         (equal (eikonal.hyperlink::goto-follow-target session :next)
                "https://example.com/b"))
  (check "M-p 回到第一个"
         (equal (eikonal.hyperlink::goto-follow-target session :previous)
                "https://example.com/a")))

(check ":link 的 Markdown inline resolver 已注册"
       (functionp (eikonal.document:inline-resolver :link)))
(let* ((nodes (chat-nodes))
       (object-node (find-kind nodes :inline-object)))
  (check "聊天 Markdown 链接落成 hyperlink-object"
         (and object-node
              (typep (eikonal.document:node-object object-node)
                     'eikonal.hyperlink:hyperlink-object))
         (format nil "~s" object-node)))

;;; ---------------------------------------------------------------------------
;;; 6. 硬切：旧页面 → 占位，新页面 → 往返
;;; ---------------------------------------------------------------------------

(defparameter *dir* (merge-pathnames "_hyperlink-audit/" (uiop:getcwd)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun write-page (name requires form)
  (let ((path (merge-pathnames name *dir*)))
    (with-open-file (out path :direction :output :if-exists :supersede
                              :external-format :utf-8)
      (format out ";;; eikonal-version: 1~%;;; eikonal-requires: ~a~%" requires)
      (format out "(eikonal.base:document~%  ~a~%)~%" form))
    path))

(let* ((path (write-page "old.eikon" "eikonal.link"
                         "(eikonal.link:make-link \"old\" \"https://old\")"))
       (document (eikonal.eikon:eikon-document-load path))
       (object (eikonal.document:node-object
                (eikonal.document:document-node-at document 0))))
  (check "旧 eikonal.link 页面加载成 placeholder"
         (typep object 'eikonal.document:placeholder-object))
  (check "占位保留原始构造名/源码"
         (and (search "eikonal.link:make-link"
                      (string-downcase
                       (or (eikonal.document::placeholder-object-source object) "")))
              (string= "EIKONAL.LINK:MAKE-LINK"
                       (eikonal.document::placeholder-object-name object)))))

(let* ((path (write-page "new.eikon" "eikonal.hyperlink"
                         "(eikonal.hyperlink:make-hyperlink \"new\" \"https://new\")"))
       (document (eikonal.eikon:eikon-document-load path))
       (object (eikonal.document:node-object
                (eikonal.document:document-node-at document 0))))
  (check "新 eikonal.hyperlink 页面加载出真实对象"
         (and (typep object 'eikonal.hyperlink:hyperlink-object)
              (string= "https://new" (eikonal.hyperlink:hyperlink-url object))))
  (eikonal.eikon:eikon-document-save document path)
  (let ((text (uiop:read-file-string path)))
    (check "保存后 requires 仍是 eikonal.hyperlink"
           (search ";;; eikonal-requires: eikonal.hyperlink" text) text)
    (check "保存后仍写新构造名"
           (search "(eikonal.hyperlink:make-hyperlink" text) text)))

(report-audit :label "hyperlink")
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
