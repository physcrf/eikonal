;;; document 协议的最小回归集：改纯层时先跑它（`make test-fast`）。
;;;
;;; 这里只放**协议本身**的断言；集成行为（surface/CLIM/modeline）归门禁审计。
;;; 选的都是改 document/transaction 最容易碰坏的不变量：
;;;   * 一行一个 text-run + line-break，位置是 (节点下标, 偏移)；
;;;   * 编辑是一个事务：revision 只在提交时前进，edit-epoch 每次编辑就前进；
;;;   * 撤销/重做恢复正文；with-document-edit 的 document 形式只求值一次；
;;;   * fragment 按 range 切出纯文本。
(in-package #:eikonal.document.tests)
(in-suite :document)

(defun doc (text)
  (make-text-document text))

(defun plain (document)
  (document-plain-text document))

(defun pos (index &optional (offset 0))
  (make-document-position index offset))

(test text-document-shape
  (let ((document (doc (format nil "ab~%cd"))))
    (is (= 3 (document-node-count document)))
    (is (equal (format nil "ab~%cd") (plain document)))
    (is (= 3 (document-position-index (document-end-position document))))))

(test empty-block-and-leaf-paths
  ;; An empty block is still a container: #(0 0) is its end gap.  A text run is
  ;; a leaf, so the same path must be a boundary error.
  (let* ((empty (make-simple-document
                 :nodes (list (make-block :paragraph '()))))
         (position (document-position-from-path empty #(0 0))))
    (is (= 0 (document-position-index position)))
    (is (= 0 (document-position-offset position))))
  (let ((document (make-text-document "abc")))
    (signals document-boundary-error
      (document-position-from-path document #(0 0)))))

(test positions-and-ranges
  (let ((document (doc "abc")))
    (let ((start (pos 0 0))
          (middle (pos 0 1))
          (end (document-end-position document)))
      (is (position< start middle))
      (is (position< middle end))
      (is (= 1 (document-position-offset middle)))
      (is (range-empty-p (make-document-range middle middle)))
      (is (not (range-empty-p (make-document-range start middle)))))))

(test insert-and-delete
  ;; 这里只碰节点边界：追加到 end position，删除按整节点 range。run 内的
  ;; 任意偏移由 DOCUMENT-INSERT/-DELETE 自己拆 run（见 simple-document-edit.lisp）。
  (let ((document (doc "ac")))
    (document-insert document (document-end-position document)
                     (list (make-text-run "b")))
    (is (equal "acb" (plain document)))
    (document-delete document (make-document-range (pos 0 0) (pos 1 0)))
    (is (equal "b" (plain document)))))

(test fragment-plain-text
  ;; fragment 也按节点边界切：取 "ab" 那个 text-run，不含换行。
  (let* ((document (doc (format nil "ab~%cd")))
         (fragment (document-fragment
                    document
                    (make-document-range (pos 0 0) (pos 1 0)))))
    (is (equal "ab" (document-fragment-plain-text fragment)))))

(test transaction-commit-and-undo
  (let ((document (doc "a")))
    (let ((before (document-revision document)))
      (with-document-transaction (document)
        (document-insert document (document-end-position document)
                         (list (make-text-run "b")))
        ;; 事务内：revision 不动，edit-epoch 已经前进（版面缓存靠它）。
        (is (= before (document-revision document)))
        (is (= (1+ before) (document-edit-epoch document))))
      (is (= (1+ before) (document-revision document)))
      (is (equal "ab" (plain document)))
      (is (document-undo document))
      (is (equal "a" (plain document)))
      (is (document-redo document))
      (is (equal "ab" (plain document))))))

(test nested-block-paths-are-root-only-for-document-primitives
  ;; D3：路径可以指到块内（DOCUMENT-NODE-AT-PATH / 会话层用），但 document 的
  ;; 编辑、fragment、annotation 原语只接受根级边界；嵌套路径一律
  ;; DOCUMENT-BOUNDARY-ERROR，而不是半做一半。
  (let* ((document (make-simple-document
                    :nodes (list (make-block
                                  :quote
                                  (list (make-text-run "abc"))))))
         (start (make-document-position-path #(0 0) 0))
         (end (make-document-position-path #(0 0) 1)))
    (signals document-boundary-error
      (document-fragment document (make-document-range start end)))
    (signals document-boundary-error
      (document-add-annotation
       document (make-annotation start end (list :test t))))
    (signals document-boundary-error
      (document-insert document start (list (make-text-run "x"))))
    ;; 根级边界仍然可用。
    (is (equal "abc" (document-fragment-plain-text
                      (document-fragment
                       document
                       (make-document-range (make-document-position 0 0)
                                            (make-document-position 1 0))))))))

(test undo-merge-respects-owner
  ;; D1：同一文档上两个 pane session 的连续打字不能合并成一条撤销。
  (let ((document (doc "a")))
    (flet ((type-text (owner character)
             (call-with-document-command-transaction
              document
              (lambda ()
                (document-insert document (document-end-position document)
                                 (list (make-text-run character))))
              :amalgamate t :owner owner)))
      (type-text :pane-a "b")
      (type-text :pane-a "c")
      ;; 同一个 owner 的连续事务仍合并成一条（连续打字的常规行为）。
      (is (= 1 (document-undo-depth document)))
      (type-text :pane-b "d")
      ;; 换 owner：新的一条，不并进 A 的输入。
      (is (= 2 (document-undo-depth document)))
      (type-text :pane-a "e")
      (is (= 3 (document-undo-depth document)))
      (is (equal "abcde" (plain document)))
      (is (document-undo document))
      (is (equal "abcd" (plain document)))
      (is (document-undo document))
      (is (equal "abc" (plain document)))
      (is (document-undo document))
      (is (equal "a" (plain document))))))

(test with-document-edit-evaluates-form-once
  (let ((document (doc "a"))
        (evaluations 0))
    (with-document-edit ((progn (incf evaluations) document))
      (document-insert document (document-end-position document)
                         (list (make-text-run "b"))))
    (is (= 1 evaluations))
    (is (equal "ab" (plain document)))))

(test nested-transaction-joins
  (let ((document (doc "a")))
    (let ((before (document-revision document)))
      (with-document-transaction (document)
        (with-document-transaction (document)
          (document-insert document (document-end-position document)
                         (list (make-text-run "b")))))
      ;; 内层并进外层：只提交一次。
      (is (= (1+ before) (document-revision document)))
      (is (equal "ab" (plain document)))
      (is (document-undo document))
      (is (equal "a" (plain document))))))
