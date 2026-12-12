;;; check-document-navigable.lisp --- FM2 S4a 探针：document 的 navigable 实现。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-document-navigable.lisp
;;;
;;; 纯层（不加载 CLIM）。检查 document 真的声明 :character/:word/:line/
;;; :paragraph 四个单位，text-cursor 的 cursor-move 在 document 上会动，
;;; 词/行/段的边界与 EMACS 风格一致，越界位置被夹取。
;;; 修前 document 的 navigable-capabilities 是 NIL、cursor-move 不动——这条
;;; 探针在旧代码上应当红。

(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

(defpackage #:document-navigable-probe
  (:use #:common-lisp)
  (:local-nicknames (#:doc #:eikonal.document))
  (:shadowing-import-from #:eikonal.focus #:space))
(in-package #:document-navigable-probe)

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun make-probe-document ()
  "两段：第一段两行（line-break），第二段一行。block 是根层段落。"
  (doc:make-simple-document
   :nodes (list (doc:make-block
                 :paragraph
                 (list (doc:make-text-run "one two")
                       (doc:make-line-break)
                       (doc:make-text-run "three four")))
                (doc:make-block
                 :paragraph
                 (list (doc:make-text-run "gamma delta"))))))

(defun position-node (document position)
  (doc:document-node-at-path document (doc:document-position-path position)))

(defun position-text (document position)
  (let ((node (position-node document position)))
    (and (typep node 'doc:text-run) (doc:node-text node))))

(defun position-offset (position)
  (doc:document-position-offset position))

(defun start-position (document)
  (eikonal.focus:navigable-default-position document))

(defun make-document-cursor (document &optional position)
  (make-instance 'eikonal.focus:text-cursor
                 :location (eikonal.focus:make-location
                            :navigable document
                            :position (or position (start-position document))
                            :revision (doc:document-revision document))))

(defun cursor-position (cursor)
  (eikonal.focus:location-position (eikonal.focus:cursor-location cursor)))

(defun move (cursor unit count &key (direction :next))
  (eikonal.focus:cursor-move
   cursor (eikonal.focus:make-move-operation
           :unit unit :direction direction :count count))
  (cursor-position cursor))

;;; ---------------------------------------------------------------------------
;;; 1. 能力 / 默认落点 / revision
;;; ---------------------------------------------------------------------------

(let* ((document (make-probe-document))
       (caps (eikonal.focus:navigable-capabilities document)))
  (check "document 声明 character/word/line/paragraph"
         (and (member :character caps)
              (member :word caps)
              (member :line caps)
              (member :paragraph caps))
         (format nil "~s" caps))
  (check "navigable-revision 跟 document-revision"
         (= (doc:document-revision document)
            (eikonal.focus:navigable-revision document)))
  (check "默认落点是文档开头"
         (doc:position-same-gap-p
          document (start-position document)
          (or (ignore-errors
                (doc:document-gap-next
                 document (doc:make-document-position 0 0)))
              (start-position document))))
  (check "默认落点合法"
         (doc:document-position-valid-p document (start-position document))))

;;; ---------------------------------------------------------------------------
;;; 2. character：cursor-move 真移动（修前不动）
;;; ---------------------------------------------------------------------------

(let* ((document (make-probe-document))
       (cursor (make-document-cursor document))
       (before (cursor-position cursor)))
  (let ((after (move cursor :character 1)))
    (check "character forward 离开原点"
           (not (doc:position= before after))
           (format nil "~s -> ~s" before after)))
  (let* ((document (make-probe-document))
         (cursor (make-document-cursor document))
         (positions (loop repeat 6
                          collect (move cursor :character 1))))
    (check "character forward 连续六步位置互不相同"
           (loop for (first second) on positions
                 while second
                 always (not (doc:position= first second))))
    ;; 往回走必须逐步回到原点。
    (let ((returned (loop repeat 6 collect (move cursor :character 1
                                                 :direction :prev))))
      (check "character backward 能走回原点"
             (doc:position-same-gap-p document (start-position document)
                                      (car (last returned)))
             (format nil "~s" (car (last returned)))))))

;;; ---------------------------------------------------------------------------
;;; 3. word：forward 到词尾，backward 到词首
;;; ---------------------------------------------------------------------------

(let* ((document (make-probe-document))
       (cursor (make-document-cursor document)))
  ;; 从 "one" 前面出发：M-f -> "one" 之后。
  (let ((position (move cursor :word 1)))
    (check "word forward 到第一个词尾"
           (and (equal "one two" (position-text document position))
                (= 3 (position-offset position)))
           (format nil "offset=~s text=~s"
                   (position-offset position) (position-text document position))))
  (let ((position (move cursor :word 1)))
    (check "再 word forward 到第二个词尾"
           (doc:position-same-gap-p
            document position
            (doc:make-document-position-path #(0 0) 7))
           (format nil "~s" position)))
  (let ((position (move cursor :word 1 :direction :prev)))
    (check "word backward 到第二个词首"
           (and (equal "one two" (position-text document position))
                (= 4 (position-offset position)))))
  (let ((position (move cursor :word 1 :direction :prev)))
    (check "再 word backward 到第一个词首"
           (and (equal "one two" (position-text document position))
                (= 0 (position-offset position)))))
  (let ((before (cursor-position cursor)))
    (check "开头 word backward 返回 NIL"
           (null (eikonal.focus:navigable-prev document before :word)))))

;;; ---------------------------------------------------------------------------
;;; 4. line：line-break 为行界
;;; ---------------------------------------------------------------------------

(let* ((document (make-probe-document))
       (cursor (make-document-cursor document)))
  (let ((position (move cursor :line 1)))
    (check "line forward 到下一行行首"
           (and (equal "three four" (position-text document position))
                (= 0 (position-offset position)))
           (format nil "offset=~s text=~s"
                   (position-offset position) (position-text document position))))
  (check "最后一行 line forward 返回 NIL"
         (null (eikonal.focus:navigable-next document (cursor-position cursor)
                                             :line)))
  (let ((position (move cursor :line 1 :direction :prev)))
    (check "line backward 回到第一行行首"
           (and (equal "one two" (position-text document position))
                (= 0 (position-offset position)))))
  (check "第一行 line backward 返回 NIL"
         (null (eikonal.focus:navigable-prev document (cursor-position cursor)
                                             :line))))

;;; ---------------------------------------------------------------------------
;;; 5. paragraph：根层 block
;;; ---------------------------------------------------------------------------

(let* ((document (make-probe-document))
       (cursor (make-document-cursor document)))
  (let ((position (move cursor :paragraph 1)))
    (check "paragraph forward 到第二段段首"
           (equal "gamma delta" (position-text document position))
           (format nil "text=~s" (position-text document position))))
  (check "最后一段 paragraph forward 返回 NIL"
         (null (eikonal.focus:navigable-next document (cursor-position cursor)
                                             :paragraph)))
  (let ((position (move cursor :paragraph 1 :direction :prev)))
    (check "paragraph backward 回到第一段段首"
           (equal "one two" (position-text document position))))
  (check "开头 paragraph backward 返回 NIL"
         (null (eikonal.focus:navigable-prev document (cursor-position cursor)
                                             :paragraph))))

;;; ---------------------------------------------------------------------------
;;; 6. 越界夹取 / 空文档 / focus-move 边界
;;; ---------------------------------------------------------------------------

(let* ((document (make-probe-document))
       (empty (doc:make-simple-document :nodes '()))
       (end (doc:make-document-position (doc:document-node-count document) 0)))
  (check "越界位置夹到合法位置"
         (doc:document-position-valid-p
          document
          (eikonal.focus:navigable-clamp-position document
                                                  (doc:make-document-position
                                                   999 999))))
  (check "空文档 clamp 到末尾"
         (doc:document-position-valid-p
          empty
          (eikonal.focus:navigable-clamp-position
           empty (doc:make-document-position 5 0))))
  (check "空文档没有 character 下一步"
         (null (eikonal.focus:navigable-next empty
                                             (start-position empty) :character)))
  ;; 默认 focus-move 在文档末尾给 :end。
  (let ((move (eikonal.focus:navigable-focus-move
               document (eikonal.focus:navigable-clamp-position document end)
               :forward :character)))
    (check "文档末尾 focus-move 给 :end"
           (eq :end (eikonal.focus:focus-move-boundary move)))))

;;; ---------------------------------------------------------------------------
;;; 7. 位置快照恢复
;;; ---------------------------------------------------------------------------

(let* ((document (make-probe-document))
       (position (eikonal.focus:navigable-clamp-position
                  document (doc:make-document-position 0 2)))
       (state (eikonal.focus:navigable-focus-state document position)))
  (multiple-value-bind (restored new-state)
      (eikonal.focus:navigable-restore-focus-state document state)
    (declare (ignore new-state))
    (check "navigable-focus-state 可恢复"
           (doc:position= position restored)))
  (check "失效快照返回 NIL"
         (null (eikonal.focus:navigable-restore-focus-state
                document (doc:make-document-position 999 0)))))

;;; ---------------------------------------------------------------------------
;;; 8. 汇总
;;; ---------------------------------------------------------------------------

(format t "~&@@@ document navigable 探针：检查数 = ~d，失败数 = ~d~%"
        *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ DOCUMENT-NAVIGABLE-OK~%")
           (uiop:quit 0))
    (progn (format t "~&@@@ DOCUMENT-NAVIGABLE-FAILED~%")
           (uiop:quit 1)))
