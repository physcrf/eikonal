;;; check-cross-block-replace.lisp --- 跨容器的 :REPLACE-TEXT 走删除计划 + 插入。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-cross-block-replace.lisp
;;;
;;; 以前 tree 的 :REPLACE-TEXT 对嵌套跨容器范围直接进 %TREE-BLOCK-EDIT，跨顶层块
;;; 时会被「跨块编辑未支持」拒绝。现在和 :DELETE-TEXT 共用范围计划，再在返回位置
;;; 插入替换节点；同一次会话事务，一次撤销即可还原。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(eikonal.base:define-mode probe-cross-block-replace-mode
    (:description "Probe cross-block replace" :lighter "CBR"))

(defmethod eikonal.base:mode-document-capabilities
    ((mode probe-cross-block-replace-mode))
  '(:text.edit :block.edit :block.list :block.heading))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name (and (not ok) detail))
  (finish-output)
  ok)

(defun text (string) (eikonal.document:make-text-run string))
(defun para (&rest nodes) (eikonal.document:make-block :paragraph (copy-list nodes)))
(defun heading (string level)
  (eikonal.document:make-block :heading (list (text string))
                               :attributes (list :level level)))
(defun item (&rest nodes) (eikonal.document:make-block :list-item (copy-list nodes)))
(defun pos (path offset)
  (eikonal.document:make-document-position-path (coerce path 'vector) offset))
(defun range (start end) (eikonal.document:make-document-range start end))

(defun shape (document)
  (loop for index below (eikonal.document:document-node-count document)
        for node = (eikonal.document:document-node-at document index)
        collect (if (eq (eikonal.document:node-kind node) :block)
                    (list :block
                          (eikonal.document:node-block-kind node)
                          (getf (eikonal.document:node-attributes node) :level)
                          (eikonal.document:node-plain-text node))
                    (list (eikonal.document:node-kind node)
                          (eikonal.document:node-plain-text node)))))

(defun make-session (document)
  (eikonal.base:make-document-session
   document :backend :tree :mode (eikonal.base:find-mode
                                  'probe-cross-block-replace-mode)))

(defun replace-in (nodes start end replacement)
  (let* ((document (eikonal.document:make-simple-document :nodes nodes))
         (before (shape document))
         (session (make-session document)))
    (eikonal.base:session-edit
     session :replace-text :range (range start end)
     :nodes (list (text replacement)))
    (values document session before)))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (para (text "alpha"))
                               (para (text "beta")))))
       (before (shape document))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :replace-text
   :range (range (pos #(0 0) 2) (pos #(1 0) 2))
   :nodes (list (text "XY")))
  (check "跨块替换：同类段落先合并再插入替换文字"
         (equal (shape document) '((:block :paragraph nil "alXYta")))
         (format nil "shape=~s" (shape document)))
  (check "跨块替换整次是一次撤销"
         (and (eikonal.base:session-undo session)
              (equal (shape document) before))
         (format nil "shape=~s" (shape document))))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (heading "Head" 1)
                               (para (text "beta")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :replace-text
   :range (range (pos #(0 0) 2) (pos #(1 0) 2))
   :nodes (list (text "XY")))
  (check "跨块替换：标题/段落不同类保留边界，替换文字接到前缀"
         (equal (shape document)
                '((:block :heading 1 "HeXY")
                  (:block :paragraph nil "ta")))
         (format nil "shape=~s" (shape document))))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (item (text "one")
                                     (para (text "two"))
                                     (para (text "three"))))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :replace-text
   :range (range (pos #(0 0) 1) (pos #(0 1 0) 1))
   :nodes (list (text "XY")))
  (check "同一个列表项内跨子容器替换"
         (equal (shape document)
                '((:block :list-item nil "oXYwothree")))
         (format nil "shape=~s" (shape document))))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (item (text "one")
                                     (para (text "two")))
                               (para (text "beta")))))
       (session (make-session document)))
  (eikonal.base:session-edit
   session :replace-text
   :range (range (pos #(0 0) 1) (pos #(1 0) 2))
   :nodes (list (text "XY")))
  (check "列表项内嵌块到后一段的跨顶层替换"
         (equal (shape document)
                '((:block :list-item nil "oXY")
                  (:block :paragraph nil "ta")))
         (format nil "shape=~s" (shape document))))

(format t "~&@@@ 跨块替换：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(format t "~&@@@ ~:[CROSS-BLOCK-REPLACE-FAILED~;CROSS-BLOCK-REPLACE-OK~]~%"
        (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
