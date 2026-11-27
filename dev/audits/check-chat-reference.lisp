;;; 审计：把编辑区光标/选区引用到聊天输入框。
;;;
;;;   sbcl --non-interactive --load dev/audits/check-chat-reference.lisp
;;;
;;; 只验不依赖窗口的那一半：引用文本的路径/行:列/文档位置、当前行原文、选区范围，
;;; 以及命令确实登记成 M-x 可见、审批 never。输入框追加本身在命令路径上，用真实窗口
;;; 验收（见文档 chat.md §4.3）。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defun position-at (document flat)
  (eikonal.editor.base::document-surface-position-from-flat document flat))

(let* ((page (eikonal.base:document "alpha" :line "beta" :line "gamma"))
       (document (eikonal.base:document-from-page page))
       (page-plist '(:name "test.lisp" :path "/tmp/test.lisp"
                     :kind :buffer :format "lisp" :modified nil))
       (caret (position-at document 6))
       (reference (eikonal.editor.base::chat-reference-text
                   document caret :page page-plist)))
  (check "引用带完整路径和 buffer 类型"
         (and (search "@\/tmp\/test.lisp (buffer)" reference)
              (search "2:1" reference))
         reference)
  (check "引用带文档位置 [index, offset]"
         (search "[2, 0]" reference)
         reference)
  (check "引用贴当前行原文"
         (search "> beta" reference)
         reference)
  (let* ((start (position-at document 6))
         (end (position-at document 10))
         (range (eikonal.document:make-document-range start end))
         (selected (eikonal.editor.base::chat-reference-text
                    document caret :page page-plist :selection range)))
    (check "选区引用带起止位置"
           (search "selection [2, 0]-[3, 0]" selected)
           selected)
    (check "选区引用贴选区原文"
           (search "> beta" selected)
           selected))
  (let* ((tree-page (eikonal.base:document "x" :line "y"))
         (tree-doc (eikonal.base:document-from-page tree-page))
         (tree-text (eikonal.editor.base::chat-reference-text
                     tree-doc (position-at tree-doc 0)
                     :page (list :name "note.eikon" :path "/tmp/note.eikon"
                                 :kind :document))))
    (check "tree 页面引用不写文本行号、写 document 位置"
           (and (search "@\/tmp\/note.eikon (document) [0, 0]" tree-text)
                (not (search " 1:1" tree-text)))
           tree-text)))

(let ((buffer (eikonal.base:make-text-buffer-from-string "draft")))
  (eikonal.editor.base::chat-input-append-text buffer "@ref [0, 0]" nil)
  (check "追加到非空草稿：空行分隔、末尾空行"
         (string= "draft

@ref [0, 0]

" (eikonal.base:buffer-text buffer))
         (format nil "~s" (eikonal.base:buffer-text buffer))))
(let ((buffer (eikonal.base:make-text-buffer-from-string "")))
  (eikonal.editor.base::chat-input-append-text buffer "@ref [0, 0]" nil)
  (check "追加到空输入框：不补前导空行"
         (string= "@ref [0, 0]

" (eikonal.base:buffer-text buffer))
         (format nil "~s" (eikonal.base:buffer-text buffer))))

(defun reference-gesture (character)
  "Resolve a control+CHARACTER gesture through the global table."
  (let* ((event (make-instance 'eikonal.clim:key-press-event
                               :sheet nil :x 0 :y 0
                               :modifier-state eikonal.clim.internals::+control-key+
                               :key-name :ignore :key-character character))
         (item (eikonal.esclados.command-processor::find-gestures-with-inheritance
                (list event) 'eikonal.editor.base::global-table)))
    (and item (first (eikonal.clim:command-menu-item-value item)))))

(dolist (character '(#\. #\,))
  (let ((name (reference-gesture character)))
    (check (format nil "C-~c 解析到 chat-reference-point" character)
           (eq name 'eikonal.editor.base::chat-reference-point)
           (format nil "~s" name))))

(let* ((event (make-instance 'eikonal.clim:key-press-event
                              :sheet nil :x 0 :y 0
                              :modifier-state (logior eikonal.clim.internals::+meta-key+
                                                      eikonal.clim.internals::+shift-key+)
                              :key-name (intern "." :keyword)
                              :key-character #\>)))
  (check "M-Shift-. 显示为 M->，不是 M-."
         (string= "M->" (eikonal.esclados.utils:gesture-name event))
         (format nil "~s" (eikonal.esclados.utils:gesture-name event))))

(check "命令是 M-x 可见的用户命令"
       (eikonal.editor.base:command-visible-p
        'eikonal.editor.base::chat-reference-point)
       (format nil "~s" (eikonal.editor.base:command-visible-p
                         'eikonal.editor.base::chat-reference-point)))

(let ((metadata (eikonal.editor.base:command-metadata
                 'eikonal.editor.base::chat-reference-point)))
  (check "命令审批策略是 never"
         (eq (getf metadata :approval) :never)
         (format nil "~s" metadata)))

(unless (report-audit :label "chat reference")
  (uiop:quit 1))
(format t "~&@@@ CHAT-REFERENCE-OK~%")
(finish-output)
