;;; `.eikon` 在主窗格/分窗里的真实 surface 回归：tree session、
;;; 两窗公式编辑状态、line view 回退。旧 `.eik` 已退役，不再有只读 legacy surface。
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

(defun editor-command (name)
  "取编辑器命令符号（测试用；不把内部表暴露进包）。

GP1.1 之后 document 命令住在 EIKONAL.EDITOR.SURFACE；这里按新家到旧家找，
避免测试辅助函数把包迁移误报成功能失败。
"
  (or (find-symbol (string-upcase name) :eikonal.editor.surface)
      (find-symbol (string-upcase name) :eikonal.editor.base)
      (error "找不到命令 ~a" name)))

(defparameter *dir* (merge-pathnames "eikonal-eikon-surface/"
                                     (uiop:temporary-directory)))
(when (uiop:directory-exists-p *dir*)
  (uiop:delete-directory-tree *dir* :validate t))
(ensure-directories-exist *dir*)

(defun wait-until (predicate &key (seconds 20))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun read-file (path)
  (uiop:read-file-string path :external-format :utf-8))

(defun write-file (path text)
  (with-open-file (out path :direction :output :if-exists :supersede
                            :if-exists :supersede :external-format :utf-8)
    (write-string text out))
  path)

;;; ---------------------------------------------------------------------------
;;; 1. `.eikon` 在主窗格：tree session、编辑、保存、line view、分窗
;;; ---------------------------------------------------------------------------

(defparameter *path* (merge-pathnames "surface.eikon" *dir*))
(write-file *path*
            (format nil "(preamble :version 1 :requires (\"eikonal.math\"))~%(document \"hello \" (eikonal.math:math (eikonal.math:seq #\\x #\\= 1)) \" world\")~%"))

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikon surface audit"))

