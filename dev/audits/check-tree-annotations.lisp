;;; 审计：tree backend 在 run 内部编辑时注解跟着走。
;;;
;;; 2026-11-20 起 DOCUMENT-DELETE / -REPLACE 接受 run 内位置（document 层拆 run）；
;;; TREE backend 仍按「拆 run + 整节点替换」落到块节点上。整节点替换的注解映射只看
;;; 节点下标，会把覆盖该 run 的注解折叠掉；这里逐条对 **buffer backend** 比：正文与
;;; 注解覆盖的文本都要一致。
;;;
;;;   sbcl --non-interactive --load check-tree-annotations.lisp
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun p (index &optional (offset 0))
  (eikonal.document:make-document-position index offset))

(defun r (start end)
  (eikonal.document:make-document-range start end))

(defun make-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream
       (eikonal.text.editing:point buffer) stream))
    (eikonal.document:document-clear-undo-history buffer)
    buffer))

(defun flat-offset (document position)
  "POSITION 在整篇纯文本里的字符偏移。"
  (loop for index below (eikonal.document:document-position-index position)
        sum (length (eikonal.document:node-plain-text
                     (eikonal.document:document-node-at document index)))
          into base
        finally (return (+ base (eikonal.document:document-position-offset position)))))

(defun covered-texts (document)
  "文档里每条注解覆盖的纯文本（按注解顺序）。"
  (let ((text (eikonal.document:document-plain-text document)))
    (mapcar (lambda (annotation)
              (let ((start (flat-offset document
                                        (eikonal.document:annotation-start annotation)))
                    (end (flat-offset document
                                      (eikonal.document:annotation-end annotation))))
                (and (< start end) (subseq text start end))))
            (eikonal.document:document-annotations document))))

(defun run-scenario (backend operation)
  "在 \"abcdef\" 上放一条覆盖 bcde 的注记，跑 OPERATION，返回 (正文 注解覆盖文本)。"
  (let* ((document (if (eq backend :tree)
                       (eikonal.document:make-text-document "abcdef")
                       (make-buffer "abcdef")))
         (session (if (eq backend :tree)
                      (eikonal.base:make-document-session
                       document :mode nil :backend :tree)
                      (eikonal.base:make-buffer-document-session
                       document :mode nil))))
    (eikonal.document:document-add-annotation
     document
     (eikonal.document:make-annotation (p 0 1) (p 0 5)
                                       (list :presentation "bcde")))
    (funcall operation session)
    (list (eikonal.document:document-plain-text document)
          (covered-texts document))))

(defun check-both (label operation expected-text expected-annotation)
  "两个 backend 各跑一次：正文、注解覆盖文本、以及它们彼此相等。"
  (let* ((tree (run-scenario :tree operation))
         (buffer (run-scenario :buffer operation)))
    (check (format nil "~a：tree 正文" label)
           (string= (first tree) expected-text)
           (first tree))
    (check (format nil "~a：tree 注解覆盖" label)
           (equal (second tree) expected-annotation)
           (format nil "~s" (second tree)))
    (check (format nil "~a：tree 与 buffer 一致" label)
           (equal tree buffer)
           (format nil "tree=~s buffer=~s" tree buffer))))

;;; ---------------------------------------------------------------------------
;;; 1. run 内插入
;;; ---------------------------------------------------------------------------

(check-both "run 内插入（span 中间）"
            (lambda (session)
              (eikonal.base:session-edit session :insert-text
                                         :range (r (p 0 3) (p 0 3))
                                         :nodes "X"))
            "abcXdef" '("bcXde"))

(check-both "run 内插入（span 起点）"
            (lambda (session)
              (eikonal.base:session-edit session :insert-text
                                         :range (r (p 0 1) (p 0 1))
                                         :nodes "X"))
            "aXbcdef" '("bcde"))

(check-both "run 内插入（span 终点）"
            (lambda (session)
              (eikonal.base:session-edit session :insert-text
                                         :range (r (p 0 5) (p 0 5))
                                         :nodes "X"))
            "abcdeXf" '("bcde"))

;;; ---------------------------------------------------------------------------
;;; 2. run 内删除
;;; ---------------------------------------------------------------------------

(check-both "run 内删除（span 中间）"
            (lambda (session)
              (eikonal.base:session-edit session :delete-text
                                         :range (r (p 0 2) (p 0 4))))
            "abef" '("be"))

(check-both "run 内删除（吃掉 span 起点）"
            (lambda (session)
              (eikonal.base:session-edit session :delete-text
                                         :range (r (p 0 0) (p 0 2))))
            "cdef" '("cde"))

(check-both "run 内删除（吃掉 span 终点）"
            (lambda (session)
              (eikonal.base:session-edit session :delete-text
                                         :range (r (p 0 3) (p 0 6))))
            "abc" '("bc"))

(check-both "run 内删除（整段没了）"
            (lambda (session)
              (eikonal.base:session-edit session :delete-text
                                         :range (r (p 0 0) (p 0 6))))
            "" NIL)

;;; ---------------------------------------------------------------------------
;;; 3. 注解端点写回后仍是规范位置（offset < run 长度）
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:make-text-document "abcdef"))
       (session (eikonal.base:make-document-session
                 document :mode nil :backend :tree)))
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation (p 0 1) (p 0 5) (list :presentation "bcde")))
  (eikonal.base:session-edit session :insert-text
                             :range (r (p 0 5) (p 0 5)) :nodes "X")
  (let ((annotation (first (eikonal.document:document-annotations document))))
    (check "span 终点插在 run 末尾后，端点仍是规范写法"
           (and annotation
                (let* ((end (eikonal.document:annotation-end annotation))
                       (index (eikonal.document:document-position-index end))
                       (offset (eikonal.document:document-position-offset end)))
                  (or (>= index (eikonal.document:document-node-count document))
                      (let ((node (eikonal.document:document-node-at document index)))
                        (or (not (typep node 'eikonal.document:text-run))
                            (< offset (length (eikonal.document:node-text node))))))))
           (format nil "~s" annotation))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(unless (report-audit :label "tree 注解检查")
  (uiop:quit 1))
(format t "~&@@@ TREE-ANNOTATIONS-OK~%")
(finish-output)
(uiop:quit 0)
