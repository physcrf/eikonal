;;; eikon-mode / `.eikon`：模式能力、session 编辑、命令与键位、
;;; 退役 `.eik`、缺包对象、两窗公式状态独立。
(cl:in-package #:cl-user)

(defparameter *tests-directory*
  (uiop:pathname-directory-pathname *load-truename*))
(defparameter *root*
  (uiop:pathname-parent-directory-pathname *tests-directory*))

(load (merge-pathnames "../../../dev/bootstrap.lisp" *tests-directory*))
(asdf:load-asd (merge-pathnames "eikonal.eikon.asd" *root*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (asdf:load-system "eikonal.eikon")
  (asdf:load-system "eikonal.math")
  (asdf:load-system "eikonal.image"))

(load (merge-pathnames "test-support.lisp" *tests-directory*))

(defparameter *dir* (merge-pathnames "eikonal-eikon-mode/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun p (index &optional (offset 0))
  (eikonal.document:make-document-position index offset))

(defun r (start end)
  (eikonal.document:make-document-range start end))

(defun not-allowed-condition (thunk)
  (handler-case (progn (funcall thunk) nil)
    (eikonal.editor.api:document-operation-not-allowed (condition) condition)))

;;; ---------------------------------------------------------------------------
;;; 1. 模式与格式注册
;;; ---------------------------------------------------------------------------

(check "eikon-mode 已登记"
       (not (null (eikonal.editor.api:find-mode "eikon-mode"))))
(check ".eikon 自动选 eikon-mode"
       (eq (eikonal.editor.api:find-mode-for-pathname "/tmp/x.eikon")
           (eikonal.editor.api:find-mode "eikon-mode")))
(check ".eik 后缀已退役：不选 eikon-mode"
       (not (eq (eikonal.editor.api:find-mode-for-pathname "/tmp/x.eik")
                (eikonal.editor.api:find-mode "eikon-mode"))))
(check ".eikon 是 document 文件"
       (eikonal.editor.api:document-file-p #p"/tmp/x.eikon"))
(check ".eik 不再是 document 文件"
       (not (eikonal.editor.api:document-file-p #p"/tmp/x.eik")))
(check ".eikon 大小写不敏感"
       (eikonal.editor.api:document-file-p #p"/tmp/x.EIKON"))

(let ((capabilities
        (eikonal.editor.api:mode-document-capabilities
         (eikonal.editor.api:find-mode "eikon-mode"))))
  (dolist (capability '(:text.edit :text.markup
                        :inline.link :inline.image :inline.object
                        :object.edit
                        :block.heading :block.heading.numbered
                        :block.list :block.quote
                        :block.code :block.table :block.edit
                        :selection :copy))
    (check (format nil "eikon-mode 能力含 ~a" capability)
           (member capability capabilities)))
  (let ((mode (eikonal.editor.api:find-mode "eikon-mode")))
    (check "eikon-mode 允许插入对象"
           (eikonal.editor.api:mode-allows-operation-p
            mode :insert-object
            :node (eikonal.document:make-inline-object
                   (eikonal.math:math-formula (eikonal.math:seq 'x #\= 1)))))
    (check "eikon-mode 允许插入块"
           (eikonal.editor.api:mode-allows-operation-p
            mode :insert-block
            :node (eikonal.document:make-block
                   :heading (list (eikonal.document:make-text-run "t")))))))

;;; ---------------------------------------------------------------------------
;;; 2. 命令与键位
;;; ---------------------------------------------------------------------------

(check "标题块的 text-run 带 heading-level"
       (let ((children
               (eikonal.eikon::eikon-block-children
                "Title" :text-attributes '(:heading-level 1))))
         (= 1 (getf (eikonal.document:node-attributes (first children))
                    :heading-level))))

(dolist (name '("eikon-insert-formula" "eikon-insert-inline-formula"
                "eikon-insert-display-formula"
                "eikon-insert-link" "eikon-insert-image"
                "eikon-insert-document" "eikon-open-at-point" "eikon-edit-object"
                "eikon-insert-heading" "eikon-insert-section"
                "eikon-insert-subsection" "eikon-insert-subsubsection"
                "eikon-insert-list" "eikon-insert-quote"
                "eikon-insert-abstract" "eikon-insert-code"
                "eikon-insert-table" "eikon-save-as"
                "eikon-save" "eikon-toggle-read-only" "eikon-import-document"))
  (check (format nil "命令 ~a 可被 M-x 找到" name)
         (not (null (eikonal.editor.api:find-command-by-name
                     name 'eikonal.editor.api:global-table)))))

(check "C-c C-m 绑定公式命令"
       (string= "C-c C-m"
                (eikonal.editor.api:command-key-string
                 'eikonal.math:eikon-insert-formula
                 'eikonal.editor.api:global-table)))
(check "C-c C-o 绑定打开命令"
       (string= "C-c C-o"
                (eikonal.editor.api:command-key-string
                 'eikonal.eikon:eikon-open-at-point
                 'eikonal.editor.api:global-table)))
;; 这里的按键格式化把 Meta 打成 ESC 前缀；手势本身是 (#\1 :meta) 等。
(dolist (pair '(("ESC 1" . eikonal.eikon:eikon-insert-section)
                 ("ESC 2" . eikonal.eikon:eikon-insert-subsection)
                 ("ESC 3" . eikonal.eikon:eikon-insert-subsubsection)))
  (check (format nil "~a 绑定 ~a" (car pair) (cdr pair))
         (string= (car pair)
                  (eikonal.editor.api:command-key-string
                   (cdr pair) 'eikonal.editor.api:global-table))))

(let ((m1 (make-instance 'eikonal.clim:key-press-event
                          :sheet nil
                          :modifier-state eikonal.clim.internals::+meta-key+
                          :key-name :1)))
  (multiple-value-bind (argument given remaining)
      (eikonal.clim.esa.command-processor::process-gestures-for-numeric-argument
       (list m1))
    (check "M-1 不再被当作数字前缀"
           (and (= argument 1)
                (null given)
                (equal remaining (list m1))))))

(check "C-c C-e 绑定编辑对象命令"
       (string= "C-c C-e"
                (eikonal.editor.api:command-key-string
                 'eikonal.eikon:eikon-edit-object
                 'eikonal.editor.api:global-table)))
;; 用户 2026-11-21：C-m 行内、C-M（Ctrl+Shift+m）display。C-M 用大写 #\M +
;; :SHIFT：字符手势是 EQL 比对，大小写不会相撞；修饰位按完整状态匹配。
(check "C-m 绑定行内公式命令"
       (string= "C-m"
                (eikonal.editor.api:command-key-string
                 'eikonal.math:eikon-insert-inline-formula
                 'eikonal.editor.api:global-table)))
(check "C-M 绑定 display 公式命令"
       (string= "C-S-M"
                (eikonal.editor.api:command-key-string
                 'eikonal.math:eikon-insert-display-formula
                 'eikonal.editor.api:global-table)))
(let ((csm (make-instance 'eikonal.clim:key-press-event
                          :sheet nil
                          :modifier-state
                          (logior eikonal.clim.internals::+control-key+
                                  eikonal.clim.internals::+shift-key+)
                          :key-name :m))
      (cm (make-instance 'eikonal.clim:key-press-event
                         :sheet nil
                         :modifier-state
                         eikonal.clim.internals::+control-key+
                         :key-name :m)))
  (check "C-S-M 事件匹配 display 公式手势"
         (eikonal.clim.internals::event-matches-gesture-name-p
          csm '(#\M :control :shift)))
  (check "C-m 事件匹配行内公式手势"
         (eikonal.clim.internals::event-matches-gesture-name-p
          cm '(#\m :control))))

;;; ---------------------------------------------------------------------------
;;; 3. tree session：文本/对象/块编辑、undo、只读
;;; ---------------------------------------------------------------------------

(let* ((document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-text-run "abc"))))
       (session (eikonal.editor.api:make-document-session
                 document
                 :mode (eikonal.editor.api:find-mode "eikon-mode")
                 :backend :tree)))
  (check "eikon session 用 :tree backend"
         (eq (eikonal.editor.api:session-backend session) :tree))
  (eikonal.editor.api:session-edit session :insert-text
                             :range (r (p 0 3) (p 0 3)) :nodes "d")
  (check "session 文本编辑写回 tree"
         (string= "abcd" (eikonal.document:document-plain-text document)))
  (check "session 文本编辑可撤销"
         (progn (eikonal.editor.api:session-undo session)
                (equal (eikonal.eikon:eikon-document-elements document)
                       '("abc"))))
  (check "session 文本编辑可重做"
         (progn (eikonal.editor.api:session-redo session)
                (string= "abcd" (eikonal.document:document-plain-text document))))
  ;; 插入公式对象
  (eikonal.editor.api:session-edit session :insert-object
                             :range (r (p (eikonal.document:document-node-count document) 0)
                                       (p (eikonal.document:document-node-count document) 0))
                             :nodes (list (eikonal.document:make-inline-object
                                           (eikonal.math:math-formula (eikonal.math:seq 'x #\= 2)))))
  (let ((object-index
          (loop for index from 0 below (eikonal.document:document-node-count document)
                for node = (eikonal.document:document-node-at document index)
                when (eq (eikonal.document:node-kind node) :inline-object)
                  return index)))
    (check "插入公式节点"
           (not (null object-index)))
    (check "插入公式对象种类"
           (eq (eikonal.document:document-object-kind
                (eikonal.document:node-object
                 (eikonal.document:document-node-at document object-index)))
               :math-formula)))
  ;; 插入块
  (eikonal.editor.api:session-edit session :insert-block
                             :range (r (p (eikonal.document:document-node-count document) 0)
                                       (p (eikonal.document:document-node-count document) 0))
                             :nodes (list (eikonal.document:make-block
                                           :heading
                                           (list (eikonal.document:make-text-run "Title")))))
  (check "插入标题块"
         (eq (eikonal.document:node-block-kind
              (eikonal.document:document-node-at
               document (1- (eikonal.document:document-node-count document))))
             :heading))
  ;; 只读 session 拒绝编辑，但不产生事务
  (let ((read-only (eikonal.editor.api:make-document-session
                    document
                    :mode (eikonal.editor.api:find-mode "eikon-mode")
                    :backend :tree :read-only t)))
    (check "只读 eikon session 拒绝编辑"
           (not-allowed-condition
            (lambda ()
              (eikonal.editor.api:session-edit
               read-only :insert-text
               :range (r (p 0 0) (p 0 0)) :nodes "X")))))
  ;; P4 第一步：空公式插入后，光标/焦点都落在文档里的那个节点上。
  (let* ((formula (eikonal.math:insert-formula-at-caret :session session))
         (view-state (eikonal.editor.api:session-view-state session))
         (state (eikonal.math:ensure-formula-edit-state view-state))
         (caret (eikonal.editor.api:view-state-caret view-state))
         (index (eikonal.document:document-position-index caret)))
    (check "insert-formula-at-caret 返回公式"
           (typep formula 'eikonal.math:formula))
    (check "插入的是空公式"
           (equal (eikonal.math:formula-expression formula) '(empty))
           (format nil "~s" (eikonal.math:formula-expression formula)))
    (check "插入节点在光标处"
           (and (eq (eikonal.document:node-kind
                     (eikonal.document:document-node-at document index))
                    :inline-object)
                (eq (eikonal.document:node-object
                     (eikonal.document:document-node-at document index))
                    formula)))
    ;; 直接调用数学 API 时，当前文档不是这条 session 的文档；状态按下标解析
    ;; 需要 *FORMULA-EDIT-DOCUMENT* 指向它（真实命令循环里由 current session 给）。
    (let ((eikonal.math::*formula-edit-document* document))
      (check "插入后编辑状态指向新公式"
             (eq (eikonal.math:formula-edit-state-formula state) formula))
      (check "插入后焦点在公式根"
             (null (eikonal.math:formula-edit-state-path state)))
      ;; 文档 undo 删掉插入的公式后，编辑状态不能继续抓着缓存对象。
      (eikonal.editor.api:session-undo session)
      (eikonal.math:formula-edit-state-refresh state)
      (check "撤销插入后编辑状态失活"
             (null (eikonal.math:formula-edit-state-formula state)))
      (eikonal.editor.api:session-redo session)
      (check "重做插入后编辑状态重新对上"
             (eq (eikonal.math:formula-edit-state-formula state) formula))
      ;; C-m / C-M 是同一个插入路径的两个数学样式（用户 2026-11-21）。
      (let ((inline (eikonal.math:insert-formula-at-caret
                     :session session :style :inline))
            (display (eikonal.math:insert-formula-at-caret
                      :session session :style :display)))
        (check "insert-formula-at-caret :style :inline 得到行内公式"
               (eq (eikonal.math:formula-style inline) :inline)
               (format nil "~s" (eikonal.math:formula-style inline)))
        (check "insert-formula-at-caret :style :display 得到 display 公式"
               (eq (eikonal.math:formula-style display) :display)
               (format nil "~s" (eikonal.math:formula-style display))))
      ;; 用户 2026-11-22：删掉再 C-m 不能把上一轮没提交完的键入串接上（否则 f,删,C-m,f
      ;; 会打成 ff）。状态按节点下标重对对象，同一下标上的新公式会被认成「还是那个」。
      (let ((state (eikonal.math:ensure-formula-edit-state
                    (eikonal.editor.api:session-view-state session))))
        (setf (eikonal.math:formula-edit-state-typing state) "f")
        (eikonal.math:insert-formula-at-caret :session session)
        (check "新公式不继承上一轮的键入串"
               (string= "" (eikonal.math:formula-edit-state-typing state))
               (format nil "~s" (eikonal.math:formula-edit-state-typing state)))))))

;;; ---------------------------------------------------------------------------
;;; 3b. 嵌入文档：按引用保存；导入才铺平
;;; ---------------------------------------------------------------------------

(defparameter *embedded-source* (merge-pathnames "chapter.eikon" *dir*))
(with-open-file (out *embedded-source* :direction :output :if-exists :supersede
                                      :external-format :utf-8)
  (format out "(preamble :version 1 :requires (\"eikonal.math\"))~%(eikonal.base:document \"chapter body\" :line (eikonal.math:math-formula (eikonal.math:seq 'y #\\= 2)))~%"))

(let* ((document (eikonal.eikon:make-eikon-document
                  :nodes (list (eikonal.document:make-text-run "target "))))
       (session (eikonal.editor.api:make-document-session
                 document
                 :mode (eikonal.editor.api:find-mode "eikon-mode")
                 :backend :tree)))
  ;; 引用：只存 path/title，不内联内容。
  (eikonal.eikon::eikon-insert-node
   (eikonal.document:make-inline-object
    (eikonal.eikon:make-embedded-document
     :path "chapter.eikon" :title "Chapter"))
   session)
  (let ((node (eikonal.document:document-node-at
               document (1- (eikonal.document:document-node-count document))))
        (path (merge-pathnames "embedded-ref.eikon" *dir*)))
    (declare (ignore node))
    (check "嵌入文档插入后是 embedded-document 节点"
           (typep (eikonal.document:node-object
                   (eikonal.document:document-node-at document 0))
                  'eikonal.eikon:embedded-document-object))
    (eikonal.eikon:eikon-document-save document path)
    (let ((back (eikonal.eikon:eikon-document-load path)))
      (let ((object (eikonal.document:node-object
                     (eikonal.document:document-node-at back 0))))
        (check "嵌入文档保存为引用（path/title 原样）"
               (and (string= "chapter.eikon"
                             (eikonal.eikon:embedded-document-path object))
                    (string= "Chapter" (eikonal.eikon:embedded-document-title object))))
        (check "引用没有把目标正文内联进来"
               (not (search "chapter body"
                            (uiop:read-file-string path :external-format :utf-8)))))))
  ;; 导入：把目标页面铺平插入。
  (let ((count (eikonal.eikon::eikon-import-document-path *embedded-source* session)))
    (check "导入返回插入节点数" (plusp count))
    (check "导入后正文出现目标页面的文本"
           (search "chapter body" (eikonal.document:document-plain-text document)))
    (check "导入后公式对象也在"
           (loop for index from 0 below (eikonal.document:document-node-count document)
                 for node = (eikonal.document:document-node-at document index)
                 thereis (and (eq (eikonal.document:node-kind node) :inline-object)
                              (typep (eikonal.document:node-object node)
                                     'eikonal.math:formula))))))

;;; ---------------------------------------------------------------------------
;;; 4. 旧 `.eik` 后缀退役：不再注册格式，不再自动进 eikon-mode
;;; ---------------------------------------------------------------------------

(defparameter *legacy-path* (merge-pathnames "legacy.eik" *dir*))
(with-open-file (out *legacy-path* :direction :output :if-exists :supersede
                                  :external-format :utf-8)
  (format out "(preamble :version 1 :requires ())~%(eikonal.base:document \"legacy\" :line \"body\")~%"))

(check "退役后 .eik 没有注册格式"
       (null (eikonal.editor.api:document-format-for-path *legacy-path*)))
(check "退役后 .eik 不再当 document 文件"
       (not (eikonal.editor.api:document-file-p *legacy-path*)))
(check "退役后 .eik 不自动进 eikon-mode"
       (not (eq (eikonal.editor.api:find-mode-for-pathname *legacy-path*)
                (eikonal.editor.api:find-mode "eikon-mode"))))

;;; ---------------------------------------------------------------------------
;;; 5. 缺包对象：保存逐字保真（eikon 文件里的 missing package 形式）
;;; ---------------------------------------------------------------------------

(defparameter *foreign-path* (merge-pathnames "foreign.eikon" *dir*))
(with-open-file (out *foreign-path* :direction :output :if-exists :supersede
                                  :external-format :utf-8)
  (format out "(preamble :version 1 :requires (\"eikonal.nosuch\"))~%(eikonal.base:document \"x\" (eikonal.nosuch:make-thing   \"y\"))~%"))
(defparameter *foreign-document* (eikonal.eikon:eikon-document-load *foreign-path*))
(check "缺包形式成为 :placeholder 占位"
       (eq (eikonal.document:document-object-kind
            (eikonal.document:node-object
             (eikonal.document:document-node-at *foreign-document* 1)))
           :placeholder))
(check "缺包页面默认只读"
       (eikonal.editor.api:tree-document-read-only-p *foreign-document*))
(defparameter *foreign-out* (merge-pathnames "foreign-out.eikon" *dir*))
;; 占位页面默认只读；保存是显式动作，先关掉只读（UI 里对应「仍然保存」）。
(setf (eikonal.editor.api:tree-document-read-only-p *foreign-document*) nil)
(eikonal.eikon:eikon-document-save *foreign-document* *foreign-out*)
(let ((text (uiop:read-file-string *foreign-out* :external-format :utf-8)))
  (check "缺包对象 source 写回"
         (search "(eikonal.nosuch:make-thing \"y\")" text)
         text))

;;; ---------------------------------------------------------------------------
;;; 6. 两窗公式状态独立；预览/帮助没有状态就不画结构光标
;;; ---------------------------------------------------------------------------

(defparameter *formula* (eikonal.math:math-formula (eikonal.math:frac (eikonal.math:plus 'a 'b) 'c)))
(defparameter *view-a* (eikonal.editor.api:make-view-state))
(defparameter *view-b* (eikonal.editor.api:make-view-state))
(defparameter *state-a* (eikonal.math:ensure-formula-edit-state *view-a*))
(defparameter *state-b* (eikonal.math:ensure-formula-edit-state *view-b*))
(eikonal.math:formula-editor-focus *state-a* *formula* '(0 1))
(eikonal.math:formula-editor-focus *state-b* *formula* '(1))
(check "同一公式两窗各有焦点路径"
       (and (equal (eikonal.math:formula-editor-path *state-a*) '(0 1))
            (equal (eikonal.math:formula-editor-path *state-b*) '(1))))
(eikonal.math:formula-editor-type-character *state-a* #\z)
(check "A 窗键入只改它自己的状态"
       (equal (eikonal.math:formula-expression *formula*) '(frac (+ a z) c)))
(check "预览/帮助没有公式状态，不画结构光标"
       (not (eikonal.math:formula-editor-visible-p nil *formula*)))
(check "另一个 view 指向同一公式时画它自己的光标"
       (and (eikonal.math:formula-editor-visible-p *state-b* *formula*)
            (equal (eikonal.math:formula-editor-path *state-b*) '(1))))
(eikonal.math:formula-editor-deactivate *state-b*)
(check "关 B 窗不影响 A 窗的目标"
       (eq (eikonal.math:formula-edit-state-formula *state-a*) *formula*))

;;; ---------------------------------------------------------------------------
;;; 8. 块内公式：对象身份不变，document undo 仍能回退/重做
;;; ---------------------------------------------------------------------------

(let* ((formula (eikonal.math:math-formula (eikonal.math:empty)))
       (block (eikonal.document:make-block
               :quote
               (list (eikonal.document:make-text-run "x")
                     (eikonal.document:make-inline-object formula))))
       (document (eikonal.document:make-simple-document :nodes (list block)))
       (session (eikonal.editor.api:make-document-session
                 document
                 :mode (eikonal.editor.api:find-mode "eikon-mode")
                 :backend :tree))
       (view (eikonal.editor.api:session-view-state session))
       (state (eikonal.math:ensure-formula-edit-state view)))
  (eikonal.math:formula-editor-focus state formula nil)
  (let ((eikonal.math::*formula-edit-document* document))
    (eikonal.base::%with-session-transaction (session document)
      (eikonal.math:formula-editor-type-character state #\a)))
  (check "块内公式可键入" (eq (eikonal.math:formula-expression formula) 'a))
  (check "块内公式保持对象身份"
         (eq (eikonal.document:node-object
              (second (eikonal.document:node-children
                       (eikonal.document:document-node-at document 0))))
             formula))
  (check "块内公式可 document undo"
         (progn (eikonal.editor.api:session-undo session)
                (equal (eikonal.math:formula-expression formula) '(empty))))
  (check "块内公式可 document redo"
         (progn (eikonal.editor.api:session-redo session)
                (eq (eikonal.math:formula-expression formula) 'a))))

;; 2026-11-25 用户：「输入任何字符都报 invalid number of arguments: 3」——
;; UNDO-AMALGAMATING-COMMAND-P 里 (member ...) 的右括号放错，:test 落到了 NOT 上。
(let ((predicate (find-symbol "UNDO-AMALGAMATING-COMMAND-P"
                              :eikonal.editor.base))
      ;; GP1.1 后插入命令住在 SURFACE；辅助查找按新家到旧家。
      (insert (or (find-symbol "COM-DOCUMENT-EDITOR-INSERT"
                               :eikonal.editor.surface)
                  (find-symbol "COM-DOCUMENT-EDITOR-INSERT"
                               :eikonal.editor.base))))
  (check "打字命令的换行判断不把 :test 误传给 NOT"
         (and predicate insert
              (funcall predicate (list insert #\f))
              (not (funcall predicate (list insert #\Newline)))
              (not (funcall predicate (list insert #\Return))))
         "ordinary char should amalgamate; Newline/Return should not"))

(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(report-audit :label "检查")
(finish-output)

;; 显式退出：surface 测试里有 frame 线程，SBCL 偶尔不会在 load 结束后自己退。
(uiop:quit (if (zerop *failures*) 0 1))
