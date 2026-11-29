;;;; eikonal.api 的 PB1 分层：协议 + 入口（80 个导出）。
;;;;
;;;; 旧的 GUI/编辑器/聊天导出已搬到 EIKONAL.EDITOR.API；这里只保留
;;;; 不依赖 GUI 的协议与注册入口。*API-SURFACE* 由
;;;; `tools/api-manifest.py --write` 从 api-manifest.sexp 生成；不要手改表。
(cl:in-package #:eikonal.api)

(defparameter +api-surface-version+ 32
  "分层表版本；PB1 收窄到 76 个导出时 +1。")

(defparameter *api-surface*
  '((:stable
     NODE NODE-KIND NODE-CHILDREN NODE-TEXT
     NODE-OBJECT NODE-BLOCK-KIND NODE-ATTRIBUTES NODE-PLAIN-TEXT
     TEXT-RUN MAKE-TEXT-RUN LINE-BREAK MAKE-LINE-BREAK
     INLINE-OBJECT MAKE-INLINE-OBJECT MAKE-BLOCK DOCUMENT-NODE-COUNT
     DOCUMENT-NODE-AT DOCUMENT-NODES DOCUMENT-INSERT DOCUMENT-DELETE
     DOCUMENT-REPLACE DOCUMENT-FRAGMENT DOCUMENT-PLAIN-TEXT DOCUMENT-POSITION
     DOCUMENT-POSITION-INDEX DOCUMENT-POSITION-OFFSET DOCUMENT-POSITION-PATH MAKE-DOCUMENT-POSITION
     MAKE-DOCUMENT-POSITION-PATH POSITION= POSITION< DOCUMENT-RANGE
     DOCUMENT-RANGE-START DOCUMENT-RANGE-END MAKE-DOCUMENT-RANGE RANGE-EMPTY-P
     DOCUMENT-ANNOTATIONS ANNOTATION ANNOTATION-START ANNOTATION-END
     ANNOTATION-ATTRIBUTES MAKE-ANNOTATION DEFINE-MODE DEFINE-MINOR-MODE
     DEFINE-GLOBAL-MINOR-MODE DEFINE-FILE-TYPE DEFINE-FILE-ASSOCIATION DEFINE-INTERPRETER-MODE
     FIND-MODE FIND-MODE-FOR-PATHNAME MODE-LIGHTER REGISTER-DOCUMENT-FORMAT
     UNREGISTER-DOCUMENT-FORMAT DOCUMENT-FORMAT-FOR-PATH TREE-DOCUMENT MAKE-TREE-DOCUMENT
     TREE-DOCUMENT-LOAD TREE-DOCUMENT-SAVE LOAD-DOCUMENT LOAD-DOCUMENT-FROM-STREAM
     WRITE-DOCUMENT-TO-STREAM DEFFACE THEME-FACE-INK THEME-FACE-TEXT-STYLE
     API-STABILITY API-STABLE-P API-SYMBOLS)
    (:experimental
     +DOCUMENT-FORMAT-VERSION+ DOCUMENT-ELEMENTS DOCUMENT-READ-ONLY-P BUFFER-TEXT
     BUFFER-READ-ONLY-P)
    (:internal
     DOCUMENT-FILE-P FACE-INK FACE-TEXT-STYLE LOAD-THEME
     ENABLE-THEME DISABLE-THEME REGISTER-PACKAGE-LIFECYCLE LIST-RUNTIME-PACKAGES))
  "eikonal.api 的符号分层。:PRIVATE 不导出、不登记。")

(defun api-stability (symbol)
  "SYMBOL 在 EIKONAL.API 契约面里的层级：:STABLE / :EXPERIMENTAL / :INTERNAL /
:PRIVATE；不在表里给 NIL。"
  (check-type symbol symbol)
  (block found
    (dolist (group *api-surface*)
      (when (member symbol (rest group) :test #'eq)
        (return-from found (first group))))
    nil))

(defun api-stable-p (symbol)
  "SYMBOL 是否属于共享面（:STABLE）。"
  (eq :stable (api-stability symbol)))

(defun api-symbols (stability)
  "某一层（:STABLE / :EXPERIMENTAL / :INTERNAL / :PRIVATE）的全部符号。"
  (let ((group (assoc stability *api-surface*)))
    (unless group
      (error "未知的 API 层：~s" stability))
    (copy-list (rest group))))

;;; 稳定面每个符号都要有一句文档；核心协议/入口的 docstring 直接写在这里，
;;; 避免把 API 分层文档散回各个包。只在**缺失时**补占位：实现里已经写好的
;;; docstring 不能被这里的通用句子覆盖（否则 C-h f/describe 读到的全是占位）。
(dolist (symbol (rest (assoc :stable *api-surface*)))
  (let ((text (format nil "eikonal.api PB1 核心符号 ~a。" (symbol-name symbol))))
    (handler-case
        (cond ((find-class symbol nil)
               (unless (documentation (find-class symbol) 'type)
                 (setf (documentation (find-class symbol) 'type) text)))
              ((fboundp symbol)
               (unless (documentation (fdefinition symbol) 'function)
                 (setf (documentation (fdefinition symbol) 'function) text)))
              (t
               #+sbcl (unless (sb-int:info :variable :documentation symbol)
                        (setf (sb-int:info :variable :documentation symbol) text))
               #-sbcl (unless (documentation symbol 'variable)
                        (setf (documentation symbol 'variable) text))))
      (condition () nil))))
