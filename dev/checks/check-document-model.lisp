;;; 审计：document 协议（documentation/document-model.md 的 Phase 0）。
;;;
;;; 验的是新加的那一层，不碰窗口：
;;;
;;;   * 节点：TEXT-RUN / LINE-BREAK / INLINE-OBJECT / BLOCK 的 kind、内容、属性、
;;;     结构相等与 NODE-WITH-ATTRIBUTES 的不可变性；
;;;   * 位置与区间：位置是「节点索引 + run 内偏移」的**缝隙**，位置与区间在
;;;     插入/删除之后的平移；
;;;   * SIMPLE-DOCUMENT：整节点与 run 内插入/删除/替换（document 层拆 run）、
;;;     注解随编辑平移、revision 与变更监听者、越界位置报错；
;;;   * FRAGMENT：按区间切片（首尾 run 裁剪）、注解裁剪并重定基到片段原点、
;;;     快照不受原文档后续编辑影响、拼接（连续 kill 的单位）；
;;;   * 缓冲区适配：Cluffer 缓冲区投影成节点序列（行内对象 = 一个节点）、
;;;     (行,列) 与 document position 双向往返、装饰变成注解、旧编辑路径的改动
;;;     立刻可见；节点与注解都可以从 document 侧写（缓冲区就是可写的 text 后端）；
;;;   * `.eikon` 页面元素到节点的桥（MAKE-NODE-FROM-ELEMENT / DOCUMENT-FROM-ELEMENTS）。
;;;
;;;   sbcl --non-interactive --load check-document-model.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.base" :silent t))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun pos (index &optional (offset 0))
  (eikonal.document:make-document-position index offset))

(defun rng (start end)
  (eikonal.document:make-document-range start end))

(defun kinds-of (document)
  (mapcar #'eikonal.document:node-kind
          (eikonal.document:document-nodes document)))

(defun plain-of (document)
  (eikonal.document:document-plain-text document))

(defun annotation-at (document)
  (first (eikonal.document:document-annotations document)))

(defun simple-history-depth (document)
  "DOCUMENT 的 (undo 深度, redo 深度)；边界回归直接看栈，避免用行为反推。"
  (values (length (eikonal.document::%simple-undo-stack document))
          (length (eikonal.document::%simple-redo-stack document))))

(defun buffer-history-depth (buffer)
  (values (length (eikonal.document::%simple-undo-stack buffer))
          (length (eikonal.document::%simple-redo-stack buffer))))

(defun boundary-error-p (thunk)
  "THUNK 是否报了 DOCUMENT-BOUNDARY-ERROR。"
  (handler-case
      (progn (funcall thunk) nil)
    (eikonal.document:document-boundary-error () t)))

(defun immutable-error-p (thunk)
  "THUNK 是否报了 DOCUMENT-IMMUTABLE-ERROR。"
  (handler-case
      (progn (funcall thunk) nil)
    (eikonal.document:document-immutable-error () t)))

(defun make-buffer (&optional (text ""))
  (let* ((buffer (eikonal.base:make-text-buffer-from-string text))
         (point (eikonal.text.editing:point buffer)))
    (eikonal.text.editing:move-cursor-to-line
     point (1- (eikonal.text.editing:buffer-line-count buffer)) :end)
    (eikonal.document:document-clear-undo-history buffer)
    buffer))

(defun move-point (buffer line column)
  (eikonal.text.editing:move-cursor-to-line
   (eikonal.text.editing:point buffer) line column)
  buffer)

;;; ---------------------------------------------------------------------------
;;; 1. 节点
;;; ---------------------------------------------------------------------------

