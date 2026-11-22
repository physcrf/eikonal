;;; 审计 14：按名字切缓冲区（C-x b）。
;;;
;;; 这里验的是**纯逻辑**（不开窗、不建 frame）：
;;;
;;;   * COMPLETE-STRING / LONGEST-COMMON-PREFIX：迷你缓冲 TAB 补全的规则（只有一个候选
;;;     就整个补上，否则补到最长公共前缀，补不动就说没补动）；
;;;   * BUFFER-FOR-NAME：名字 → 缓冲区（精确、大小写敏感、没有给 NIL）；
;;;   * NOTE-BUFFER-IN-HISTORY：最近用过的缓冲区那张表（去重、挪到最前、摘掉聊天输入框）；
;;;   * CHOOSE-OTHER-BUFFER：空输入的默认值（历史优先、跳过已经关掉的、退回标签顺序）；
;;;   * 按键与命令：C-x b 真的绑到 COM-SWITCH-TO-BUFFER-BY-NAME，而且这条命令**没有必填
;;;     参数**（有的话按键会去 ACCEPT 一个 buffer presentation —— 那条路在迷你缓冲上
;;;     不可用，见 READ-MINIBUFFER-LINE 的文档字符串）。
;;;
;;; 真窗口那一路（读名字、TAB、空输入、开新缓冲区）在 DEV/REPL/CHECK-LIVE-BUFFER-SWITCH.LISP。
;;;
;;;   sbcl --non-interactive --load check-buffer-switch.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

;;; ---------------------------------------------------------------------------
;;; 1. 补全规则
;;; ---------------------------------------------------------------------------

