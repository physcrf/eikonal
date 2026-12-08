;;; smex core 审计 1：候选/匹配/排序、按键、持久化与坏文件恢复（SM1）。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-smex-core.lisp
;;;
;;; 纯函数部分不需要窗口；这里同时确认状态文件走自己的路径，而不是聊天的。
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; 测试仍用 editor.api 的命令名/按键门面；它叠在 editor 上，不影响 core 判定。
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun candidate-names (candidates)
  (mapcar #'eikonal.smex:smex-candidate-name candidates))

(defparameter *temp-directory*
  (uiop:ensure-directory-pathname
   (format nil "/tmp/eikonal-smex-core-~a/" (random 1000000))))
(ensure-directories-exist *temp-directory*)
(defparameter *save-file* (merge-pathnames "smex.sexp" *temp-directory*))

;;; ---------------------------------------------------------------------------
;;; 1. 系统：core 组件，不再是可安装包
;;; ---------------------------------------------------------------------------

(check "eikonal.smex 系统随 editor 默认加载"
       (let ((system (asdf:find-system "eikonal.smex" nil)))
         (and system (asdf:component-loaded-p system))))
(check "包 EIKONAL.SMEX 存在" (not (null (find-package "EIKONAL.SMEX"))))
(let ((source (asdf:system-source-directory "eikonal.smex")))
  (check "源码在 eikonal checkout 的 code/smex/"
         (and (search "/eikonal/code/smex/" (namestring source)) t))
  (check "并入后没有 eikonal-package.sexp"
         (not (probe-file (merge-pathnames "eikonal-package.sexp" source)))))

;;; ---------------------------------------------------------------------------
;;; 2. 命令名、候选与匹配
;;; ---------------------------------------------------------------------------

(let* ((table (eikonal.clim:find-command-table
               'eikonal.editor.api:global-table))
       (*smex-save-file* *save-file*))
  (eikonal.smex:smex-reset)

  (check "命令表里有 Save buffer（显示名）"
         (member "Save buffer"
                 (eikonal.editor.api:command-line-names-of-table table)
                 :test #'string=))
  (check "M-x 候选名是 Emacs 函数名，不是显示名"
         (and (member "save-buffer"
                      (candidate-names (eikonal.smex:smex-candidates table ""))
                      :test #'string=)
              (not (member "Save buffer"
                           (candidate-names
                            (eikonal.smex:smex-candidates table ""))
                           :test #'string=))))
  (check "M-x 名字去掉 com- 前缀"
         ;; 内部命令符号不导出（C 类）；名字派生只依赖符号名，用 make-symbol
         ;; 造一个 COM- 前缀的命令符号，不碰核心内部包。
         (string= "chat-transcript-set-mark"
                  (eikonal.smex:smex-command-name
                   (make-symbol "COM-CHAT-TRANSCRIPT-SET-MARK"))))
  (check "M-x 候选里没有 com- 前缀"
         (loop for name in (candidate-names
                            (eikonal.smex:smex-candidates table ""))
               never (search "com-" name :test #'char-equal)))
  (check "符号名 save-buffer 查找"
         (eq (eikonal.editor.api:find-command-by-name "save-buffer" table)
             'eikonal.editor.api:save-buffer))
  (check "fuzzy svb 命中 save-buffer"
         (member "save-buffer"
                 (candidate-names (eikonal.smex:smex-candidates table "svb"))
                 :test #'string=))
  (check "前缀匹配 save-b 命中 save-buffer"
         (member "save-buffer"
                 (candidate-names (eikonal.smex:smex-candidates table "save-b"))
                 :test #'string=))
  (check "save-buffer 的按键显示为 C-x C-s"
         (string= "C-x C-s"
                  (eikonal.smex:smex-command-key-string
                   'eikonal.editor.api:save-buffer table)))

  ;; 最近使用优先。
  (eikonal.smex:smex-reset)
  (eikonal.smex:smex-record-invocation "find-file")
  (eikonal.smex:smex-record-invocation "save-buffer")
  (check "最近使用的命令排在空查询第一"
         (string= "save-buffer"
                  (first (candidate-names
                          (eikonal.smex:smex-candidates table "")))))

  ;; 历史为空时，使用次数决定排序。
  (eikonal.smex:smex-reset)
  (setf (gethash "save-buffer" eikonal.smex:*smex-data*) 10
        (gethash "set-mode" eikonal.smex:*smex-data*) 1)
  (check "历史为空时使用次数高的排前"
         (string= "save-buffer"
                  (first (candidate-names
                          (eikonal.smex:smex-candidates table "s")))))

  ;; 持久化：save 后清空内存，再 load 回来。
  (eikonal.smex:smex-reset)
  (eikonal.smex:smex-record-invocation "save-buffer")
  (eikonal.smex:smex-record-invocation "find-file")
  (eikonal.smex:smex-save *save-file*)
  (eikonal.smex:smex-reset)
  (setf eikonal.smex:*smex-loaded-p* nil)
  (eikonal.smex:smex-load *save-file*)
  (check "历史从文件恢复"
         (equal '("find-file" "save-buffer") eikonal.smex:*smex-history*))
  (check "使用次数从文件恢复"
         (= 1 (gethash "save-buffer" eikonal.smex:*smex-data*)))

  ;; 坏文件当空历史，不报错；之后还能重新写好。
  (let ((bad (merge-pathnames "broken.sexp" *temp-directory*)))
    (with-open-file (out bad :direction :output :if-exists :supersede
                             :if-does-not-exist :create)
      (write-string "(这不是 smex 文件" out))
    (eikonal.smex:smex-reset)
    (setf eikonal.smex:*smex-loaded-p* nil)
    (check "坏状态文件不报错" (null (eikonal.smex:smex-load bad)))
    (check "坏状态文件当空历史" (null eikonal.smex:*smex-history*))
    (eikonal.smex:smex-record-invocation "undo")
    (check "坏文件之后还能写新历史"
           (equal '("undo") eikonal.smex:*smex-history*)))

  ;; 版本不对也当空历史。
  (let ((old (merge-pathnames "old-version.sexp" *temp-directory*)))
    (with-open-file (out old :direction :output :if-exists :supersede
                            :if-does-not-exist :create)
      (let ((*print-readably* t))
        (prin1 '(:version 99 :history ("undo")) out)))
    (eikonal.smex:smex-reset)
    (check "旧版本状态文件当空历史"
           (null (eikonal.smex:smex-load old)))))

;;; ---------------------------------------------------------------------------
;;; 3. 浮层文字/选中色走核心 rich-text 与主题 face
;;; ---------------------------------------------------------------------------
;;;
;;; 2026-12-08 改成 Doom/vertico 的平铺列表后没有描边了，原来的
;;; COMPLETION-OVERLAY-BORDER 检查随边框删除；选中底色、说明列仍在这里钉住。

(defun theme-rgb (ink)
  (multiple-value-list (eikonal.clim:color-rgb ink)))

(eikonal.theme:set-face-attribute :shadow nil :foreground "#102030")
(check "M-x 浮层边框跟 shadow face"
       (equal (theme-rgb (eikonal.smex::smex-overlay-border-ink))
              (theme-rgb (eikonal.clim:make-rgb-color
                          (/ #x10 255.0) (/ #x20 255.0) (/ #x30 255.0)))))
(eikonal.theme:set-face-attribute :completion-overlay-selected
                                  nil :background "#405060")
(check "M-x 选中行跟 completion-overlay-selected face"
       (equal (theme-rgb (eikonal.smex::smex-overlay-selected-ink))
              (theme-rgb (eikonal.clim:make-rgb-color
                          (/ #x40 255.0) (/ #x50 255.0) (/ #x60 255.0)))))
(check "浮层文字节点是核心 rich-text 的 text-run"
       (typep (eikonal.smex::smex-text-node "x" :ink eikonal.clim:+black+)
              'eikonal.document:text-run))
(check "候选说明取命令 docstring 首行（无换行）"
       (let ((line (eikonal.smex::smex-command-docstring
                    (find-symbol "FIND-FILE" "EIKONAL.EDITOR.BASE"))))
         (and (stringp line)
              (plusp (length line))
              (null (position #\Newline line)))))

;;; ---------------------------------------------------------------------------
;;; 4. 状态目录：自己的 smex.sexp，不共用聊天内部路径
;;; ---------------------------------------------------------------------------

(let ((saved (uiop:getenv "EIKONAL_STATE_DIR"))
      (temp (uiop:ensure-directory-pathname
             (format nil "/tmp/eikonal-smex-state-~a/" (random 1000000)))))
  (ensure-directories-exist temp)
  (unwind-protect
       (progn
         (setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring temp))
         (check "状态目录服从 EIKONAL_STATE_DIR"
                (equal (namestring temp)
                       (namestring (eikonal.editor.api:editor-state-directory)))))
    (setf (uiop:getenv "EIKONAL_STATE_DIR") (or saved ""))))
(check "默认状态文件叫 smex.sexp"
       (search "smex.sexp" (namestring eikonal.smex:*smex-save-file*)))

;;; ---------------------------------------------------------------------------
;;; 5. 每 frame 的会话：同一 buffer 两窗互不影响
;;; ---------------------------------------------------------------------------

(let* ((frame-a (list :window-a))
       (frame-b (list :window-b))
       (session-a (eikonal.smex:smex-session-for-frame frame-a :create t))
       (session-b (eikonal.smex:smex-session-for-frame frame-b :create t)))
  (eikonal.smex:smex-session-reset session-a 'table-a "M-x ")
  (eikonal.smex:smex-session-reset session-b 'table-b "M-x ")
  (setf (eikonal.smex:smex-session-query session-a) "alpha"
        (eikonal.smex:smex-session-selected session-a) 3
        (eikonal.smex:smex-session-scroll session-a) 2
        (eikonal.smex:smex-session-candidates session-a) '(a b c)
        (eikonal.smex:smex-session-query session-b) "beta"
        (eikonal.smex:smex-session-selected session-b) 1
        (eikonal.smex:smex-session-scroll session-b) 0)
  (check "两个 frame 拿到不同的会话" (not (eq session-a session-b)))
  (eikonal.smex:smex-overlay-hide frame-a)
  (check "摘掉一个 frame 的浮层不动另一个 frame 的查询"
         (string= "beta" (eikonal.smex:smex-session-query session-b)))
  (check "摘掉一个 frame 的浮层不动另一个 frame 的选中"
         (= 1 (eikonal.smex:smex-session-selected session-b)))
  (check "摘掉一个 frame 的浮层不动另一个 frame 的滚动"
         (= 0 (eikonal.smex:smex-session-scroll session-b))))

;;; ---------------------------------------------------------------------------
;;; 6. 浮层文字属性：不能拼出奇数长度 plist
;;; ---------------------------------------------------------------------------
;;;
;;; `(remove nil (list :ink ink :text-style style))` 在 STYLE 为 NIL 时只删值、留下
;;; `:text-style` 键，RENDER-NODE 报 `malformed property list`，浮层每次都画不出来，
;;; 只剩一块空白（2026-11-03 查到）。
(let ((ink (eikonal.clim:make-rgb-color 0 0 0)))
  (flet ((even-plist-p (attributes)
           (and (evenp (length attributes))
                (loop for (key value) on attributes by #'cddr
                      always (and (keywordp key) (not (null value)))))))
    (check "没有 text-style 时属性表仍然是合法 plist"
           (even-plist-p (eikonal.smex::smex-text-attributes ink nil)))
    (check "ink 与 text-style 都有时两对都在"
           (even-plist-p
            (eikonal.smex::smex-text-attributes
             ink (eikonal.clim:make-text-style :fix :roman 12))))
    (check "两者都 NIL 时属性表为空"
           (null (eikonal.smex::smex-text-attributes nil nil)))))

;;; ---------------------------------------------------------------------------

(format t "~&@@@ 检查 ~d 项，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(ignore-errors (uiop:delete-directory-tree *temp-directory* :validate t))
(uiop:quit (if (zerop *failures*) 0 1))