(let* ((run (eikonal.document:make-text-run "abc" :attributes '(:ink :red)))
       (break (eikonal.document:make-line-break))
       (object (eikonal.document:make-inline-object 42))
       (block (eikonal.document:make-block :quote (list run break))))
  (check "文本 run 的 kind 是 :TEXT"
         (eq (eikonal.document:node-kind run) :text))
  (check "文本 run 的 text 与 plain-text 一致"
         (string= (eikonal.document:node-text run) "abc")
         (eikonal.document:node-plain-text run))
  (check "文本 run 的 attributes 原样保留"
         (equal (eikonal.document:node-attributes run) '(:ink :red)))
  (check "文本 run 没有子节点"
         (null (eikonal.document:node-children run)))

  (check "line-break 的 kind 是 :LINE-BREAK"
         (eq (eikonal.document:node-kind break) :line-break))
  (check "line-break 的 plain-text 是一个换行"
         (string= (eikonal.document:node-plain-text break)
                  (string #\Newline)))
  (check "line-break 没有子节点"
         (null (eikonal.document:node-children break)))

  (check "inline-object 的 kind 是 :INLINE-OBJECT"
         (eq (eikonal.document:node-kind object) :inline-object))
  (check "inline-object 保留对象身份"
         (eq (eikonal.document:node-object object) 42)
         (eikonal.document:node-object object))
  (check "inline-object 的 plain-text 是空串"
         (string= (eikonal.document:node-plain-text object) ""))

  (check "block 的 kind 与 block-kind"
         (and (eq (eikonal.document:node-kind block) :block)
              (eq (eikonal.document:node-block-kind block) :quote)))
  (check "block 的 plain-text 拼接子节点"
         (string= (eikonal.document:node-plain-text block)
                  (format nil "abc~%")))

  (check "node-equal：同 kind 同内容相等"
         (eikonal.document:node-equal
          run (eikonal.document:make-text-run "abc" :attributes '(:ink :red))))
  (check "node-equal：文本不同不相等"
         (not (eikonal.document:node-equal
               run (eikonal.document:make-text-run "abd" :attributes '(:ink :red)))))
  (check "node-equal：属性不同不相等"
         (not (eikonal.document:node-equal run (eikonal.document:make-text-run "abc"))))
  (check "node-equal：对象不同不相等"
         (not (eikonal.document:node-equal
               object (eikonal.document:make-inline-object 43))))
  (check "node-equal：block 逐个子节点比"
         (eikonal.document:node-equal
          block (eikonal.document:make-block
                 :quote
                 (list (eikonal.document:make-text-run "abc" :attributes '(:ink :red))
                       (eikonal.document:make-line-break)))))
  (let ((copy (eikonal.document:node-with-attributes run '(:ink :blue))))
    (check "node-with-attributes 换掉属性并保留正文"
           (and (equal (eikonal.document:node-attributes copy) '(:ink :blue))
                (string= (eikonal.document:node-text copy) "abc")))
    (check "node-with-attributes 不改原节点"
           (equal (eikonal.document:node-attributes run) '(:ink :red)))))

;;; ---------------------------------------------------------------------------
;;; 2. 位置与区间的平移
;;; ---------------------------------------------------------------------------

(let ((a (pos 1 2))
      (b (pos 1 5))
      (c (pos 2 0)))
  (check "position= 同索引同偏移"
         (eikonal.document:position= a (pos 1 2)))
  (check "position= 不同偏移不相等"
         (not (eikonal.document:position= a b)))
  (check "position< 同索引先比偏移"
         (and (eikonal.document:position< a b)
              (eikonal.document:position< b c)))
  (check "position< 方向反了就不成立"
         (not (eikonal.document:position< c a)))
  (check "position<= 把相等也算上"
         (and (eikonal.document:position<= a a)
              (eikonal.document:position<= a b))))

(let ((insertion (pos 2 0)))
  (check "插入点之前的位置不动"
         (eikonal.document:position=
          (eikonal.document:map-position-after-insertion (pos 1 3) insertion 2)
          (pos 1 3)))
  (check "插入点之后的位置后移插入的节点数"
         (eikonal.document:position=
          (eikonal.document:map-position-after-insertion (pos 4 1) insertion 2)
          (pos 6 1)))
  (check "插入点本身默认后移（ADVANCE 缺省为真）"
         (eikonal.document:position=
          (eikonal.document:map-position-after-insertion insertion insertion 2)
          (pos 4 0)))
  (check "插入点 ADVANCE NIL 时留在原地"
         (eikonal.document:position=
          (eikonal.document:map-position-after-insertion insertion insertion 2
                                                            :advance nil)
          insertion))
  (check "同一节点内偏移大于 0 的位置后移"
         (eikonal.document:position=
          (eikonal.document:map-position-after-insertion (pos 2 3) insertion 2)
          (pos 4 3))))

(let ((deleted (rng (pos 2 0) (pos 5 0))))
  (check "删除区间之前的位置不动"
         (eikonal.document:position=
          (eikonal.document:map-position-after-deletion (pos 1 2) deleted)
          (pos 1 2)))
  (check "删除区间内的位置塌到区间起点"
         (eikonal.document:position=
          (eikonal.document:map-position-after-deletion (pos 3 1) deleted)
          (pos 2 0)))
  (check "删除区间之后的位置前移删除的节点数"
         (eikonal.document:position=
          (eikonal.document:map-position-after-deletion (pos 6 0) deleted)
          (pos 3 0)))
  (check "空区间：range-empty-p 为真"
         (eikonal.document:range-empty-p (rng (pos 2 0) (pos 2 0))))
  (check "有内容的区间：range-empty-p 为假"
         (not (eikonal.document:range-empty-p deleted)))
  (check "区间经插入映射：端点一留在插入前、一端越过去"
         (let ((mapped (eikonal.document:map-range-after-insertion
                        (rng (pos 2 0) (pos 4 0)) (pos 2 0) 1)))
           (and (eikonal.document:position= (eikonal.document:document-range-start mapped)
                                            (pos 2 0))
                (eikonal.document:position= (eikonal.document:document-range-end mapped)
                                            (pos 5 0)))))
  (check "区间经删除映射：两端都按删除收缩"
         (let ((mapped (eikonal.document:map-range-after-deletion
                        (rng (pos 2 0) (pos 4 0)) deleted)))
           (and (eikonal.document:position= (eikonal.document:document-range-start mapped)
                                            (pos 2 0))
                (eikonal.document:position= (eikonal.document:document-range-end mapped)
                                            (pos 2 0))))))

;;; ---------------------------------------------------------------------------
;;; 3. SIMPLE-DOCUMENT：插入 / 删除 / 替换
;;; ---------------------------------------------------------------------------

(let ((document (eikonal.document:make-text-document (format nil "ab~%cd"))))
  (check "文本文档的节点是 run / break / run"
         (equal (kinds-of document) '(:text :line-break :text))
         (kinds-of document))
  (check "文本文档的纯文本"
         (string= (plain-of document) (format nil "ab~%cd")))
  (check "文本文档的字符数"
         (= (eikonal.document:document-character-count document) 5))
  (check "新建文档的 revision 是 0"
         (zerop (eikonal.document:document-revision document)))
  (check "文档末尾的位置是（节点数, 0）"
         (eikonal.document:position=
          (eikonal.document:document-end-position document) (pos 3 0)))
  (check "document-node-at 越界报边界错误"
         (boundary-error-p (lambda ()
                             (eikonal.document:document-node-at document 3)))))

(check "空文本没有节点（空 run 没有内部缝隙）"
       (zerop (eikonal.document:document-node-count
               (eikonal.document:make-text-document ""))))
(check "结尾换行仍是一个 line-break"
       (equal (kinds-of (eikonal.document:make-text-document (format nil "ab~%")))
              '(:text :line-break)))

(let* ((document (eikonal.document:document-from-elements (list "a" "b")))
       (calls 0)
       (listener (lambda (changed)
                   (declare (ignore changed))
                   (incf calls))))
  (eikonal.document:document-add-change-listener document listener)
  (let ((after (eikonal.document:document-insert
                document (pos 1 0)
                (list (eikonal.document:make-text-run "X")))))
    (check "insert 回答插入之后的位置"
           (eikonal.document:position= after (pos 2 0))
           after)
    (check "insert 之后正文"
           (string= (plain-of document) "aXb"))
    (check "insert 之后节点数"
           (= (eikonal.document:document-node-count document) 3))
    (check "insert 之后 revision 前进"
           (= (eikonal.document:document-revision document) 1))
    (check "insert 通知了变更监听者" (= calls 1)))
  (eikonal.document:document-remove-change-listener document listener)
  (eikonal.document:document-insert document (pos 0 0)
                                    (list (eikonal.document:make-text-run "Z")))
  (check "移除监听者后不再通知" (= calls 1))
  ;; 2026-11-19：SIMPLE-DOCUMENT 现在接受 run 内部的位置，与 TEXT-DOCUMENT
  ;; 同一份契约；越界才报边界错误。2026-12-04（O1）：普通纯文字插入原地合并回
  ;; 同一个 run，节点数不变；带属性/行内对象仍拆 prefix + 新节点 + suffix。
  (check "run 内普通文字插入原地合并、不增节点"
         (let* ((split (eikonal.document:document-from-elements (list "ab")))
                (after (eikonal.document:document-insert
                        split (pos 0 1)
                        (list (eikonal.document:make-text-run "!")))))
           (and (eikonal.document:position= after (pos 0 2))
                (string= (plain-of split) "a!b")
                (= (eikonal.document:document-node-count split) 1))))
  (check "run 内带插入属性的文字仍拆成 prefix + 新节点 + suffix"
         (let* ((split (eikonal.document:document-from-elements (list "ab")))
                (after (eikonal.document:document-insert
                        split (pos 0 1)
                        (list (eikonal.document:make-text-run
                               "!" :attributes '(:weight :bold))))))
           (and (eikonal.document:position= after (pos 2 0))
                (string= (plain-of split) "a!b")
                (= (eikonal.document:document-node-count split) 3))))
  (check "run 内插入行内对象仍拆开"
         (let* ((split (eikonal.document:document-from-elements (list "ab")))
                (after (eikonal.document:document-insert
                        split (pos 0 1)
                        (list (eikonal.document:make-inline-object 42)))))
           (and (eikonal.document:position= after (pos 2 0))
                (= (eikonal.document:document-node-count split) 3))))
  (check "run 内越界位置仍然报边界错误"
         (boundary-error-p (lambda ()
                             (eikonal.document:document-insert
                              (eikonal.document:document-from-elements (list "ab"))
                              (pos 0 5)
                              (list (eikonal.document:make-text-run "!"))))))
  (check "插入空节点表是合法的空操作"
         (progn (eikonal.document:document-insert document (pos 0 0) '())
                (= (eikonal.document:document-node-count document) 4))))

;;; 倒置区间：同一 run 内 start-offset > end-offset 必须拒绝。
;;; 2026-11-20 开放 run 内位置后，只比较 index 会把中间那段复制一遍
;;; （"abcdef" 删 (0,3)..(0,0) 得到 "abcabcdef"），这是静默数据损坏。
(let ((document (eikonal.document:document-from-elements (list "abcdef"))))
  (check "run 内倒置删除区间报边界错误"
         (boundary-error-p
          (lambda ()
            (eikonal.document:document-delete
             document
             (eikonal.document:make-document-range (pos 0 3) (pos 0 0))))))
  (check "倒置删除被拒绝后正文不变"
         (string= (plain-of document) "abcdef")))
(let ((document (eikonal.document:document-from-elements (list "abcdef"))))
  (check "run 内倒置替换区间报边界错误"
         (boundary-error-p
          (lambda ()
            (eikonal.document:document-replace
             document
             (eikonal.document:make-document-range (pos 0 3) (pos 0 0))
             (list (eikonal.document:make-text-run "X"))))))
  (check "倒置替换被拒绝后正文不变"
         (string= (plain-of document) "abcdef")))

;;; 注解跟着编辑走。

;;; 2026-11-19：run 内部的编辑（不再由 session 拆 run）也要保住跨 run 的注解。

(let* ((document (eikonal.document:document-from-elements (list "abcdef")))
       (annotation (eikonal.document:make-annotation
                    (pos 0 1) (pos 0 4) '(:ink :red))))
  (eikonal.document:document-add-annotation document annotation)
  (eikonal.document:document-insert document (pos 0 2)
                                    (list (eikonal.document:make-text-run "XY")))
  (let ((moved (annotation-at document)))
    (check "run 内插入：起点不动"
           (eikonal.document:position= (eikonal.document:annotation-start moved)
                                       (pos 0 1)))
    ;; 普通文字原地合并："abXYcdef" 里原终点（offset 4）仍在 "c" 之后、"d" 之前，
    ;; 只是坐标随插入内容后移 2（O1，2026-12-04）。
    (check "run 内插入：终点随合并后的 run 后移"
           (eikonal.document:position= (eikonal.document:annotation-end moved)
                                       (pos 0 6)))
    (check "run 内插入：注解属性保留"
           (equal (eikonal.document:annotation-attributes moved) '(:ink :red)))))

;;; run 内删除：同一份契约（插完之后 run 已被拆开，删除单独用一份新文档验）。

(let* ((document (eikonal.document:document-from-elements (list "abcdef")))
       (annotation (eikonal.document:make-annotation
                    (pos 0 1) (pos 0 4) '(:ink :red))))
  (eikonal.document:document-add-annotation document annotation)
  (eikonal.document:document-delete
   document
   (eikonal.document:make-document-range (pos 0 2) (pos 0 3)))
  (let ((shrunk (annotation-at document)))
    (check "run 内删除：正文少一个字符"
           (string= (plain-of document) "abdef"))
    (check "run 内删除：起点不动"
           (eikonal.document:position= (eikonal.document:annotation-start shrunk)
                                       (pos 0 1)))
    (check "run 内删除：终点前移"
           (eikonal.document:position= (eikonal.document:annotation-end shrunk)
                                       (pos 0 3)))))

(let* ((document (eikonal.document:document-from-elements
                  (list "ab" :line "cd")))
       (annotation (eikonal.document:make-annotation
                    (pos 0 1) (pos 2 1) '(:ink :red))))
  (eikonal.document:document-add-annotation document annotation)
  (eikonal.document:document-insert document (pos 1 0)
                                    (list (eikonal.document:make-text-run "X")))
  (let ((moved (annotation-at document)))
    (check "在注解区间内部插入：起点不动"
           (eikonal.document:position= (eikonal.document:annotation-start moved)
                                       (pos 0 1)))
    (check "在注解区间内部插入：终点后移"
           (eikonal.document:position= (eikonal.document:annotation-end moved)
                                       (pos 3 1)))
    (check "注解平移保留属性"
           (equal (eikonal.document:annotation-attributes moved) '(:ink :red)))))

(let* ((document (eikonal.document:make-text-document "ab"))
       (annotation (eikonal.document:make-annotation
                    (pos 0 1) (pos 1 0) '(:ink :red))))
  (eikonal.document:document-add-annotation document annotation)
  (eikonal.document:document-insert document (pos 0 0)
                                    (list (eikonal.document:make-text-run "X")))
  (let ((moved (annotation-at document)))
    (check "在注解起点插入：新节点落在注解外"
           (eikonal.document:position= (eikonal.document:annotation-start moved)
                                       (pos 1 1)))
    (check "在注解起点插入：终点同幅度后移"
           (eikonal.document:position= (eikonal.document:annotation-end moved)
                                       (pos 2 0))))
  (eikonal.document:document-insert document (pos 2 0)
                                    (list (eikonal.document:make-text-run "Y")))
  (check "在注解终点插入：新节点落在注解外"
         (eikonal.document:position= (eikonal.document:annotation-end
                                      (annotation-at document))
                                     (pos 2 0))))

(let* ((document (eikonal.document:document-from-elements
                  (list "ab" :line "cd")))
       (annotation (eikonal.document:make-annotation
                    (pos 0 1) (pos 2 1) '(:ink :red))))
  (eikonal.document:document-add-annotation document annotation)
  (eikonal.document:document-delete document (rng (pos 1 0) (pos 2 0)))
  (check "删除两个注解区间之间的节点：正文接起来"
         (string= (plain-of document) "abcd"))
  (let ((moved (annotation-at document)))
    (check "删除后注解起点不动"
           (eikonal.document:position= (eikonal.document:annotation-start moved)
                                       (pos 0 1)))
    (check "删除后注解终点前移"
           (eikonal.document:position= (eikonal.document:annotation-end moved)
                                       (pos 1 1)))))

(let* ((document (eikonal.document:make-simple-document
                  :nodes (list (eikonal.document:make-text-run "a")
                               (eikonal.document:make-text-run "b"))))
       (annotation (eikonal.document:make-annotation
                    (pos 0 0) (pos 1 0) '(:ink :red))))
  (eikonal.document:document-add-annotation document annotation)
  (eikonal.document:document-delete document (rng (pos 0 0) (pos 1 0)))
  (check "删光注解覆盖的内容后注解消失"
         (null (eikonal.document:document-annotations document))))

(let* ((document (eikonal.document:document-from-elements
                  (list "ab" :line "cd")))
       (annotation (eikonal.document:make-annotation
                    (pos 0 1) (pos 2 1) '(:ink :red))))
  (eikonal.document:document-add-annotation document annotation)
  (eikonal.document:document-replace document (rng (pos 1 0) (pos 2 0))
                                     (list (eikonal.document:make-text-run "XY")))
  (check "replace 之后正文"
         (string= (plain-of document) "abXYcd"))
  (let ((moved (annotation-at document)))
    (check "replace 后注解仍然覆盖原来的文字与替换内容"
           (and (eikonal.document:position= (eikonal.document:annotation-start moved)
                                            (pos 0 1))
                (eikonal.document:position= (eikonal.document:annotation-end moved)
                                            (pos 2 1)))))
  (check "replace 的返回值是替换内容之后的位置"
         (eikonal.document:position=
          (eikonal.document:document-replace document (rng (pos 0 0) (pos 1 0))
                                             (list (eikonal.document:make-text-run "q")))
          (pos 1 0)))
  (check "删除倒置的区间报边界错误"
         (boundary-error-p
          (lambda () (eikonal.document:document-delete
                      document (rng (pos 3 0) (pos 1 0)))))))

;;; ---------------------------------------------------------------------------
;;; 4. FRAGMENT：切片、注解重定基、快照、拼接
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.document:document-from-elements
                  (list "ab" :line "cd")))
       (fragment (eikonal.document:document-fragment
                  document (rng (pos 0 1) (pos 2 1)))))
  (check "跨行切片：首尾 run 都被裁掉"
         (equal (mapcar #'eikonal.document:node-kind
                        (eikonal.document:document-fragment-nodes fragment))
                '(:text :line-break :text)))
  (check "跨行切片的纯文本"
         (string= (eikonal.document:document-fragment-plain-text fragment)
                  (format nil "b~%c")))
  (check "跨行切片的节点数与字符数"
         (and (= (eikonal.document:fragment-node-count fragment) 3)
              (= (eikonal.document:fragment-character-count fragment) 3)))
  (check "切片是非空片段"
         (not (eikonal.document:fragment-empty-p fragment)))
  (check "整篇片段等于文档纯文本"
         (string= (eikonal.document:document-fragment-plain-text
                   (eikonal.document:document-fragment document))
                  (format nil "ab~%cd")))
  (check "空区间的片段是空片段"
         (eikonal.document:fragment-empty-p
          (eikonal.document:document-fragment document (rng (pos 0 1) (pos 0 1)))))
  (eikonal.document:document-insert document (pos 0 0)
                                    (list (eikonal.document:make-text-run "Z")))
  (check "片段是快照：改原文档不影响它"
         (string= (eikonal.document:document-fragment-plain-text fragment)
                  (format nil "b~%c"))))

(let* ((document (eikonal.document:document-from-elements
                  (list "ab" :line "cd")))
       (annotation (eikonal.document:make-annotation
                    (pos 0 0) (pos 3 0) '(:text-style :bold))))
  (eikonal.document:document-add-annotation document annotation)
  (let ((fragment (eikonal.document:document-fragment
                   document (rng (pos 0 1) (pos 2 1)))))
    (check "片段带上落在它里面的注解"
           (= (length (eikonal.document:document-fragment-annotations fragment)) 1))
    (let ((trimmed (first (eikonal.document:document-fragment-annotations fragment))))
      (check "片段里的注解起点重定基到原点"
             (eikonal.document:position=
              (eikonal.document:annotation-start trimmed) (pos 0 0)))
      (check "片段里的注解终点被裁到片段末尾并重定基"
             (eikonal.document:position=
              (eikonal.document:annotation-end trimmed) (pos 2 1)))
      (check "片段里的注解保留属性"
             (equal (eikonal.document:annotation-attributes trimmed)
                    '(:text-style :bold))))))

(let* ((document (eikonal.document:document-from-elements
                  (list "ab" :line "cd")))
       (annotation (eikonal.document:make-annotation
                    (pos 2 0) (pos 3 0) '(:ink :red))))
  (eikonal.document:document-add-annotation document annotation)
  (check "不覆盖片段的注解不会跟过来"
         (null (eikonal.document:document-fragment-annotations
                (eikonal.document:document-fragment
                 document (rng (pos 0 0) (pos 1 0)))))))

(let* ((first-document (eikonal.document:make-text-document "ab"))
       (second-document (eikonal.document:make-text-document "cd"))
       (first-fragment (eikonal.document:document-fragment first-document))
       (second-fragment (eikonal.document:document-fragment second-document))
       (joined (eikonal.document:fragment-concatenate
                first-fragment second-fragment)))
  (check "拼接片段的纯文本"
         (string= (eikonal.document:document-fragment-plain-text joined) "abcd"))
  (check "拼接片段的节点数与字符数"
         (and (= (eikonal.document:fragment-node-count joined) 2)
              (= (eikonal.document:fragment-character-count joined) 4))))

(let* ((first-document (eikonal.document:make-text-document "ab"))
       (second-document (eikonal.document:make-text-document "cd"))
       (annotation (eikonal.document:make-annotation
                    (pos 0 0) (pos 1 0) '(:ink :blue))))
  (eikonal.document:document-add-annotation second-document annotation)
  (let* ((joined (eikonal.document:fragment-concatenate
                  (eikonal.document:document-fragment first-document)
                  (eikonal.document:document-fragment second-document)))
         (shifted (first (eikonal.document:document-fragment-annotations joined))))
    (check "拼接时后一个片段的注解按节点数平移"
           (and (eikonal.document:position=
                 (eikonal.document:annotation-start shifted) (pos 1 0))
                (eikonal.document:position=
                 (eikonal.document:annotation-end shifted) (pos 2 0))))))

;;; ---------------------------------------------------------------------------
;;; 5. 缓冲区适配：节点、位置、注解、只读
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer (format nil "abc~%def"))))
  (check "缓冲区节点：行内容 + 行间断行"
         (= (eikonal.document:document-node-count buffer) 3))
  (check "缓冲区节点 kind"
         (equal (kinds-of buffer) '(:text :line-break :text)))
  (check "缓冲区纯文本"
         (string= (plain-of buffer) (format nil "abc~%def")))
  (check "缓冲区字符数"
         (= (eikonal.document:document-character-count buffer) 7))
  (check "缓冲区第一个节点是文本 run"
         (string= (eikonal.document:node-text
                   (eikonal.document:document-node-at buffer 0))
                  "abc"))
  (check "缓冲区节点越界报边界错误"
         (boundary-error-p
          (lambda () (eikonal.document:document-node-at buffer 3))))
  (check "空缓冲区的节点数是 0"
         (zerop (eikonal.document:document-node-count (make-buffer ""))))
  (check "整篇缓冲区片段"
         (string= (eikonal.document:document-fragment-plain-text
                   (eikonal.base:buffer-fragment buffer 0 0 1 3))
                  (format nil "abc~%def"))))

(let ((buffer (make-buffer "abc")))
  (move-point buffer 0 1)
  (eikonal.text.editing:insert-item (eikonal.text.editing:point buffer) 42)
  ;; 现在是 #\a 42 #\b #\c：对象占一个 item，投影成一个节点。
  (check "行内对象在节点序列里是一个 :INLINE-OBJECT"
         (equal (kinds-of buffer) '(:text :inline-object :text)))
  (check "行内对象保留对象身份"
         (eql (eikonal.document:node-object
               (eikonal.document:document-node-at buffer 1))
              42))
  (check "行内对象不贡献纯文本"
         (string= (plain-of buffer) "abc"))
  (check "(行,列) → 位置：列 1 落在对象节点起点"
         (eikonal.document:position=
          (eikonal.base:document-line-column-position buffer 0 1) (pos 1 0)))
  (check "(行,列) → 位置：列 2 落在对象之后的 run 起点"
         (eikonal.document:position=
          (eikonal.base:document-line-column-position buffer 0 2) (pos 2 0)))
  (check "(行,列) → 位置：列 3 落在 run 内偏移 1"
         (eikonal.document:position=
          (eikonal.base:document-line-column-position buffer 0 3) (pos 2 1)))
  (check "(行,列) → 位置：行尾是对象之后的断行位置"
         (eikonal.document:position=
          (eikonal.base:document-line-column-position buffer 0 4) (pos 3 0)))
  (let ((roundtrip-ok t))
    (loop for column from 0 to 4
          do (multiple-value-bind (line back)
                 (eikonal.base:document-position-line-column
                  buffer (eikonal.base:document-line-column-position buffer 0 column))
               (unless (and (= line 0) (= back column))
                 (setf roundtrip-ok nil))))
    (check "位置 → (行,列) 与 (行,列) → 位置互逆" roundtrip-ok))
  (check "只含对象的区间切片出对象节点"
         (let ((fragment (eikonal.base:buffer-fragment buffer 0 1 0 2)))
           (and (= (eikonal.document:fragment-node-count fragment) 1)
                (eq (eikonal.document:node-kind
                     (first (eikonal.document:document-fragment-nodes fragment)))
                    :inline-object))))
  (check "只读缓冲区拒绝 document 写入"
         (let ((read-only (make-buffer "ab")))
           (setf (eikonal.base:buffer-read-only-p read-only) t)
           (handler-case
               (progn
                 (eikonal.document:document-insert
                  read-only (pos 0 0)
                  (list (eikonal.document:make-text-run "!")))
                 nil)
             (error () t)))))

(let ((buffer (make-buffer "abcdef")))
  (eikonal.document:document-add-annotation
   buffer
   (eikonal.document:make-annotation (pos 0 1) (pos 0 4) '(:ink :red)))
  (check "通过 annotation 协议给缓冲区加注解"
         (= (length (eikonal.document:document-annotations buffer)) 1))
  (check "注解协议加的注解写成了 decoration"
         (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
           (and (= (eikonal.base:decoration-start-column decoration) 1)
                (= (eikonal.base:decoration-end-column decoration) 4)
                (equal (eikonal.base:decoration-attributes decoration)
                       '(:ink :red)))))
  (eikonal.document:document-clear-annotations buffer)
  (check "clear-annotations 清掉注解（也就是 decorations）"
         (and (null (eikonal.document:document-annotations buffer))
              (null (eikonal.base:buffer-decorations buffer)))))

(let ((buffer (make-buffer "abcdef")))
  (eikonal.base:add-decoration buffer 0 1 0 4 '(:ink :red))
  (let ((annotations (eikonal.document:document-annotations buffer)))
    (check "装饰投影成注解"
           (= (length annotations) 1))
    (let ((annotation (first annotations)))
      (check "注解起点由装饰的行列换算"
             (eikonal.document:position=
              (eikonal.document:annotation-start annotation) (pos 0 1)))
      (check "注解终点由装饰的行列换算"
             (eikonal.document:position=
              (eikonal.document:annotation-end annotation) (pos 0 4)))
      (check "注解带着装饰的属性"
             (equal (eikonal.document:annotation-attributes annotation)
                    '(:ink :red)))))
  (let ((fragment (eikonal.base:buffer-fragment buffer 0 2 0 5)))
    (let ((annotation (first (eikonal.document:document-fragment-annotations
                              fragment))))
      (check "缓冲区片段里的注解被裁剪并重定基"
             (and (eikonal.document:position=
                   (eikonal.document:annotation-start annotation) (pos 0 0))
                  (eikonal.document:position=
                   (eikonal.document:annotation-end annotation) (pos 0 2)))))))

(let ((buffer (make-buffer "ab")))
  (let ((point (eikonal.text.editing:point buffer)))
    (eikonal.text.editing:move-cursor-to-line point 0 2)
    (eikonal.text.editing:insert-item point #\c))
  (check "旧编辑路径改完，节点投影立刻看到新正文"
         (string= (plain-of buffer) "abc")))

;;; ---------------------------------------------------------------------------
;;; 6. 缓冲区也可以从 document 侧写
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abcdef")))
  (let ((after (eikonal.document:document-insert
                buffer (pos 0 2)
                (list (eikonal.document:make-text-run "XY")))))
    (check "缓冲区通过 document 协议插入文本"
           (string= (plain-of buffer) "abXYcdef"))
    (check "插入返回插入之后的位置"
           (eikonal.document:position= after (pos 0 4))))
  (eikonal.document:document-delete buffer (rng (pos 0 1) (pos 0 4)))
  (check "缓冲区通过 document 协议删除一段"
         (string= (plain-of buffer) "acdef")))

(let ((buffer (make-buffer "ab")))
  (eikonal.document:document-insert buffer (pos 0 1)
                                    (list (eikonal.document:make-line-break)))
  (check "插入 line-break 节点把行拆开"
         (equal (kinds-of buffer) '(:text :line-break :text)))
  (eikonal.document:document-delete buffer (rng (pos 1 0) (pos 2 0)))
  (check "删除 line-break 节点把行合起来"
         (and (string= (plain-of buffer) "ab")
              (equal (kinds-of buffer) '(:text)))))

(let ((buffer (make-buffer "ab")))
  (eikonal.document:document-insert buffer (pos 0 1)
                                    (list (eikonal.document:make-inline-object 42)))
  (check "行内对象按一个缓冲区 item 插入"
         (and (equal (kinds-of buffer) '(:text :inline-object :text))
              (eql (eikonal.document:node-object
                    (eikonal.document:document-node-at buffer 1))
                   42))))

(let ((buffer (make-buffer "abcd")))
  (eikonal.base:add-decoration buffer 0 1 0 3 '(:ink :red))
  (eikonal.document:document-insert buffer (pos 0 2)
                                    (list (eikonal.document:make-text-run "X")))
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (check "document 写入也移动 decorations"
           (equal (list (eikonal.base:decoration-start-column decoration)
                        (eikonal.base:decoration-end-column decoration))
                  '(1 4)))))

;;; 多行删除要跨过两个换行（两次合行）。
(let ((buffer (make-buffer (format nil "a~%b~%c"))))
  (eikonal.document:document-delete buffer (rng (pos 1 0) (pos 5 0)))
  (check "跨两个换行删除"
         (and (string= (plain-of buffer) "a")
              (equal (kinds-of buffer) '(:text)))))

;;; document 写入本身就是一个 document 事务，所以 document undo 仍然能撤。
(let ((buffer (make-buffer "ab")))
  (eikonal.document:document-insert buffer (pos 0 1)
                                    (list (eikonal.document:make-text-run "X")))
  (check "document 写入可以被 document undo 撤销"
         (and (eikonal.document:document-undo buffer)
              (string= (plain-of buffer) "ab"))))

;;; 缓冲区的 revision 在普通编辑上也前进（不再只有整块替换的 change-generation）。
(let ((buffer (make-buffer "ab")))
  (let ((before (eikonal.document:document-revision buffer)))
    (eikonal.document:document-insert
     buffer (pos 1 0) (list (eikonal.document:make-text-run "X")))
    (check "缓冲区 revision 随 document 插入前进"
           (> (eikonal.document:document-revision buffer) before)
           (format nil "~d -> ~d" before
                   (eikonal.document:document-revision buffer)))
    (let ((after-insert (eikonal.document:document-revision buffer)))
      (eikonal.document:document-delete buffer (rng (pos 0 0) (pos 1 0)))
      (check "缓冲区 revision 随 document 删除前进"
             (> (eikonal.document:document-revision buffer) after-insert)
             (format nil "~d -> ~d" after-insert
                     (eikonal.document:document-revision buffer))))))

(let ((buffer (make-buffer "ab")))
  (let ((after (eikonal.document:document-replace
                buffer (rng (pos 0 0) (pos 1 0))
                (list (eikonal.document:make-text-run "XY")))))
    (check "缓冲区通过 document 协议替换"
           (string= (plain-of buffer) "XY"))
    (check "替换返回替换之后的位置（行尾是下一个节点/文档末尾）"
           (eikonal.document:position= after (pos 1 0)))))

;;; ---------------------------------------------------------------------------
;;; 6b. 缓冲区的监听者与显式事务
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "ab"))
      (calls 0))
  (eikonal.document:document-add-change-listener
   buffer (lambda (b) (declare (ignore b)) (incf calls)))
  (eikonal.document:document-insert
   buffer (pos 1 0) (list (eikonal.document:make-text-run "X")))
  (check "缓冲区监听者在 document 插入后收到一次通知"
         (= calls 1))
  (eikonal.document:document-delete buffer (rng (pos 0 0) (pos 1 0)))
  (check "缓冲区监听者在 document 删除后收到一次通知"
         (= calls 2)))

(let ((buffer (make-buffer "ab"))
      (calls 0))
  (eikonal.document:document-add-change-listener
   buffer (lambda (b) (declare (ignore b)) (incf calls)))
  (eikonal.document:with-document-transaction (buffer)
    (eikonal.document:document-insert
     buffer (pos 1 0) (list (eikonal.document:make-text-run "X")))
    (eikonal.document:document-insert
     buffer (pos 0 0) (list (eikonal.document:make-text-run "Y"))))
  (check "缓冲区事务里两条编辑只通知一次"
         (= calls 1))
  (check "缓冲区事务的正文"
         (string= (plain-of buffer) "YabX")
         (plain-of buffer)))

(let ((buffer (make-buffer "ab"))
      (calls 0))
  (eikonal.base:add-decoration buffer 0 0 0 2 '(:ink :red))
  (eikonal.document:document-add-change-listener
   buffer (lambda (b) (declare (ignore b)) (incf calls)))
  (check "缓冲区事务报错时错误照旧抛出"
         (handler-case
             (progn
               (eikonal.document:with-document-transaction (buffer)
                 (eikonal.document:document-insert
                  buffer (pos 0 1) (list (eikonal.document:make-text-run "X")))
                 (eikonal.document:document-delete
                  buffer (rng (pos 0 0) (pos 1 0)))
                 (error "boom"))
               nil)
           (error () t)))
  (check "回滚恢复缓冲区正文"
         (string= (plain-of buffer) "ab")
         (plain-of buffer))
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (check "回滚恢复缓冲区装饰"
           (and decoration
                (= (eikonal.base:decoration-start-column decoration) 0)
                (= (eikonal.base:decoration-end-column decoration) 2))
           (and decoration
                (format nil "~s..~s"
                        (eikonal.base:decoration-start-column decoration)
                        (eikonal.base:decoration-end-column decoration)))))
  (check "回滚不通知缓冲区监听者"
         (zerop calls)))

(let ((buffer (make-buffer "a"))
      (calls 0))
  (eikonal.document:document-add-change-listener
   buffer (lambda (b) (declare (ignore b)) (incf calls)))
  (eikonal.document:with-document-transaction (buffer)
    (eikonal.document:document-insert
     buffer (pos 1 0) (list (eikonal.document:make-text-run "b")))
    (eikonal.document:with-document-transaction (buffer)
      (eikonal.document:document-insert
       buffer (eikonal.document:document-end-position buffer)
       (list (eikonal.document:make-text-run "c")))))
  (check "缓冲区嵌套事务仍只通知一次"
         (= calls 1))
  (check "缓冲区嵌套事务的正文"
         (string= (plain-of buffer) "abc")
         (plain-of buffer)))

;;; 粘贴（INSERT-FRAGMENT）也走 document 插入：事务里算一条编辑。
(let* ((fragment (eikonal.document:make-document-fragment
                  :nodes (list (eikonal.document:make-text-run "XY"))))
       (buffer (make-buffer "ab"))
       (calls 0))
  (eikonal.document:document-add-change-listener
   buffer (lambda (b) (declare (ignore b)) (incf calls)))
  (eikonal.document:with-document-transaction (buffer)
    (eikonal.base:insert-fragment buffer fragment))
  (check "insert-fragment 在事务里只通知一次"
         (= calls 1))
  (check "insert-fragment 的正文"
         (string= (plain-of buffer) "abXY")
         (plain-of buffer)))

(let* ((fragment (eikonal.document:make-document-fragment
                  :nodes (list (eikonal.document:make-text-run "XY"))))
       (buffer (make-buffer "ab")))
  (handler-case
      (eikonal.document:with-document-transaction (buffer)
        (eikonal.base:insert-fragment buffer fragment)
        (error "boom"))
    (error () nil))
  (check "insert-fragment 回滚恢复正文"
         (string= (plain-of buffer) "ab")
         (plain-of buffer)))

;;; 显式事务提交后进缓冲区的 document 撤销栈；DOCUMENT-UNDO/REDO 只动这一条。
(let ((buffer (make-buffer "ab")))
  (eikonal.document:with-document-transaction (buffer)
    (eikonal.document:document-insert
     buffer (eikonal.document:document-end-position buffer)
     (list (eikonal.document:make-text-run "X")))
    (eikonal.document:document-insert
     buffer (pos 0 0) (list (eikonal.document:make-text-run "Y"))))
  (check "事务提交后缓冲区可 document-undo"
         (eikonal.document:document-undoable-p buffer))
  (check "document-undo 撤销整组编辑"
         (and (eikonal.document:document-undo buffer)
              (string= (plain-of buffer) "ab"))
         (plain-of buffer))
  (check "撤销后可 document-redo"
         (eikonal.document:document-redoable-p buffer))
  (check "document-redo 放回整组编辑"
         (and (eikonal.document:document-redo buffer)
              (string= (plain-of buffer) "YabX"))
         (plain-of buffer)))

(let ((buffer (make-buffer "abcd")))
  (eikonal.base:add-decoration buffer 0 0 0 4 '(:ink :red))
  (eikonal.document:with-document-transaction (buffer)
    (eikonal.document:document-insert
     buffer (pos 0 1) (list (eikonal.document:make-text-run "X"))))
  (check "行内插入后 decoration 变长"
         (let ((d (first (eikonal.base:buffer-decorations buffer))))
           (and d (= (eikonal.base:decoration-end-column d) 5)))
         (format nil "~s" (eikonal.base:buffer-decorations buffer)))
  (eikonal.document:document-undo buffer)
  (check "document-undo 恢复 decoration"
         (let ((d (first (eikonal.base:buffer-decorations buffer))))
           (and d (= (eikonal.base:decoration-end-column d) 4)))
         (format nil "~s" (eikonal.base:buffer-decorations buffer)))
  (eikonal.document:document-redo buffer)
  (check "document-redo 再变长"
         (let ((d (first (eikonal.base:buffer-decorations buffer))))
           (and d (= (eikonal.base:decoration-end-column d) 5)))))

(let ((buffer (make-buffer "abcd")))
  (eikonal.document:with-document-transaction (buffer)
    (eikonal.document:document-replace
     buffer (rng (pos 0 1) (pos 0 3))
     (list (eikonal.document:make-text-run "XY"))))
  (check "document-replace 事务：正文"
         (string= (plain-of buffer) "aXYd")
         (plain-of buffer))
  (eikonal.document:document-undo buffer)
  (check "document-undo 撤销替换"
         (string= (plain-of buffer) "abcd")
         (plain-of buffer))
  (eikonal.document:document-redo buffer)
  (check "document-redo 重做替换"
         (string= (plain-of buffer) "aXYd")
         (plain-of buffer))
  (eikonal.document:document-clear-undo-history buffer)
  (check "清空 document 撤销历史"
         (and (not (eikonal.document:document-undoable-p buffer))
              (null (eikonal.document:document-undo buffer)))))

;;; 命令级事务：CALL-WITH-DOCUMENT-COMMAND-TRANSACTION 成功提交、出错不回滚。
(let ((buffer (make-buffer "ab"))
      (calls 0))
  (eikonal.document:document-add-change-listener
   buffer (lambda (b) (declare (ignore b)) (incf calls)))
  (eikonal.document:call-with-document-command-transaction
   buffer
   (lambda ()
     (eikonal.document:document-insert
      buffer (eikonal.document:document-end-position buffer)
      (list (eikonal.document:make-text-run "X")))
     (eikonal.document:document-delete buffer (rng (pos 0 0) (pos 0 1)))))
  (check "命令事务：一次通知"
         (= calls 1))
  (check "命令事务：正文"
         (string= (plain-of buffer) "bX")
         (plain-of buffer))
  (check "命令事务：一个 document 撤销条目"
         (eikonal.document:document-undoable-p buffer))
  (check "命令事务：一次撤销整条命令"
         (and (eikonal.document:document-undo buffer)
              (string= (plain-of buffer) "ab"))
         (plain-of buffer)))

(let ((buffer (make-buffer "ab")))
  (handler-case
      (eikonal.document:call-with-document-command-transaction
       buffer
       (lambda ()
         (eikonal.document:document-insert
          buffer (eikonal.document:document-end-position buffer)
          (list (eikonal.document:make-text-run "X")))
         (error "boom")))
    (error () nil))
  (check "命令事务出错：默认回滚到命令前"
         (string= (plain-of buffer) "ab")
         (plain-of buffer))
  (check "命令事务出错：不产生 document 撤销条目"
         (not (eikonal.document:document-undoable-p buffer))))

;;; 连续打字命令在 document 撤销栈里合并成一个条目。
(defun insert-command (buffer text amalgamate)
  (eikonal.document:call-with-document-command-transaction
   buffer
   (lambda ()
     (eikonal.document:document-insert
      buffer (eikonal.document:document-end-position buffer)
      (list (eikonal.document:make-text-run text))))
   :amalgamate amalgamate))

(let ((buffer (make-buffer "")))
  (insert-command buffer "a" t)
  (insert-command buffer "b" t)
  (check "连续打字命令一次撤销撤掉整组"
         (and (eikonal.document:document-undo buffer)
              (string= (plain-of buffer) ""))
         (plain-of buffer)))

(let ((buffer (make-buffer "")))
  (insert-command buffer "a" nil)
  (insert-command buffer "b" nil)
  (check "非打字命令不合并：第一次撤销只撤最后一条"
         (and (eikonal.document:document-undo buffer)
              (string= (plain-of buffer) "a"))
         (plain-of buffer))
  (check "非打字命令不合并：第二次撤销撤掉前一条"
         (and (eikonal.document:document-undo buffer)
              (string= (plain-of buffer) ""))
         (plain-of buffer)))

(let ((buffer (make-buffer "")))
  (insert-command buffer "x" nil)
  (insert-command buffer "a" t)
  (insert-command buffer "b" t)
  (check "打字组合并到上一个非打字条目之后的新条目"
         (and (eikonal.document:document-undo buffer)
              (string= (plain-of buffer) "x"))
         (plain-of buffer)))

;;; 命令上下文：原始编辑进 document 事务，不进 Cluffer；C-_ 走 document undo。
(let ((buffer (make-buffer "")))
  (let ((eikonal.base:*document-command-context-p* t))
    (eikonal.document:call-with-document-command-transaction
     buffer
     (lambda ()
       (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer)
                                          "abc"))))
  (check "命令上下文：正文"
         (string= (plain-of buffer) "abc")
         (plain-of buffer))
  (check "命令上下文：只产生一条 document 撤销条目"
         (= (length (eikonal.document::%simple-undo-stack buffer)) 1))
  (check "命令上下文：document 历史有这条命令"
         (eikonal.document:document-undoable-p buffer))
  (check "命令上下文：document undo 撤掉整条命令"
         (and (eikonal.document:document-undo buffer)
              (string= (plain-of buffer) ""))
         (plain-of buffer))
  (check "命令上下文：document redo 重放整条命令"
         (and (eikonal.document:document-redo buffer)
              (string= (plain-of buffer) "abc"))
         (plain-of buffer)))

;;; 命令中途出错：commit-on-error 把已经做的那部分提交，仍然可撤销。
(let ((buffer (make-buffer "")))
  (handler-case
      (let ((eikonal.base:*document-command-context-p* t))
        (eikonal.document:call-with-document-command-transaction
         buffer
         (lambda ()
           (eikonal.text.editing:insert-items
            (eikonal.text.editing:point buffer) "x")
           (error "boom"))
         :commit-on-error t))
    (error () nil))
  (check "命令出错：已做的编辑仍可撤销"
         (and (string= (plain-of buffer) "x")
              (eikonal.document:document-undoable-p buffer)
              (eikonal.document:document-undo buffer)
              (string= (plain-of buffer) ""))
         (plain-of buffer)))

;;; ---------------------------------------------------------------------------
;;; 7. `.eikon` 页面元素到节点的桥
;;; ---------------------------------------------------------------------------

(let ((run (eikonal.document:make-node-from-element "abc"))
      (break (eikonal.document:make-node-from-element :line))
      (object (eikonal.document:make-node-from-element 7)))
  (check "字符串元素变成 text-run"
         (eq (eikonal.document:node-kind run) :text))
  (check ":LINE 元素变成 line-break"
         (eq (eikonal.document:node-kind break) :line-break))
  (check "其他元素变成 inline-object"
         (and (eq (eikonal.document:node-kind object) :inline-object)
              (eql (eikonal.document:node-object object) 7))))

(let ((document (eikonal.document:document-from-elements
                 (list "ab" :line 42 "cd"))))
  (check "页面元素建出的文档节点数"
         (= (eikonal.document:document-node-count document) 4))
  (check "页面元素建出的文档纯文本（对象不算文字）"
         (string= (plain-of document) (format nil "ab~%cd")))
  (check "页面元素建出的文档里对象仍是 :INLINE-OBJECT"
         (eq (eikonal.document:node-kind
              (eikonal.document:document-node-at document 2))
             :inline-object)))

(let* ((foreign (eikonal.document:make-foreign-object
                 "eikonal.hyperlink:make-hyperlink"
                 "(eikonal.hyperlink:make-hyperlink \"label\" \"https://example.com\")"
                 :arguments '("\"label\"" "\"https://example.com\"")))
       (node (eikonal.document:make-inline-object foreign)))
  (check "foreign-object 的 kind 是 :FOREIGN"
         (eq (eikonal.document:document-object-kind foreign) :foreign))
  (check "inline-object 节点透传内部对象 kind"
         (eq (eikonal.document:document-object-kind node) :foreign))
  (check "foreign-object 不是 node，也不是 rich-text 对象"
         (not (or (typep foreign 'eikonal.document:node)
                  (typep foreign 'eikonal.document:rich-text-object))))
  (check "foreign-object 的纯文本是原始 source"
         (let ((text (eikonal.document:node-plain-text node)))
           (and (search "(eikonal.hyperlink:make-hyperlink" text)
                (search "https://example.com" text))
           text))
  (check "三类内置对象 kind 已登记"
         (every (lambda (kind)
                  (eikonal.document::builtin-document-object-kind-p kind))
                '(:plain-text :rich-text :foreign)))
  (check "math/image 的 kind 不再是 core 内置"
         (and (not (eikonal.document::builtin-document-object-kind-p :math-formula))
              (not (eikonal.document::builtin-document-object-kind-p :image)))))

(check ":LINK 不再是核心内置 kind，但包可以登记它"
       (and (not (eikonal.document:builtin-document-object-kind-p :link))
            (eikonal.document:register-document-object-kind :link :package "audit")
            (eikonal.document:document-object-kind-registered-p :link)
            (string= "audit"
                     (eikonal.document:document-object-kind-package :link))
            (eikonal.document:unregister-document-object-kind :link)
            (not (eikonal.document:document-object-kind-registered-p :link))))

(check "带样式的 text-run kind 是 :RICH-TEXT，裸文本是 :PLAIN-TEXT"
       (and (eq (eikonal.document:document-object-kind
                 (eikonal.document:make-text-run
                  "x" :attributes '(:bold t)))
                :rich-text)
            (eq (eikonal.document:document-object-kind
                 (eikonal.document:make-text-run "x"))
                :plain-text)))

;;; ---------------------------------------------------------------------------
;;; 合成同步：只替换非 EQ 的尾巴（聊天增量刷新用，见 SYNC-DOCUMENT-NODES）
;;; ---------------------------------------------------------------------------

(let* ((a (eikonal.document:make-text-run "a"))
       (b (eikonal.document:make-text-run "b"))
       (c (eikonal.document:make-text-run "c"))
       (d (eikonal.document:make-text-run "d"))
       (document (eikonal.document:make-simple-document
                  :nodes (list a b c))))
  (let ((revision (eikonal.document:document-revision document)))
    (eikonal.document:sync-document-nodes document (list a b c))
    (check "同步完全相同的节点不增 revision"
           (= revision (eikonal.document:document-revision document))))
  (eikonal.document:sync-document-nodes document (list a b d))
  (check "同步只换尾巴后节点是 a/b/d"
         (equal (mapcar #'eikonal.document:node-plain-text
                        (eikonal.document:document-nodes document))
                '("a" "b" "d")))
  (check "同步复用了 EQ 前缀的节点对象"
         (and (eq a (eikonal.document:document-node-at document 0))
              (eq b (eikonal.document:document-node-at document 1))))
  (eikonal.document:sync-document-nodes document nil)
  (check "同步成空文档后节点数为 0"
         (zerop (eikonal.document:document-node-count document))))

;;; ---------------------------------------------------------------------------
;;; 9. DM1 边界回归：空编辑、tree normalize、零长度 annotation、annotation 事务
;;; ---------------------------------------------------------------------------

;;; 空 insert / delete / replace 不进历史，也不清掉 redo。
(let* ((document (eikonal.document:make-text-document "ab"))
       (calls 0))
  (eikonal.document:document-add-change-listener
   document (lambda (changed) (declare (ignore changed)) (incf calls)))
  (eikonal.document:document-insert
   document (pos 1 0) (list (eikonal.document:make-text-run "X")))
  (eikonal.document:document-undo document)
  (let ((revision (eikonal.document:document-revision document))
        (calls-before calls))
    (multiple-value-bind (undo-depth redo-depth) (simple-history-depth document)
      (flet ((unchanged-p ()
               (multiple-value-bind (undo redo) (simple-history-depth document)
                 (and (= undo undo-depth)
                      (= redo redo-depth)
                      (= revision (eikonal.document:document-revision document))
                      (= calls-before calls)))))
        (check "空 insert 不进历史、不动 revision、不通知"
               (and (eikonal.document:position=
                     (eikonal.document:document-insert document (pos 1 0) '())
                     (pos 1 0))
                    (unchanged-p)))
        (check "只含空 text-run 的 insert 也是空操作"
               (and (eikonal.document:position=
                     (eikonal.document:document-insert
                      document (pos 1 0)
                      (list (eikonal.document:make-text-run "")))
                     (pos 1 0))
                    (unchanged-p)))
        (check "空 delete 不进历史、不清 redo"
               (and (eikonal.document:position=
                     (eikonal.document:document-delete
                      document (rng (pos 1 0) (pos 1 0)))
                     (pos 1 0))
                    (eikonal.document:document-redoable-p document)
                    (unchanged-p)))
        (check "空 replace 不进历史、不清 redo"
               (and (eikonal.document:position=
                     (eikonal.document:document-replace
                      document (rng (pos 1 0) (pos 1 0)) '())
                     (pos 1 0))
                    (eikonal.document:document-redoable-p document)
                    (unchanged-p)))
        (check "空 replace（空 run）也是空操作"
               (and (eikonal.document:position=
                     (eikonal.document:document-replace
                      document (rng (pos 1 0) (pos 1 0))
                      (list (eikonal.document:make-text-run "")))
                     (pos 1 0))
                    (unchanged-p)))))))

;;; 缓冲区的空操作同样不清 redo。
(let* ((buffer (make-buffer "ab"))
       (calls 0))
  (eikonal.document:document-add-change-listener
   buffer (lambda (changed) (declare (ignore changed)) (incf calls)))
  (eikonal.document:document-insert
   buffer (pos 1 0) (list (eikonal.document:make-text-run "X")))
  (eikonal.document:document-undo buffer)
  (let ((revision (eikonal.document:document-revision buffer))
        (calls-before calls))
    (multiple-value-bind (undo-depth redo-depth) (buffer-history-depth buffer)
      (flet ((unchanged-p ()
               (multiple-value-bind (undo redo) (buffer-history-depth buffer)
                 (and (= undo undo-depth)
                      (= redo redo-depth)
                      (= revision (eikonal.document:document-revision buffer))
                      (= calls-before calls)))))
        (check "缓冲区空 insert 不进历史、不清 redo"
               (and (eikonal.document:position=
                     (eikonal.document:document-insert buffer (pos 1 0) '())
                     (pos 1 0))
                    (eikonal.document:document-redoable-p buffer)
                    (unchanged-p)))
        (check "缓冲区空 delete 不进历史、不清 redo"
               (and (eikonal.document:position=
                     (eikonal.document:document-delete
                      buffer (rng (pos 1 0) (pos 1 0)))
                     (pos 1 0))
                    (eikonal.document:document-redoable-p buffer)
                    (unchanged-p)))
        (check "缓冲区空 replace 不进历史、不清 redo"
               (and (eikonal.document:position=
                     (eikonal.document:document-replace
                      buffer (rng (pos 1 0) (pos 1 0)) '())
                     (pos 1 0))
                    (eikonal.document:document-redoable-p buffer)
                    (unchanged-p)))))))

;;; 另一个 document 的事务开着时的派生写路径（`(any)` 分支）也要先确认真的改了。
(let ((user (make-buffer "xy"))
      (buffer (make-buffer "ab"))
      (calls 0))
  (eikonal.document:document-add-change-listener
   buffer (lambda (changed) (declare (ignore changed)) (incf calls)))
  (eikonal.document:with-document-transaction (user)
    (eikonal.document:document-delete buffer (rng (pos 1 0) (pos 1 0)))
    (eikonal.document:document-replace buffer (rng (pos 1 0) (pos 1 0)) '()))
  (check "别的 document 事务里空 delete/replace 不通知缓冲区"
         (zerop calls)))

;;; tree document 的节点表在构造时也丢掉空 run（直接 MAKE-INSTANCE 的子类同样）。
(let ((document (eikonal.base:make-tree-document
                 :nodes (list (eikonal.document:make-text-run "")
                              (eikonal.document:make-text-run "a")))))
  (check "tree document 构造时丢掉空 text-run"
         (= (eikonal.document:document-node-count document) 1))
  (check "tree document 保留正常 run 的正文"
         (string= (plain-of document) "a")))

(let ((document (eikonal.base:make-tree-document
                 :nodes (list (eikonal.document:make-text-run "")
                              (eikonal.document:make-line-break)))))
  (check "tree document 空 run + line-break 只留 line-break"
         (= (eikonal.document:document-node-count document) 1)))

(let ((document (eikonal.base:make-tree-document
                 :nodes (list (eikonal.document:make-text-run "")))))
  (check "tree document 只有空 run 时没有节点"
         (zerop (eikonal.document:document-node-count document))))

(let ((document (make-instance 'eikonal.base:tree-document
                               :nodes (vector (eikonal.document:make-text-run "")))))
  (check "TREE-DOCUMENT 直接 MAKE-INSTANCE 也丢掉空 run"
         (zerop (eikonal.document:document-node-count document))))

;;; 零长度 annotation 在 start / 内部 / end 三个位置都被拒绝。
(let ((document (eikonal.document:make-text-document "ab")))
  (dolist (place '((0 0) (0 1) (1 0)))
    (destructuring-bind (index offset) place
      (let ((position (pos index offset)))
        (check (format nil "零长度 annotation 在 ~d:~d 被拒绝" index offset)
               (boundary-error-p
                (lambda ()
                  (eikonal.document:document-add-annotation
                   document
                   (eikonal.document:make-annotation
                    position position '(:ink :red))))))))))

(let ((buffer (make-buffer "ab")))
  (dolist (place '((0 0) (0 1) (1 0)))
    (destructuring-bind (index offset) place
      (let ((position (pos index offset)))
        (check (format nil "缓冲区零长度 annotation 在 ~d:~d 被拒绝" index offset)
               (boundary-error-p
                (lambda ()
                  (eikonal.document:document-add-annotation
                   buffer
                   (eikonal.document:make-annotation
                    position position '(:ink :red))))))))))

(check "映射零长度 annotation 不产生反向区间"
       (let ((mapped (eikonal.document:map-annotation-after-insertion
                      (eikonal.document:make-annotation
                       (pos 1 0) (pos 1 0) '(:ink :red))
                      (pos 1 0) 1)))
         (or (null mapped)
             (eikonal.document:position<
              (eikonal.document:annotation-start mapped)
              (eikonal.document:annotation-end mapped)))))

;;; 直接 add / clear annotation 也是自动事务：通知、revision、undo/redo 一致。
(let* ((document (eikonal.document:make-text-document "ab"))
       (calls 0))
  (eikonal.document:document-add-change-listener
   document (lambda (changed) (declare (ignore changed)) (incf calls)))
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation (pos 0 0) (pos 1 0) '(:ink :red)))
  (check "直接 add annotation 通知一次" (= calls 1))
  (check "直接 add annotation 进撤销历史"
         (eikonal.document:document-undoable-p document))
  (check "直接 add annotation 前进 revision"
         (= (eikonal.document:document-revision document) 1))
  (check "撤销直接 add 的 annotation"
         (and (eikonal.document:document-undo document)
              (null (eikonal.document:document-annotations document))))
  (check "撤销 annotation 后通知一次" (= calls 2))
  (check "重做直接 add 的 annotation"
         (and (eikonal.document:document-redo document)
              (= (length (eikonal.document:document-annotations document)) 1)))
  (check "重做 annotation 后通知一次" (= calls 3)))

(let* ((document (eikonal.document:make-text-document "ab"))
       (calls 0))
  (eikonal.document:document-add-change-listener
   document (lambda (changed) (declare (ignore changed)) (incf calls)))
  (eikonal.document:document-add-annotation
   document
   (eikonal.document:make-annotation (pos 0 0) (pos 1 0) '(:ink :red)))
  (let ((calls-after-add calls))
    (eikonal.document:document-clear-annotations document)
    (check "直接 clear annotations 通知一次"
           (= calls (1+ calls-after-add)))
    (check "直接 clear annotations 进撤销历史"
           (eikonal.document:document-undoable-p document))
    (check "撤销 clear 恢复 annotation"
           (and (eikonal.document:document-undo document)
                (= (length (eikonal.document:document-annotations document)) 1)))
    (check "重做 clear 再清掉 annotation"
           (and (eikonal.document:document-redo document)
                (null (eikonal.document:document-annotations document))))))

(let ((document (eikonal.document:make-text-document "ab")))
  (eikonal.document:document-clear-annotations document)
  (check "清空本来就空的 annotation 不产生历史"
         (and (not (eikonal.document:document-undoable-p document))
              (zerop (eikonal.document:document-revision document)))))

(let* ((buffer (make-buffer "ab"))
       (calls 0))
  (eikonal.document:document-add-change-listener
   buffer (lambda (changed) (declare (ignore changed)) (incf calls)))
  (let ((revision (eikonal.document:document-revision buffer)))
    (eikonal.document:document-add-annotation
     buffer
     (eikonal.document:make-annotation
      (eikonal.base:document-line-column-position buffer 0 0)
      (eikonal.base:document-line-column-position buffer 0 2)
      '(:ink :red)))
    (check "缓冲区直接 add annotation 通知一次" (= calls 1))
    (check "缓冲区直接 add annotation 进撤销历史"
           (eikonal.document:document-undoable-p buffer))
    (check "缓冲区 annotation 不前进内容 revision"
           (= revision (eikonal.document:document-revision buffer))))
  (check "撤销缓冲区 annotation"
         (and (eikonal.document:document-undo buffer)
              (null (eikonal.document:document-annotations buffer))))
  (check "撤销缓冲区 annotation 后通知一次" (= calls 2))
  (check "重做缓冲区 annotation"
         (and (eikonal.document:document-redo buffer)
              (= (length (eikonal.document:document-annotations buffer)) 1)))
  (check "重做缓冲区 annotation 后通知一次" (= calls 3))
  (eikonal.document:document-clear-annotations buffer)
  (check "缓冲区 clear annotations 通知一次" (= calls 4))
  (check "撤销缓冲区 clear 恢复 annotation"
         (and (eikonal.document:document-undo buffer)
              (= (length (eikonal.document:document-annotations buffer)) 1))))

(let ((buffer (make-buffer "ab")))
  (eikonal.document:document-clear-annotations buffer)
  (check "缓冲区清空本来就空的 annotation 不产生历史"
         (not (eikonal.document:document-undoable-p buffer))))

;;; 页面身份符号必须是 DOCUMENT 的同一个 generic，不能在 BASE 里另立空符号。
(check "EIKONAL.BASE:DOCUMENT-PATHNAME 与 EIKONAL.DOCUMENT 是同一符号"
       (eq (find-symbol "DOCUMENT-PATHNAME" :eikonal.base)
           (find-symbol "DOCUMENT-PATHNAME" :eikonal.document)))
(check "EIKONAL.BASE:DOCUMENT-PATHNAME 有定义"
       (fboundp (find-symbol "DOCUMENT-PATHNAME" :eikonal.base)))

;;; ---------------------------------------------------------------------------
;;; AT1.5：文档表格的格式属性都是普通 block attributes
;;; ---------------------------------------------------------------------------

(let* ((cell (eikonal.document:make-block
              :table-cell
              (list (eikonal.document:make-text-run "A"))))
       (row (eikonal.document:make-block :table-row (list cell)))
       (table (eikonal.document:make-block
               :table (list row)
               :attributes (list :aligns '(:right)
                                 :rules :all
                                 :header t))))
  (check "表格 :aligns / :rules / :header 存在 block attributes 里"
         (equal (eikonal.document:node-attributes table)
                '(:aligns (:right) :rules :all :header t)))
  (check "表格行/单元格仍是 :table-row / :table-cell 块"
         (and (eq (eikonal.document:node-block-kind row) :table-row)
              (eq (eikonal.document:node-block-kind cell) :table-cell)))
(check "单元格不再强加 :align（表级 :aligns 是唯一真源）"
       (null (getf (eikonal.document:node-attributes cell) :align))))

;;; ---------------------------------------------------------------------------
;;; CM3 T1：base 的规范位置包装与 document 协议只有一套规则（含嵌套位置）
;;; ---------------------------------------------------------------------------

(let* ((block (eikonal.document:make-block
               :quote
               (list (eikonal.document:make-text-run "abc"))))
       (document (eikonal.document:make-simple-document :nodes (list block)))
       (raw (eikonal.document:make-document-position-path #(0 0) 3))
       (protocol (eikonal.document:document-position-canonical document raw))
       (base (eikonal.base::%canonical-document-position document raw)))
  (check "base 的规范位置包装与 document 协议一致（嵌套 run 末尾）"
         (eikonal.document:position= protocol base))
  (check "嵌套 run 末尾折成同容器的下一个缝隙"
         (eikonal.document:position=
          protocol (eikonal.document:make-document-position-path #(0 1) 0))))

;;; ---------------------------------------------------------------------------
;;; Decorations are a projection of annotations; annotations are the only store
;;; ---------------------------------------------------------------------------

(let* ((buffer (eikonal.base:make-text-buffer-from-string "abcdef"))
       (undo-depth (eikonal.document:document-undo-depth buffer)))
  (eikonal.base:add-decoration buffer 0 1 0 4 (list :tag :test))
  (check "add-decoration 写的是 annotations（唯一存储）"
         (and (= 1 (length (eikonal.document:document-annotations buffer)))
              (= 1 (length (slot-value buffer
                                       'eikonal.document::%annotations)))))
  (check "add-decoration 不进内容撤销、不前进 revision"
         (and (= undo-depth
                 (eikonal.document:document-undo-depth buffer))
              (zerop (eikonal.document:document-revision buffer))))
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (check "decorations 从 annotations 投影出行/列"
           (and decoration
                (= 1 (eikonal.base:decoration-start-column decoration))
                (= 4 (eikonal.base:decoration-end-column decoration)))))
  (eikonal.document:document-insert
   buffer (eikonal.document:make-document-position 0 0)
   (list (eikonal.document:make-text-run "X")))
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (check "编辑后 decoration 投影跟着 annotation 平移"
           (and decoration
                (= 2 (eikonal.base:decoration-start-column decoration))
                (= 5 (eikonal.base:decoration-end-column decoration)))))
  (eikonal.document:document-undo buffer)
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (check "undo 恢复 annotation 与它的 decoration 投影"
           (and (= 1 (length (eikonal.document:document-annotations buffer)))
                decoration
                (= 1 (eikonal.base:decoration-start-column decoration))
                (= 4 (eikonal.base:decoration-end-column decoration)))))
  (eikonal.document:document-redo buffer)
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (check "redo 恢复平移后的 annotation 与 decoration 投影"
           (and (= 1 (length (eikonal.document:document-annotations buffer)))
                decoration
                (= 2 (eikonal.base:decoration-start-column decoration))
                (= 5 (eikonal.base:decoration-end-column decoration))))))

(let ((buffer (eikonal.base:make-text-buffer-from-string "abc")))
  (eikonal.base:add-decoration buffer 0 1 0 2 (list :tag :object))
  (eikonal.document:document-insert
   buffer (eikonal.document:make-document-position 0 1)
   (list (eikonal.document:make-inline-object :probe)))
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (check "行内对象插入按列平移 decoration 投影"
           (and decoration
                (= 0 (eikonal.base:decoration-start-line decoration))
                (= 2 (eikonal.base:decoration-start-column decoration))
                (= 0 (eikonal.base:decoration-end-line decoration))
                (= 3 (eikonal.base:decoration-end-column decoration))))))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(let ((ok (report-audit :label "document 协议检查")))
  (format t "~&@@@ ~:[DOCUMENT-FAILED~;DOCUMENT-OK~]~%" ok)
  (unless *check-runner-active* (uiop:quit (if ok 0 1))))