(unwind-protect
     (progn
       (wait-until (lambda () (eikonal.editor.api:editor-window *frame*)))
       ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
       (wait-until (lambda () (ignore-errors (eikonal.clim:frame-panes *frame*))))
       (sleep 0.5)
       (let ((eikonal.clim:*application-frame* *frame*))
         (eikonal.editor.api:open-path (namestring *path*)))
       (let* ((surface (eikonal.editor.api:frame-main-surface-pane *frame*))
              (session (and surface
                            (eikonal.editor.api:document-surface-session surface))))
         (check ".eikon 打开为 tree surface" (not (null surface)))
         (check ".eikon session 用 eikon-mode"
                (eq (eikonal.editor.api:session-mode session)
                    (eikonal.editor.api:find-mode "eikon-mode")))
         (check ".eikon session 用 :tree backend"
                (eq (eikonal.editor.api:session-backend session) :tree))
         (check ".eikon session 可编辑"
                (not (eikonal.editor.api:session-read-only-p session)))
         ;; 用户 2026-11-24：公式右侧按 Backspace 应进入公式逐格删，不能把整个
         ;; inline-object 节点删掉；C-Backspace 才是整块删除。
         (let* ((document (eikonal.editor.api:session-document session))
                (view-state (eikonal.editor.api:session-view-state session))
                (state (eikonal.math:ensure-formula-edit-state view-state))
                (formula-index
                  (loop for index from 0 below
                        (eikonal.document:document-node-count document)
                        for node = (eikonal.document:document-node-at document index)
                        when (and (eq (eikonal.document:node-kind node) :inline-object)
                                  (typep (eikonal.document:node-object node)
                                         'eikonal.math:formula))
                          return index))
                (formula (and formula-index
                              (eikonal.document:node-object
                               (eikonal.document:document-node-at
                                document formula-index)))))
           (eikonal.math:formula-editor-deactivate state)
           (setf (eikonal.editor.api:view-state-caret view-state)
                 (eikonal.document:make-document-position
                  (1+ formula-index) 0))
           (let ((eikonal.clim:*application-frame* *frame*))
             (funcall (editor-command "COM-DOCUMENT-EDITOR-BACKSPACE")))
           (check "公式右侧 Backspace 进入公式并逐格删"
                  (and (= (eikonal.document:document-node-count document) 3)
                       (eq (eikonal.document:node-kind
                            (eikonal.document:document-node-at document formula-index))
                           :inline-object)
                       (equal (eikonal.math:formula-expression formula)
                              '(list x = (empty))))
                  (format nil "expr=~s count=~d"
                          (and formula (eikonal.math:formula-expression formula))
                          (eikonal.document:document-node-count document)))
           (check "公式右侧 Backspace 后公式编辑状态可见"
                  (eq (eikonal.math:formula-edit-state-formula state) formula))
           ;; 把刚才删掉的 1 打回去，别影响后面的测试。
           (eikonal.math:formula-editor-type-character state #\1)
           (eikonal.math:formula-editor-exit state :view-state view-state)
           ;; CM2.2：C-k 在公式里清当前格内容、保留槽；不落到文档 kill。
           (let ((eikonal.clim:*application-frame* *frame*))
             (eikonal.math:formula-editor-focus state formula '(2)))
           (let ((eikonal.clim:*application-frame* *frame*))
             (funcall (editor-command "COM-DOCUMENT-EDITOR-KILL-LINE")))
           (check "C-k 清公式当前格内容、保留槽"
                  (and (= (eikonal.document:document-node-count document) 3)
                       (equal (eikonal.math:formula-expression formula)
                              '(list x = (empty))))
                  (format nil "expr=~s count=~d"
                          (eikonal.math:formula-expression formula)
                          (eikonal.document:document-node-count document)))
           (check "C-k 后公式结构焦点仍在"
                  (eq (eikonal.math:formula-edit-state-formula state) formula))
           ;; 空槽上再按 C-k 仍由对象消费，不删文档节点。
           (let ((eikonal.clim:*application-frame* *frame*))
             (funcall (editor-command "COM-DOCUMENT-EDITOR-KILL-LINE")))
           (check "空槽上再按 C-k 不删文档节点"
                  (= (eikonal.document:document-node-count document) 3))
           (eikonal.math:formula-editor-type-character state #\1)
           ;; CM2.2：C-↓ 段落移动先退出公式，再移动文档光标。
           (let ((eikonal.clim:*application-frame* *frame*))
             (eikonal.math:formula-editor-focus state formula '(2)))
           (let* ((caret-before (eikonal.editor.api:view-state-caret view-state))
                  (eikonal.clim:*application-frame* *frame*))
             (funcall (editor-command "COM-DOCUMENT-SURFACE-FORWARD-PARAGRAPH"))
             (check "段落移动后公式结构焦点已退出"
                    (null (eikonal.math:formula-edit-state-formula state)))
             (check "段落移动确实移动了文档光标"
                    (not (eql caret-before
                              (eikonal.editor.api:view-state-caret view-state)))))
           (eikonal.math:formula-editor-deactivate state))
         ;; 编辑并保存
         (eikonal.editor.api:session-edit
          session :insert-text
          :range (eikonal.document:make-document-range
                  (eikonal.document:make-document-position 0 6)
                  (eikonal.document:make-document-position 0 6))
          :nodes "EIKON")
         ;; 内部命令 COM-DOCUMENT-EDITOR-SAVE 不导出（C 类）；走它的公共实现
         ;; TREE-DOCUMENT-SAVE（v12 之前的稳定面），保存动作与结果不变。
         (eikonal.editor.api:tree-document-save (eikonal.editor.api:session-document session))
         (check "存盘写回 .eikon"
                (search "EIKON" (read-file *path*)))
         ;; 分窗：同一 document、不同 session
         (let* ((second (eikonal.editor.api:split-window-in-frame
                         *frame* :horizontal
                         (eikonal.editor.api:editor-window *frame*)))
                (second-session (and second
                                     (eikonal.editor.api:document-surface-session
                                      second))))
           (check "同一 .eikon 能分窗" (not (null second-session)))
           (check "分窗是独立 session、同一 document"
                  (and (not (eq second-session session))
                       (eq (eikonal.editor.api:session-document second-session)
                           (eikonal.editor.api:session-document session)))))
         ;; 两个 session 各自的公式编辑状态独立。
         (let* ((document (eikonal.editor.api:session-document session))
                (formula-node
                  (loop for index from 0 below (eikonal.document:document-node-count document)
                        for node = (eikonal.document:document-node-at document index)
                        when (and (eq (eikonal.document:node-kind node) :inline-object)
                                  (typep (eikonal.document:node-object node)
                                         'eikonal.math:formula))
                          return node))
                (formula (and formula-node
                              (eikonal.document:node-object formula-node)))
                (state-a (eikonal.math:ensure-formula-edit-state
                          (eikonal.editor.api:session-view-state session)))
                (second (eikonal.editor.api:frame-main-surface-extra-panes *frame*))
                (second-session (and second
                                     (eikonal.editor.api:document-surface-session
                                      (first second))))
                (state-b (and second-session
                              (eikonal.math:ensure-formula-edit-state
                               (eikonal.editor.api:session-view-state second-session)))))
           (check "主窗格找到公式" (not (null formula)))
           (when (and formula state-b)
             (eikonal.math:formula-editor-focus state-a formula nil)
             (eikonal.math:formula-editor-focus state-b formula '(2))
             (check "两窗公式焦点独立"
                    (and (null (eikonal.math:formula-editor-path state-a))
                         (equal (eikonal.math:formula-editor-path state-b) '(2))))
             (eikonal.math:formula-editor-type-character state-b #\2)
             (check "B 窗键入只改 B 的目标"
                    (equal (eikonal.math:formula-expression formula) '(list x = 2)))
             (check "A 窗仍指向自己的路径（root），B 不污染它"
                    (eikonal.math:formula-editor-visible-p state-a formula))
             (eikonal.math:formula-editor-focus state-b formula '(0))
             (eikonal.math:formula-editor-mark state-b)
             (eikonal.math:formula-editor-focus state-b formula '(1))
             (check "真实 surface 里选区覆盖两个叶"
                    (equal (eikonal.math:formula-selection-paths state-b)
                           '((0) (1))))
             (check "带选区刷新主窗格不报错"
                    (handler-case
                        (progn (eikonal.editor.api:refresh-current-pane *frame*) t)
                      (error () nil)))
             (eikonal.math:formula-editor-clear-mark state-b)
             (eikonal.math:formula-editor-deactivate state-a)
             (check "退出 A 窗后它不再画结构光标"
                    (not (eikonal.math:formula-editor-visible-p state-a formula)))))
         ;; P4：主窗格 surface 上插入空公式，光标/焦点落到文档节点；随后在
         ;; 该 view 的编辑状态里键入，文档里的公式对象跟着变。
         (let* ((document (eikonal.editor.api:session-document session))
                (view-state (eikonal.editor.api:session-view-state session))
                (formula (eikonal.math:insert-formula-at-caret :session session))
                (state (eikonal.math:ensure-formula-edit-state view-state))
                (index (eikonal.math:formula-edit-state-node-index state)))
           (check "surface 插入空公式"
                  (and (typep formula 'eikonal.math:formula)
                       (equal (eikonal.math:formula-expression formula)
                              '(empty))))
           (let ((eikonal.math::*formula-edit-document* document))
             (eikonal.math:formula-editor-type-character state #\x)
             (let ((node (eikonal.document:document-node-at document index)))
               (check "surface 公式键入更新文档对象"
                      (and (eq (eikonal.document:node-kind node) :inline-object)
                           (equal (eikonal.math:formula-expression
                                   (eikonal.document:node-object node))
                                  'x))))
             ;; 用户 2026-11-22：在公式里再按 C-m 退出，光标落到公式末尾。
             (let ((exit-index (1+ (eikonal.math:formula-edit-state-node-index state))))
               (check "公式里再按 C-m：光标退出到公式后"
                      (and (eikonal.math:formula-editor-exit state :view-state view-state)
                           (let ((caret (eikonal.editor.api:view-state-caret view-state)))
                             (and (= (eikonal.document:document-position-index caret)
                                     exit-index)
                                  (zerop (eikonal.document:document-position-offset
                                          caret)))))
                      (format nil "expect=~s caret=~s" exit-index
                              (eikonal.editor.api:view-state-caret view-state))))
             ;; 用户 2026-11-22：连打两个字符都要进公式。以前第一次提交把文档光标挪到
             ;; 节点之后，第二个字符就变成公式后面的正文。这里插一条新公式从头打。
             (let ((eikonal.clim:*application-frame* *frame*))
               (let* ((fresh (eikonal.math:insert-formula-at-caret :session session))
                      (fresh-index
                        (eikonal.math::formula-node-index-in document fresh)))
                 ;; 走真实路径：命令按**光标处的对象**分派，第二个字符在光标跑偏后就
                 ;; 会变成正文 —— 直接拿对象调方法测不出这个 bug。
                 (funcall (editor-command "COM-DOCUMENT-EDITOR-INSERT") #\a)
                 (funcall (editor-command "COM-DOCUMENT-EDITOR-INSERT") #\b)
                 (let ((caret (eikonal.editor.api:view-state-caret view-state))
                       (node-object
                         (eikonal.document:node-object
                          (eikonal.document:document-node-at document fresh-index)))
                       (expr (eikonal.math:formula-expression
                              (eikonal.document:node-object
                               (eikonal.document:document-node-at document fresh-index)))))
                   (check "真实键入保持公式对象身份"
                          (eq fresh node-object))
                   (check "连打两个字符都进公式、光标不离开节点"
                          (and (= (eikonal.document:document-position-index caret)
                                  fresh-index)
                               ;; MI1：连续字母是标识符 AB（以前是直立 TEXT "ab"）。
                               (symbolp expr)
                               (string-equal (symbol-name expr) "AB"))
                          (format nil "caret=~s expr=~s" caret expr)))
                 ;; 用户 2026-11-22：在公式里按 Enter 是「打完这块公式、在它**后面**
                 ;; 换行」。以前 line-break 插在公式前面，公式被顶到下一行（页面里成了
                 ;; `(document :line (formula …) :line :line)`）。
                 (funcall (editor-command "COM-DOCUMENT-EDITOR-NEWLINE"))
                 (let* ((caret (eikonal.editor.api:view-state-caret view-state))
                        (break-index (1+ fresh-index))
                        (break (eikonal.document:document-node-at document break-index)))
                   (check "公式里按 Enter：换行落在公式之后，不是前面"
                          (and (eq (eikonal.document:node-kind break) :line-break)
                               (eq (eikonal.document:node-kind
                                    (eikonal.document:document-node-at
                                     document fresh-index))
                                   :inline-object)
                               (>= (eikonal.document:document-position-index caret)
                                   break-index))
                          (format nil "caret=~s break=~s"
                                  caret (and break (eikonal.document:node-kind break)))))))
             ;; 方向键落到公式上会「进入」这块区域（从左边来落在第一个格）。
             (let ((eikonal.clim:*application-frame* *frame*))
               (check "方向键落到公式上会进入公式"
                      (let ((object (eikonal.document:node-object
                                     (eikonal.document:document-node-at
                                      document index))))
                        (and (eikonal.editor.api:inline-object-enter object :right)
                             (eq (eikonal.math:formula-edit-state-formula
                                  (eikonal.math:ensure-formula-edit-state view-state))
                                 object)))
                      (format nil "state=~s"
                              (eikonal.math:formula-edit-state-formula
                               (eikonal.math:ensure-formula-edit-state view-state)))))))
         ;; 用户 2026-11-25：页面已在最末尾时按 Esc 开聊天列，编辑区变窄重排；
         ;; 滚动位置应继续贴住新页面的底部，而不是停在旧页面的绝对偏移上。
         (let* ((document (eikonal.editor.api:session-document session))
                (view-state (eikonal.editor.api:session-view-state session))
                (end (eikonal.document:document-end-position document))
                (long-text
                  (with-output-to-string (out)
                    (dotimes (i 80)
                      (format out "scroll anchor line ~d~%" i)))))
           (eikonal.editor.api:session-edit
            session :insert-text
            :range (eikonal.document:make-document-range end end)
            :nodes long-text)
           (eikonal.editor.base::set-chat-visible *frame* nil)
           (let ((limit (eikonal.editor.base::document-surface-scroll-limit
                         (eikonal.editor.api:frame-main-surface-pane *frame*))))
             (setf (eikonal.base:view-state-scroll view-state) limit)
             (check "长页面在聊天列收起时有可滚动范围" (plusp limit)
                    (format nil "limit=~s" limit))
             (eikonal.editor.base::set-chat-visible *frame* t)
             (let ((new-limit
                     (eikonal.editor.base::document-surface-scroll-limit
                      (eikonal.editor.api:frame-main-surface-pane *frame*))))
               (check "开聊天列后仍贴住页面末尾"
                      (= (eikonal.base:view-state-scroll view-state)
                         new-limit)
                      (format nil "scroll=~s limit=~s"
                              (eikonal.base:view-state-scroll view-state)
                              new-limit)))))

         ;; line view 回退，再切回同一棵树
         (let ((document (eikonal.editor.api:session-document session)))
           (eikonal.editor.api:return-main-document-surface *frame*)
           ;; T8d-3：主编区始终是 surface，line view 只是同一块窗格换只读 session。
           (check "回 line view 仍是同一块 surface（只读 session）"
                  (and (typep (eikonal.editor.api:editor-window *frame*)
                              'eikonal.editor.api:document-surface-pane)
                       (eikonal.editor.api:session-read-only-p
                        (eikonal.editor.api:document-surface-session
                         (eikonal.editor.api:editor-window *frame*)))))
           (let ((again (eikonal.editor.api:open-main-document-surface *frame*)))
             (check "切回 surface"
                    (typep again 'eikonal.editor.api:document-surface-pane))
             (check "切回复用同一棵 document"
                    (eq (eikonal.editor.api:session-document
                         (eikonal.editor.api:document-surface-session again))
                        document))))))
  ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.5)
  ; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

; swallow-ok: 测试辅助清理/teardown 或测试探针诊断回落；测试断言结果已确定
(ignore-errors (uiop:delete-directory-tree *dir* :validate t))
(report-audit :label "检查")
(finish-output)

;; 显式退出：surface 测试里有 frame 线程，SBCL 偶尔不会在 load 结束后自己退。
(sb-ext:exit :code (if (zerop *failures*) 0 1) :abort t)
