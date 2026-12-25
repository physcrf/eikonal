;;; check-list-item-edit.lisp --- 列表项结构编辑：项内回车拆项、项首退格并入上一项。
;;;
;;; 用户 2026-12-25：「在光标现在位置按回车，应该把后面内容放进新的列表item里面。
;;; 反过来，如果在item开头按退格，应该取消当前item,内容接入上一个item里面」
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-list-item-edit.lisp

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-case
    (handler-bind ((warning #'muffle-warning))
      (ql:quickload "eikonal.editor" :silent t)
      (ql:quickload "eikonal.eikon" :silent t))
  (error (e)
    (format t "~&@@@ ERROR-LOAD: ~a~%"
            (substitute #\Space #\Newline (princ-to-string e)))
    (uiop:quit 1)))
(format t "~&@@@ 环境就绪~%") (finish-output)

(defvar *checks* 0)
(defvar *failures* 0)
(defvar *failed* nil)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok
    (incf *failures*)
    (push (list name detail) *failed*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail)))

(defun make-list-doc ()
  "顶层：正文 \"intro\"，接着三项 :list-item。"
  (let ((doc (eikonal.document:make-simple-document)))
    (eikonal.document:document-insert
     doc (eikonal.document:make-document-position 0 0)
     (list (eikonal.document:make-text-run "intro")
           (eikonal.document:make-block
            :list-item (list (eikonal.document:make-text-run "alpha beta")))
           (eikonal.document:make-block
            :list-item (list (eikonal.document:make-text-run "gamma")
                             (eikonal.document:make-inline-object :obj)
                             (eikonal.document:make-text-run "delta")))
           (eikonal.document:make-block
            :list-item (list (eikonal.document:make-text-run "epsilon")))))
    doc))

(defun shape (doc)
  "顶层节点的可比较形状：(:p \"text\") / (:item (\"text\" :obj ...))。"
  (loop for i below (eikonal.document:document-node-count doc)
        for node = (eikonal.document:document-node-at doc i)
        collect (if (eq (eikonal.document:node-kind node) :block)
                    (list :item
                          (loop for child in (eikonal.document:node-children node)
                                collect (cond ((eq (eikonal.document:node-kind child) :text)
                                               (eikonal.document:node-text child))
                                              ((eq (eikonal.document:node-kind child) :inline-object)
                                               :obj)
                                              (t (eikonal.document:node-kind child)))))
                    (list :p (if (eq (eikonal.document:node-kind node) :text)
                                 (eikonal.document:node-text node)
                                 (eikonal.document:node-kind node))))))

(defun apply-edit (doc edit)
  (destructuring-bind (range nodes caret-after) edit
    (eikonal.document:document-replace doc range nodes)
    caret-after))

(defun pos (doc path offset)
  (eikonal.document:document-position-from-path doc path offset))

(let ((doc (make-list-doc)))
  (let ((edit (eikonal.editor.surface::document-surface-list-item-split
               doc (pos doc (vector 1 0) 5))))
    (check "项内回车：光标在文字中间的拆项返回一次结构编辑" (not (null edit)))
    (apply-edit doc edit)
    (check "拆项后：前段留在原项，后段成为新项"
           (equal '((:p "intro")
                    (:item ("alpha"))
                    (:item (" beta"))
                    (:item ("gamma" :obj "delta"))
                    (:item ("epsilon")))
                  (shape doc))
           (format nil "shape=~s" (shape doc)))))

(let ((doc (make-list-doc)))
  (let ((edit (eikonal.editor.surface::document-surface-list-item-split
               doc (pos doc (vector 2 1) 0))))
    (check "行内对象处回车：返回结构编辑" (not (null edit)))
    (apply-edit doc edit)
    (check "行内对象处回车：对象及后面内容进入新项"
           (equal '((:p "intro")
                    (:item ("alpha beta"))
                    (:item ("gamma"))
                    (:item (:obj "delta"))
                    (:item ("epsilon")))
                  (shape doc))
           (format nil "shape=~s" (shape doc)))))

(let ((doc (make-list-doc)))
  (let ((edit (eikonal.editor.surface::document-surface-list-item-merge
               doc (pos doc (vector 2 0) 0))))
    (check "项首退格：返回一次结构编辑" (not (null edit)))
    (apply-edit doc edit)
    (check "项首退格：当前项并入上一项（相邻文字合成一条）"
           (equal '((:p "intro")
                    (:item ("alpha betagamma" :obj "delta"))
                    (:item ("epsilon")))
                  (shape doc))
           (format nil "shape=~s" (shape doc)))))

(let ((doc (make-list-doc)))
  (let ((edit (eikonal.editor.surface::document-surface-list-item-merge
               doc (pos doc (vector 1 0) 0))))
    (check "第一项项首退格：返回结构编辑" (not (null edit)))
    (apply-edit doc edit)
    (check "第一项项首退格：取消 item，内容提成正文"
           (equal '((:p "intro")
                    (:p "alpha beta")
                    (:item ("gamma" :obj "delta"))
                    (:item ("epsilon")))
                  (shape doc))
           (format nil "shape=~s" (shape doc)))))

(let ((doc (make-list-doc)))
  (check "项中间不是结构边界：回车/退格仍走普通文本编辑"
         (and (null (eikonal.editor.surface::document-surface-list-item-split
                     doc (pos doc (vector 0) 2)))
              (null (eikonal.editor.surface::document-surface-list-item-merge
                     doc (pos doc (vector 2 0) 3))))))

(format t "~&@@@ 检查 ~d 项，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(if (zerop *failures*)
    (progn (format t "~&@@@ LIST-ITEM-EDIT-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ LIST-ITEM-EDIT-FAILED~%") (uiop:quit 1)))