(let ((completions '("alpha" "alpine" "beta")))
  (multiple-value-bind (result changed-p)
      (eikonal.editor.base::complete-string "al" completions)
    (check "多个候选：补到最长公共前缀" (string= result "alp")
           (format nil "~s ~s" result changed-p))
    (check "补动了要给 T" (and changed-p t)))
  (multiple-value-bind (result changed-p)
      (eikonal.editor.base::complete-string "beta" completions)
    (check "打的正好是唯一候选的完整名字：没补动"
           (and (string= result "beta") (null changed-p))
           (format nil "~s ~s" result changed-p)))
  (multiple-value-bind (result changed-p)
      (eikonal.editor.base::complete-string "be" completions)
    (check "唯一候选（还没打完）：补成整个名字" (and (string= result "beta") changed-p)
           (format nil "~s ~s" result changed-p)))
  (multiple-value-bind (result changed-p)
      (eikonal.editor.base::complete-string "zz" completions)
    (check "没有候选：原样返回、没补动" (and (string= result "zz") (null changed-p))
           (format nil "~s ~s" result changed-p)))
  (multiple-value-bind (result changed-p)
      (eikonal.editor.base::complete-string "" completions)
    (check "空输入：补到全部候选的最长公共前缀（这里是空）"
           (and (string= result "") (null changed-p))
           (format nil "~s ~s" result changed-p)))
  (multiple-value-bind (result changed-p)
      (eikonal.editor.base::complete-string "A" completions)
    (check "大小写敏感：\"A\" 对 \"alpha\" 不算匹配"
           (and (string= result "A") (null changed-p))
           (format nil "~s ~s" result changed-p)))
  (multiple-value-bind (result changed-p)
      (eikonal.editor.base::complete-string "alphabet" completions)
    (check "候选比输入短：不算匹配，原样返回"
           (and (string= result "alphabet") (null changed-p))
           (format nil "~s ~s" result changed-p)))
  (multiple-value-bind (result changed-p)
      (eikonal.editor.base::complete-string "文" '("文档一" "文档二"))
    (check "汉字按字符补（不会砍出半个字符）" (and (string= result "文档") changed-p)
           (format nil "~s ~s" result changed-p))))

;; 已经就在最长公共前缀上：补不动（候选自己也在被比的一侧，见 COMPLETION-COMMON-PREFIX 注释）。
(multiple-value-bind (result changed-p)
    (eikonal.editor.base::complete-string "alp" '("alpha" "alpine"))
  (check "已经是最长公共前缀：只说没补动"
         (and (string= result "alp") (null changed-p))
         (format nil "~s ~s" result changed-p)))

(check "最长公共前缀：没有公共字符给空串"
       (string= (eikonal.base:completion-common-prefix '("abc" "def")) ""))
(check "最长公共前缀：只剩一个候选时就是它自己"
       (string= (eikonal.base:completion-common-prefix '("solo")) "solo"))
(check "最长公共前缀：空表给空串"
       (string= (eikonal.base:completion-common-prefix '()) ""))
(check "最长公共前缀：候选里有空串时给空串"
       (string= (eikonal.base:completion-common-prefix '("" "abc")) ""))

;;; ---------------------------------------------------------------------------
;;; 2. 名字 → 缓冲区
;;; ---------------------------------------------------------------------------

(defun named-buffers (&rest names)
  (loop for name in names
        collect (let ((buffer (eikonal.base:make-empty-standard-buffer)))
                  (setf (eikonal.esclados.utils:name buffer) name)
                  buffer)))

(let* ((buffers (named-buffers "one" "two" "three"))
       (two (second buffers)))
  (check "按名字精确找到" (eq (eikonal.editor.base::buffer-for-name "two" buffers) two))
  (check "没有这个名字给 NIL" (null (eikonal.editor.base::buffer-for-name "four" buffers)))
  (check "大小写敏感：\"TWO\" 找不到" (null (eikonal.editor.base::buffer-for-name "TWO" buffers)))
  (check "空名字给 NIL" (null (eikonal.editor.base::buffer-for-name "" buffers)))
  (check "空表给 NIL" (null (eikonal.editor.base::buffer-for-name "two" '())))
  (check "名字是前缀也算找不到（要精确）"
         (null (eikonal.editor.base::buffer-for-name "tw" buffers))))

;;; ---------------------------------------------------------------------------
;;; 3. 最近用过的缓冲区那张表
;;; ---------------------------------------------------------------------------

(let* ((buffers (named-buffers "one" "two" "three"))
       (one (first buffers)) (two (second buffers)) (three (third buffers))
       (input (eikonal.base:make-empty-standard-buffer)))
  (check "记一块新缓冲区：它在最前"
         (equal (eikonal.editor.base::note-buffer-in-history one '() input)
                (list one)))
  (check "再记一块：新的一块在最前"
         (equal (eikonal.editor.base::note-buffer-in-history two (list one) input)
                (list two one)))
  (check "重复记同一块：挪到最前，不留两份"
         (equal (eikonal.editor.base::note-buffer-in-history one (list two one three) input)
                (list one two three)))
  (check "聊天输入框那块永远进不来（已有的也摘掉）"
         (equal (eikonal.editor.base::note-buffer-in-history three (list input one) input)
                (list three one))))

;;; ---------------------------------------------------------------------------
;;; 4. 空输入的默认值（「另一个缓冲区」）
;;; ---------------------------------------------------------------------------

(let* ((buffers (named-buffers "one" "two" "three"))
       (one (first buffers)) (two (second buffers)) (three (third buffers)))
  (check "历史优先：最近用过的那块"
         (eq (eikonal.editor.base::choose-other-buffer one buffers (list two)) two))
  (check "历史里是当前那块就跳过"
         (eq (eikonal.editor.base::choose-other-buffer one buffers (list one two)) two))
  (check "历史里已经关掉的（不在 BUFFERS 里）也跳过"
         (eq (eikonal.editor.base::choose-other-buffer
              one buffers (list (eikonal.base:make-empty-standard-buffer) three))
             three))
  (check "没有历史：标签顺序里的下一个"
         (eq (eikonal.editor.base::choose-other-buffer one buffers '()) two))
  (check "当前是最后一个又没有历史：绕回第一个"
         (eq (eikonal.editor.base::choose-other-buffer three buffers '()) one))
  (check "当前不在 BUFFERS 里：给第一个"
         (eq (eikonal.editor.base::choose-other-buffer
              (eikonal.base:make-empty-standard-buffer) buffers '())
             one))
  (check "只有一块：给的就是它（外层 OTHER-BUFFER 会因此给 NIL）"
         (eq (eikonal.editor.base::choose-other-buffer one (list one) '()) one)))

;;; ---------------------------------------------------------------------------
;;; 5. 按键、命令、命令表
;;; ---------------------------------------------------------------------------

(defun find-gesture-item (table char &rest modifiers)
  (block nil
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (name gesture item)
       (declare (ignore name))
       ;; CLIM 对单键把 gesture 直接给字符，对带修饰键的序列给列表。
       (let ((gesture (if (consp gesture) gesture (list gesture))))
         (when (and (eql (car gesture) char)
                    (eql (apply #'eikonal.clim:make-modifier-state (cdr gesture))
                         (apply #'eikonal.clim:make-modifier-state modifiers)))
           (return item))))
     table)))

(defun bound-command (table char &rest modifiers)
  (let ((item (apply #'find-gesture-item table char modifiers)))
    (when item
      (case (eikonal.clim:command-menu-item-type item)
        (:menu (eikonal.clim:find-command-table
                (eikonal.clim:command-menu-item-value item)))
        (:command (eikonal.clim:command-menu-item-value item))
        (otherwise nil)))))

(let* ((table (eikonal.clim:find-command-table 'eikonal.editor.base::global-table))
       (prefix (bound-command table #\x :control))
       (command (list 'eikonal.editor.base::com-switch-to-buffer-by-name)))
  (check "C-x 是前缀命令表" (typep prefix 'eikonal.clim:command-table)
         (format nil "~s" prefix))
  (check "C-x b 绑到 com-switch-to-buffer-by-name"
         (equal (and prefix (bound-command prefix #\b)) command)
         (format nil "~s" (and prefix (bound-command prefix #\b))))
  (check "编辑区那张表继承 global-table（所以编辑区里按 C-x b 也查得到）"
         (member table (eikonal.clim:command-table-inherit-from
                        (eikonal.clim:find-command-table
                         'eikonal.editor.base:fundamental-table))))
  (check "命令有函数体" (fboundp 'eikonal.editor.base::com-switch-to-buffer-by-name))
  ;; 必填参数 = 按键跑的时候要去读一个 presentation —— ACCEPT 在这棵树的迷你缓冲上
  ;; 不可用（见 READ-MINIBUFFER-LINE），所以这条命令必须是零参数的。
  (let ((parsers (gethash 'eikonal.editor.base::com-switch-to-buffer-by-name
                          eikonal.clim.internals::*command-parser-table*)))
    (check "这条命令没有必填参数（按键直接跑，不去 ACCEPT）"
           (and parsers (null (eikonal.clim.internals::required-args parsers)))
           (format nil "~s" (and parsers (eikonal.clim.internals::required-args parsers))))))


;;; ---------------------------------------------------------------------------
;;; 6. 关闭 modified 缓冲区前的确认（C-M-W）
;;; ---------------------------------------------------------------------------

(defun guard-buffer (text)
  (let ((buffer (eikonal.base:make-text-buffer-from-string text)))
    (eikonal.base:note-buffer-saved buffer)
    buffer))

(let ((buffer (guard-buffer "clean"))
      (asked nil))
  (check "未修改的缓冲区不问，直接放行"
         (eq t (eikonal.editor.base::confirm-kill-modified-buffer buffer nil)))
  (check "未修改的缓冲区没有调用 answerer" (null asked)))

(let ((buffer (guard-buffer "dirty"))
      (asked nil))
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "!")
  (check "改了之后算 modified" (eikonal.base:buffer-modified-p buffer))
  (let ((eikonal.editor.base::*kill-modified-buffer-answerer*
          (lambda (b) (setf asked b) :cancel)))
    (check "Cancel 不放行，缓冲区还在"
           (null (eikonal.editor.base::confirm-kill-modified-buffer buffer nil)))
    (check "answerer 拿到的是这块缓冲区" (eq asked buffer)))
  (let ((eikonal.editor.base::*kill-modified-buffer-answerer*
          (lambda (b) (declare (ignore b)) :discard)))
    (check "Discard 放行"
           (eq t (eikonal.editor.base::confirm-kill-modified-buffer buffer nil)))))

(let* ((path (merge-pathnames "eikonal-close-guard.txt"
                              (uiop:temporary-directory)))
       (buffer (guard-buffer "save me")))
  (setf (eikonal.base:buffer-filepath buffer) path
        (eikonal.base:buffer-file-format buffer) :text)
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "!")
  (unwind-protect
       (let ((eikonal.editor.base::*kill-modified-buffer-answerer*
               (lambda (b) (declare (ignore b)) :save)))
         (let ((result (eikonal.editor.base::confirm-kill-modified-buffer buffer nil)))
           (check "Save 放行并真的写盘" (eq t result) (format nil "~s" result)))
         (check "Save 之后文件存在" (probe-file path))
         (check "Save 之后缓冲区不脏" (not (eikonal.base:buffer-modified-p buffer))))
    (ignore-errors (delete-file path))))

(let ((buffer (guard-buffer "read-only")))
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "!")
  (setf (eikonal.base:buffer-read-only-p buffer) t)
  (check "只读缓冲区不问"
         (eq t (eikonal.editor.base::confirm-kill-modified-buffer buffer nil))))

(let ((buffer (guard-buffer "bypass")))
  (eikonal.text.editing:insert-items (eikonal.text.editing:point buffer) "!")
  (let ((eikonal.editor.base::*confirm-kill-modified-buffer* nil))
    (check "总开关 NIL 时旁路确认"
           (eq t (eikonal.editor.base::confirm-kill-modified-buffer buffer nil)))))

;;; ---------------------------------------------------------------------------
;;; 默认 scratch 是 eikon 格式（外部表示 :document）
;;; ---------------------------------------------------------------------------
;;; 临时缓冲区没有盘上后缀可问，但内容是 document 节点树；外部表示记成 :document，
;;; AI/平台查询与存盘才按 eikon 页面看它，而不是按纯文本。
(let ((buffer (eikonal.base:make-scratch-buffer)))
  (check "MAKE-SCRATCH-BUFFER 记成 :document"
         (eq :document (eikonal.base:buffer-file-format buffer)))
  (check "默认 scratch 是空的"
         (zerop (eikonal.document:document-node-count buffer)))
  (check "默认 scratch 没有文件路径"
         (null (eikonal.base:buffer-filepath buffer))))

(let ((buffer (eikonal.editor.base::make-new-buffer nil)))
  (check "MAKE-NEW-BUFFER 造的也是 eikon 格式"
         (eq :document (eikonal.base:buffer-file-format buffer)))
  (check "MAKE-NEW-BUFFER 默认名字仍是 *scratch*"
         (string= "*scratch*" (eikonal.esclados.utils:name buffer)))
  ;; 用户 2026-11-21：scratch 的格式是 eikon 页面，模式也要跟着走 —— 以前只给了格式，
  ;; BUFFER-MODE 是 NIL，底部 info 行就回落到 "fundamental"。
  (check "MAKE-NEW-BUFFER 的模式就是 DEFAULT-SCRATCH-MODE"
         (eq (eikonal.base:buffer-mode buffer)
             (eikonal.editor.base::default-scratch-mode))
         (format nil "~s" (eikonal.base:buffer-mode buffer)))
  (check "MAKE-NEW-BUFFER 的 info 行不再显示 fundamental"
         (not (string= "fundamental"
                       (eikonal.editor.base::buffer-mode-label
                        buffer "fundamental")))
         (format nil "~s"
                 (eikonal.editor.base::buffer-mode-label buffer "fundamental"))))

(unless (report-audit) (uiop:quit 1))
