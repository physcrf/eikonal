;;; 审计：kill ring（Emacs 的剪切/复制环）与撤销的配合。
;;;
;;; 验证的承诺：
;;;
;;;   * C-w / M-w 进的是**全局**一个环，A 缓冲区复制、B 缓冲区能粘；
;;;   * 连续 kill 接到同一条上，M-w 每次新开一条；
;;;   * C-d / Backspace 这类普通删除不进环；
;;;   * C-y 粘环顶，M-y 删掉上一次粘的那段、换成环里下一条；
;;;   * 环有上限，最旧的会被挤掉；C-M-w 的 APPEND-NEXT-KILL 旗子只吃一条命令；
;;;   * 环变化钩子能同步系统剪贴板（这里用假钩子验，不碰真窗口）；
;;;   * 从缓冲区 kill 的片段带来源（缓冲区/模式/行:列），查看器把它画成可点的
;;;     origin 链接，连续 kill 的来源按顺序合并；
;;;   * 粘贴/换一条都走原始编辑，所以 C-_ 能撤销；撤销本身不动环；
;;;   * 撤销历史有总组数上限，超过丢最旧的组。
;;;
;;;   sbcl --non-interactive --load check-kill-ring.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  ;; 片段要能跨缓冲区带公式与富文本：这两个扩展的插入/重建方法必须真的在镜像里。
  (ql:quickload "eikonal.math" :silent t)
  (ql:quickload "eikonal.rich-text" :silent t)
  ;; The viewer's origin line must end up as a hit-testable text box; draw the
  ;; document into the headless raster stream and inspect what it recorded.
  (ql:quickload "eikonal.clim.raster-image" :silent t))


;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun make-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream (eikonal.text.editing:point buffer) stream))
    (eikonal.document:document-clear-undo-history buffer)
    buffer))

(defun text-of (buffer)
  (eikonal.base:buffer-text buffer))

(defun put-point (buffer line column)
  (eikonal.text.editing:move-cursor-to-line
   (eikonal.text.editing:point buffer) line column)
  buffer)

(defun site-of (buffer)
  (eikonal.text.editing:site buffer))

(defun select-region (buffer start-line start-column end-line end-column)
  (let* ((site  (site-of buffer))
         (point (eikonal.text.editing:point buffer))
         (mark  (or (eikonal.text.editing:mark site)
                    (setf (eikonal.text.editing:mark site)
                          (eikonal.text.editing:clone-cursor point)))))
    (eikonal.text.editing:move-cursor-to-line point start-line start-column)
    (eikonal.text.editing:move-cursor-to-line mark end-line end-column)
    (setf (eikonal.text.editing:mark-active-p site) t)
    buffer))

(defun ring ()
  "环里各条的纯文本投影（审计检查的是投影；片段本身另验）。"
  (mapcar #'eikonal.document:document-fragment-plain-text
          (eikonal.base:kill-ring-contents)))

(defun run-command (name buffer thunk)
  "模拟 GUI.LISP 的 EXECUTE-FRAME-COMMAND：document 事务 + 记下上一条命令。

命令执行时 *LAST-COMMAND* 还是上一条（kill ring 靠它判断要不要接上），执行完才换。"
  (unwind-protect
       (eikonal.document:call-with-document-command-transaction
        buffer thunk
        :amalgamate (eikonal.editor.base::undo-amalgamating-command-p (list name)))
    (setf eikonal.base:*last-command* name)
    (unless (or (eikonal.editor.base::kill-command-p name)
                (eq name 'eikonal.editor.base::com-append-next-kill))
      (setf eikonal.base:*kill-ring-append-next* nil))))

(defun copy-command (buffer)
  (run-command 'eikonal.editor.base::com-copy buffer
               (lambda () (eikonal.editor.base::com-copy :buffer buffer))))

(defun kill-region-command (buffer)
  (run-command 'eikonal.editor.base::com-kill-region buffer
               (lambda ()
                 (eikonal.editor.base::com-delete
                  :buffer buffer :unit eikonal.text.editing:region-or-item
                  :direction :forward :kill t))))

(defun kill-line-command (buffer)
  (run-command 'eikonal.editor.base::com-kill-line buffer
               (lambda ()
                 (eikonal.editor.base::com-delete
                  :buffer buffer :unit eikonal.text.editing:semi-line
                  :direction :forward :kill t))))

(defun erase-word-command (buffer)
  (run-command 'eikonal.editor.base::com-erase-word buffer
               (lambda ()
                 (eikonal.editor.base::com-delete
                  :buffer buffer :unit eikonal.text.editing:word
                  :direction :backward :kill t))))

(defun delete-item-command (buffer)
  (run-command 'eikonal.editor.base::com-delete-item buffer
               (lambda ()
                 (eikonal.editor.base::com-delete
                  :buffer buffer :unit eikonal.text.editing:item
                  :direction :forward))))

(defun yank-command (buffer)
  (run-command 'eikonal.editor.base::com-yank buffer
               (lambda () (eikonal.editor.base::com-yank :buffer buffer))))

(defun yank-pop-command (buffer)
  (run-command 'eikonal.editor.base::com-yank-pop buffer
               (lambda () (eikonal.editor.base::com-yank-pop :buffer buffer))))

(defun append-next-kill-command (buffer)
  (run-command 'eikonal.editor.base::com-append-next-kill buffer
               (lambda ()
                 (eikonal.editor.base::com-append-next-kill :buffer buffer))))

(defun kill-ring-viewer-text-boxes (box)
  "递归收集盒树里的 text-box（块盒的子行也要进）。"
  (cond
    ((eikonal.typesetting:text-box-p box) (list box))
    ((eikonal.typesetting:line-box-p box)
     (loop for child in (eikonal.typesetting:line-box-boxes box)
           append (kill-ring-viewer-text-boxes child)))
    ((eikonal.typesetting:vbox-p box)
     (loop for child in (eikonal.typesetting:vbox-children box)
           append (kill-ring-viewer-text-boxes child)))
    ((eikonal.typesetting:hbox-p box)
     (loop for child in (eikonal.typesetting:hbox-children box)
           append (kill-ring-viewer-text-boxes child)))
    (t nil)))

(defun kill-ring-viewer-boxes ()
  "Draw KILL-RING-DOCUMENT into a headless raster stream; answer its text boxes.

每个 box 保持旧的 10 元形状 (message start end x y width height line text link)，
只有第 10 项 LINK 被本审计用到；几何来自 typeset layout。"
  (let ((boxes nil)
        (document (eikonal.editor.base::kill-ring-document)))
    (eikonal.clim.raster-image:with-output-to-rgba-pattern
        (stream :width 900 :height 700)
      (let ((layout (eikonal.typesetting:typeset-document
                     document
                     (eikonal.editor.base:make-clim-metrics stream)
                     :width 860)))
        (eikonal.editor.base:paint-typeset-layout layout stream :x 0 :y 0)
        (let ((nodes (loop for node in (eikonal.document:document-nodes document)
                           append (if (eq (eikonal.document:node-kind node) :block)
                                      (eikonal.document:node-children node)
                                      (list node)))))
          (setf boxes
                (loop for line across (eikonal.typesetting:layout-lines layout)
                      append
                      (loop for box in (kill-ring-viewer-text-boxes line)
                            collect
                            (let* ((index (eikonal.typesetting:text-box-node-index box))
                                   (node (nth index nodes))
                                   (link (and node
                                              (getf (eikonal.document:node-attributes node)
                                                    :link))))
                              (list nil
                                    (eikonal.typesetting:text-box-start box)
                                    (eikonal.typesetting:text-box-end box)
                                    (eikonal.typesetting:box-x box)
                                    0
                                    (eikonal.typesetting:box-width box)
                                    (eikonal.typesetting:box-height box)
                                    nil
                                    (eikonal.typesetting:text-box-string box)
                                    link))))))))
    boxes))

(defun bound-command (table keystroke)
  (let ((found nil))
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (menu-name keystroke* item)
       (declare (ignore menu-name))
       (when (equal keystroke keystroke*)
         (setf found (and (eq (eikonal.clim:command-menu-item-type item) :command)
                          (first (eikonal.clim:command-menu-item-value item))))))
     (eikonal.clim:find-command-table table))
    found))

;;; ---------------------------------------------------------------------------
;;; 1. M-w：复制进环，每一次都是新的一条
;;; ---------------------------------------------------------------------------

(eikonal.base:kill-ring-reset)
(let ((buffer (make-buffer "abcdef")))
  (select-region buffer 0 1 0 4)
  (copy-command buffer)
  (check "M-w 把区域放进环" (equal (ring) '("bcd")) (format nil "~s" (ring)))
  (check "M-w 不改正文" (equal (text-of buffer) "abcdef"))
  (select-region buffer 0 4 0 6)
  (copy-command buffer)
  (check "连着两次 M-w 是两条，不接上" (equal (ring) '("ef" "bcd"))
         (format nil "~s" (ring))))

;;; ---------------------------------------------------------------------------
;;; 2. C-y：粘环顶；跨缓冲区
;;; ---------------------------------------------------------------------------

(let ((source (make-buffer "hello"))
      (target (make-buffer "world")))
  (eikonal.base:kill-ring-reset)
  (select-region source 0 0 0 5)
  (copy-command source)
  (put-point target 0 0)
  (yank-command target)
  (check "A 缓冲区复制、B 缓冲区 C-y 能粘出来"
         (equal (text-of target) "helloworld")
         (format nil "~s" (text-of target)))
  (check "C-y 后记下了粘贴范围"
         (and (eq eikonal.base:*kill-ring-yank-buffer* target)
              (equal eikonal.base:*kill-ring-yank-start* '(0 . 0))
              (equal eikonal.base:*kill-ring-yank-end* '(0 . 5)))
         (format nil "~s..~s" eikonal.base:*kill-ring-yank-start*
                 eikonal.base:*kill-ring-yank-end*))
  (check "C-_ 能撤销粘贴" (and (eikonal.document:document-undo target)
                                (equal (text-of target) "world"))
         (format nil "~s" (text-of target)))
  (check "撤销不动环" (equal (ring) '("hello")) (format nil "~s" (ring))))

;;; ---------------------------------------------------------------------------
;;; 3. C-k 连按：接到同一条上
;;; ---------------------------------------------------------------------------

(eikonal.base:kill-ring-reset)
(let ((buffer (make-buffer "ab
cd")))
  (put-point buffer 0 1)
  (kill-line-command buffer)
  (check "C-k 把行尾那段放进环" (equal (ring) '("b")) (format nil "~s" (ring)))
  (check "C-k 后正文" (equal (text-of buffer) "a
cd"))
  (kill-line-command buffer)
  (check "第二次 C-k 接到同一条上（行尾换行）" (equal (ring) '("b
"))
         (format nil "~s" (ring)))
  (kill-line-command buffer)
  (check "第三次 C-k 还接在同一条上" (equal (ring) '("b
cd"))
         (format nil "~s" (ring)))
  (check "环里始终只有一条" (= (length (ring)) 1) (format nil "~s" (ring)))
  (put-point buffer 0 0)
  (yank-command buffer)
  (check "C-y 把三次 C-k 的正文一起粘回来"
         (equal (text-of buffer) "b
cda") (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 4. 普通删除不进环
;;; ---------------------------------------------------------------------------

(eikonal.base:kill-ring-reset)
(let ((buffer (make-buffer "abc")))
  (put-point buffer 0 0)
  (delete-item-command buffer)
  (check "C-d 不进 kill ring" (null (ring)) (format nil "~s" (ring)))
  (check "C-d 仍然删掉字" (equal (text-of buffer) "bc"))
  (yank-command buffer)
  (check "环空时 C-y 不改正文" (equal (text-of buffer) "bc")
         (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 5. 向后 kill 接在前头
;;; ---------------------------------------------------------------------------

(eikonal.base:kill-ring-reset)
(let ((buffer (make-buffer "abc def")))
  (put-point buffer 0 7)
  (erase-word-command buffer)
  (check "M-DEL 把词放进环" (equal (ring) '("def")) (format nil "~s" (ring)))
  (erase-word-command buffer)
  (check "第二次 M-DEL 接在前头" (equal (ring) '("abc def"))
         (format nil "~s" (ring))))

;;; ---------------------------------------------------------------------------
;;; 6. APPEND-NEXT-KILL：只吃一条命令
;;; ---------------------------------------------------------------------------

(eikonal.base:kill-ring-reset)
(let ((buffer (make-buffer "abc def")))
  (select-region buffer 0 0 0 3)
  (kill-region-command buffer)
  (append-next-kill-command buffer)
  (put-point buffer 0 4)
  (select-region buffer 0 1 0 4)
  (kill-region-command buffer)
  (check "C-M-w 之后的下一次 kill 接到上一条" (equal (ring) '("abcdef"))
         (format nil "~s" (ring)))
  ;; 旗子已被吃掉：中间隔一条别的命令（这里是空动作），再 kill 应该新开一条。
  (run-command 'eikonal.editor.base::com-forward-item buffer (lambda ()))
  (put-point buffer 0 0)
  (select-region buffer 0 0 0 1)
  (kill-region-command buffer)
  (check "旗子只吃一条命令" (equal (ring) '(" " "abcdef"))
         (format nil "~s" (ring))))

;;; ---------------------------------------------------------------------------
;;; 7. 环的上限
;;; ---------------------------------------------------------------------------

(eikonal.base:kill-ring-reset)
(let ((eikonal.base:+kill-ring-max+ 3))
  (dolist (text '("one" "two" "three" "four" "five"))
    (eikonal.base:kill-ring-push text))
  (check "环最多留 +KILL-RING-MAX+ 条" (= (length (ring)) 3)
         (format nil "~s" (ring)))
  (check "挤掉的是最旧的" (equal (ring) '("five" "four" "three"))
         (format nil "~s" (ring))))

;;; ---------------------------------------------------------------------------
;;; 8. M-y：换一条，删掉上一次粘的那段
;;; ---------------------------------------------------------------------------

(eikonal.base:kill-ring-reset)
(let ((one (make-buffer "one"))
      (two (make-buffer "two"))
      (target (make-buffer "x")))
  (select-region one 0 0 0 3)
  (copy-command one)
  (select-region two 0 0 0 3)
  (copy-command two)
  (check "环里最新的在前" (equal (ring) '("two" "one")) (format nil "~s" (ring)))
  (put-point target 0 0)
  (yank-command target)
  (check "C-y 粘最新那条" (equal (text-of target) "twox")
         (format nil "~s" (text-of target)))
  (yank-pop-command target)
  (check "M-y 换成上一条，旧的那段被删掉" (equal (text-of target) "onex")
         (format nil "~s" (text-of target)))
  (check "M-y 更新粘贴范围"
         (equal eikonal.base:*kill-ring-yank-start* '(0 . 0))
         (format nil "~s" eikonal.base:*kill-ring-yank-start*))
  (yank-pop-command target)
  (check "已到最旧：正文不动" (equal (text-of target) "onex")
         (format nil "~s" (text-of target)))
  (check "环本身不动" (equal (ring) '("two" "one")) (format nil "~s" (ring))))

;;; 多行正文也能 M-y 换回来。
(eikonal.base:kill-ring-reset)
(let ((source (make-buffer "a
b"))
      (target (make-buffer "x")))
  (select-region source 0 0 1 1)
  (copy-command source)
  (eikonal.base:kill-ring-push "QQ")
  (put-point target 0 0)
  (yank-command target)
  (yank-pop-command target)
  (check "多行正文 M-y 也能整段换回来" (equal (text-of target) "a
bx")
         (format nil "~s" (text-of target))))

;;; 上一条不是 yank 时 M-y 不动正文。
(eikonal.base:kill-ring-reset)
(let ((buffer (make-buffer "abc")))
  (eikonal.base:kill-ring-push "zzz")
  (put-point buffer 0 1)
  (select-region buffer 0 1 0 2)
  (copy-command buffer)
  (yank-pop-command buffer)
  (check "上一条不是 yank 时 M-y 什么也不做" (equal (text-of buffer) "abc")
         (format nil "~s" (text-of buffer))))

;;; 切了缓冲区之后 M-y 也不该拿旧位置去删。
(eikonal.base:kill-ring-reset)
(let ((a (make-buffer "abc"))
      (b (make-buffer "xyz")))
  (eikonal.base:kill-ring-push "QQ")
  (put-point a 0 0)
  (yank-command a)
  (put-point b 0 0)
  (yank-pop-command b)
  (check "换了缓冲区后 M-y 不动新缓冲区" (equal (text-of b) "xyz")
         (format nil "~s" (text-of b))))

;;; ---------------------------------------------------------------------------
;;; 9. 环变化钩子（系统剪贴板同步的接线点）
;;; ---------------------------------------------------------------------------

(eikonal.base:kill-ring-reset)
(let* ((seen '())
       (function (lambda (text) (push text seen))))
  (eikonal.base:add-hook 'eikonal.base:kill-ring-changed-hook function)
  (unwind-protect
       (progn
         (eikonal.base:kill-ring-push "x")
         (eikonal.base:kill-ring-push "y" :append t)
         (eikonal.base:kill-ring-push "z" :append t :prepend t))
    (eikonal.base:remove-hook 'eikonal.base:kill-ring-changed-hook function))
  (check "每次环变化都通知钩子，接上之后发的是整条"
         (equal (reverse seen) '("x" "xy" "zxy"))
         (format nil "~s" (reverse seen))))

(let ((function (lambda (text) (declare (ignore text)) (error "boom"))))
  (eikonal.base:kill-ring-reset)
  (eikonal.base:add-hook 'eikonal.base:kill-ring-changed-hook function)
  (unwind-protect
       (progn
         (eikonal.base:kill-ring-push "still-here")
         (check "钩子报错不会让 kill 失败" (equal (ring) '("still-here"))
                (format nil "~s" (ring))))
    (eikonal.base:remove-hook 'eikonal.base:kill-ring-changed-hook function)))

;;; ---------------------------------------------------------------------------
;;; 9.5 C-y 的片段来源：系统剪贴板里「环里没有」的新文本优先（2026-11-17）
;;; ---------------------------------------------------------------------------

(let ((eikonal.editor.base::*clipboard-text-provider* (lambda () "from-os")))
  (eikonal.base:kill-ring-reset)
  (flet ((source-text ()
           (eikonal.document:document-fragment-plain-text
            (eikonal.editor.base::yank-source-fragment))))
    (check "环空时 C-y 取系统剪贴板"
           (equal "from-os" (source-text))
           (format nil "~s" (source-text)))
    (eikonal.base:kill-ring-push "ring-top")
    (check "剪贴板与环顶不同（别处刚复制）：优先系统剪贴板"
           (equal "from-os" (source-text))
           (format nil "~s" (source-text)))
    (let ((eikonal.editor.base::*clipboard-text-provider* (lambda () "ring-top")))
      (check "剪贴板与环顶相同（自己刚复制）：仍走 kill ring"
             (equal "ring-top" (source-text))
             (format nil "~s" (source-text))))
    (let ((eikonal.editor.base::*clipboard-text-provider* (lambda () nil)))
      (check "剪贴板读不到：回落 kill ring"
             (equal "ring-top" (source-text))
             (format nil "~s" (source-text))))))

;;; 空片段不进环：C-k 在缓冲区末尾按一下（没有可 kill 的字符）不该把上一条 kill
;;; 顶掉。1.5 节只验了「钩子报错不让 kill 失败」，没有盯住空片段这条路。
(eikonal.base:kill-ring-reset)
(let ((empty (eikonal.document:document-fragment
              (eikonal.document:make-text-document ""))))
  (eikonal.base:kill-ring-push "first")
  (eikonal.base:kill-ring-push empty)
  (check "空片段不进环（缓冲区末尾 C-k 不该顶掉上一条）"
         (equal (ring) '("first"))
         (format nil "~s" (ring)))
  (check "空片段也不改环指针"
         (equal (eikonal.base:kill-ring-current-text) "first")
         (format nil "~s" (eikonal.base:kill-ring-current-text))))

;;; ---------------------------------------------------------------------------
;;; 10. 片段：公式、图片与富文本跨缓冲区
;;; ---------------------------------------------------------------------------

(defun insert-object-at (buffer line column object)
  (put-point buffer line column)
  (eikonal.text.editing:insert-item (eikonal.text.editing:point buffer) object)
  buffer)

(defun line-items (buffer line)
  (coerce (eikonal.text.editing:buffer-line-items buffer line) 'list))

(eikonal.base:kill-ring-reset)
(let ((source (make-buffer "abcdef")))
  (select-region source 0 1 0 4)
  (copy-command source)
  (let ((fragment (first (eikonal.base:kill-ring-contents))))
    (check "环里存的是 document-fragment"
           (eikonal.document:document-fragment-p fragment))
    (check "片段的纯文本投影"
           (equal (eikonal.document:document-fragment-plain-text fragment) "bcd"))
    (check "环顶文本就是片段的纯文本投影"
           (equal (eikonal.base:kill-ring-current-text) "bcd"))))

;;; 公式：一个行内对象节点。C-w 走「先取片段、再删除」那条路。
(eikonal.base:kill-ring-reset)
(let* ((source (make-buffer "ab"))
       (formula (eikonal.math:make-math-formula '(= x 1)))
       (target (make-buffer "")))
  (insert-object-at source 0 1 formula)
  (select-region source 0 0 0 3)
  (kill-region-command source)
  (check "C-w 删掉含公式的区域"
         (equal (eikonal.document:document-plain-text source) ""))
  (let ((fragment (first (eikonal.base:kill-ring-contents))))
    (check "公式作为 :INLINE-OBJECT 节点进片段"
           (member :inline-object
                   (mapcar #'eikonal.document:node-kind
                           (eikonal.document:document-fragment-nodes fragment))))
    (check "公式不贡献纯文本"
           (equal (eikonal.document:document-fragment-plain-text fragment) "ab")))
  (put-point target 0 0)
  (yank-command target)
  (check "粘到另一个缓冲区后对象还是那个公式"
         (typep (second (line-items target 0)) 'eikonal.math:formula))
  (check "粘出来的文本是 a + 公式 + b（对象不算字符）"
         (equal (eikonal.document:document-plain-text target) "ab"))
  (check "粘出来的是两个字符夹一个对象"
         (= (length (line-items target 0)) 3)))

;;; 2026-11-16 审查 §2.5：surface/session 的粘贴走 :INSERT-NODES，保留对象。
(eikonal.base:kill-ring-reset)
(let* ((source (make-buffer "ab"))
       (formula (eikonal.math:make-math-formula '(= z 3)))
       (target (make-buffer ""))
       (session (eikonal.base:make-document-session target :backend :buffer)))
  (insert-object-at source 0 1 formula)
  (select-region source 0 0 0 3)
  (kill-region-command source)
  (let ((fragment (first (eikonal.base:kill-ring-contents))))
    (check "session 粘贴：片段里有公式"
           (member :inline-object
                   (mapcar #'eikonal.document:node-kind
                           (eikonal.document:document-fragment-nodes fragment))))
    (check "session 粘贴返回 T（节点全进去了）"
           (eikonal.editor.base::yank-fragment-into-session session fragment))
    (check "session 粘贴后对象还是那个公式"
           (typep (second (line-items target 0)) 'eikonal.math:formula))
    (check "session 粘贴的文本是 a + 对象 + b"
           (equal (eikonal.document:document-plain-text target) "ab"))))

;; 2026-11-16 审查 §2.5：session 粘贴保留富文本注解（整段选，不切对象）。
(eikonal.base:kill-ring-reset)
(let* ((source (make-buffer ""))
       (target (make-buffer ""))
       (session (eikonal.base:make-document-session target :backend :buffer)))
  (eikonal.rich-text:insert-rich-text source "bold" :ink :red)
  (select-region source 0 0 0 4)
  (copy-command source)
  (let ((fragment (first (eikonal.base:kill-ring-contents))))
    (eikonal.editor.base::yank-fragment-into-session session fragment)
    (let ((decoration (first (eikonal.base:buffer-decorations target))))
      (check "session 粘贴保留富文本对象"
             (and decoration
                  (typep (getf (eikonal.base:decoration-attributes decoration)
                               :presentation)
                         'eikonal.rich-text:rich-text))
             (format nil "decorations=~d"
                     (length (eikonal.base:buffer-decorations target)))))))

;;; 只含对象的片段：纯文本是空串，但它必须进环，也必须粘得出来。
(eikonal.base:kill-ring-reset)
(let* ((source (make-buffer ""))
       (formula (eikonal.math:make-math-formula '(= y 2)))
       (target (make-buffer "z")))
  (insert-object-at source 0 0 formula)
  (select-region source 0 0 0 1)
  (copy-command source)
  (check "纯文本为空的片段也进环（复制一个公式）"
         (and (= (length (ring)) 1) (equal (ring) '(""))))
  (put-point target 0 0)
  (yank-command target)
  (check "只含对象的片段粘出对象"
         (and (= (length (line-items target 0)) 2)
              (typep (first (line-items target 0)) 'eikonal.math:formula))))

;;; 属性：被复制区间上的 decoration 变成片段注解，粘贴时落成新的 decoration。
(eikonal.base:kill-ring-reset)
(let ((source (make-buffer "abcdef"))
      (target (make-buffer "")))
  (eikonal.base:add-decoration source 0 1 0 4 '(:ink :red))
  (select-region source 0 1 0 4)
  (copy-command source)
  (let ((fragment (first (eikonal.base:kill-ring-contents))))
    (check "片段带上被复制区间的注解"
           (= (length (eikonal.document:document-fragment-annotations fragment)) 1)))
  (put-point target 0 0)
  (yank-command target)
  (let ((decoration (first (eikonal.base:buffer-decorations target))))
    (check "粘出来的正文带上属性"
           (equal (eikonal.base:decoration-attributes decoration) '(:ink :red)))
    (check "属性的范围是插入的那一段"
           (equal (list (eikonal.base:decoration-start-line decoration)
                        (eikonal.base:decoration-start-column decoration)
                        (eikonal.base:decoration-end-line decoration)
                        (eikonal.base:decoration-end-column decoration))
                  '(0 0 0 3)))))

;;; 富文本：属性 + :PRESENTATION。粘贴要重建对象，不能和源共享同一个。
(eikonal.base:kill-ring-reset)
(let ((source (make-buffer ""))
      (target (make-buffer "")))
  (eikonal.rich-text:insert-rich-text source "bold" :ink :red)
  (let* ((source-decoration (first (eikonal.base:buffer-decorations source)))
         (original (getf (eikonal.base:decoration-attributes source-decoration)
                         :presentation)))
    (select-region source 0 0 0 4)
    (copy-command source)
    (put-point target 0 0)
    (yank-command target)
    (let* ((decoration (first (eikonal.base:buffer-decorations target)))
           (attributes (eikonal.base:decoration-attributes decoration))
           (presentation (getf attributes :presentation)))
      (check "富文本粘成带 :PRESENTATION 的装饰"
             (typep presentation 'eikonal.rich-text:rich-text))
      (check "粘出来的富文本对象是新造的，不跟源共享"
             (not (eq presentation original)))
      (check "新对象的正文是被复制的那段"
             (equal (eikonal.rich-text:rich-text-text presentation) "bold"))
      (check "富文本的其他属性一起过来"
             (equal (getf attributes :ink) :red)))))

;;; 从行中间插入多行片段：第一行接上，后面的行接在剩余部分前面。
(eikonal.base:kill-ring-reset)
(let ((source (make-buffer (format nil "ab~%cd")))
      (target (make-buffer "xy")))
  (select-region source 0 0 1 2)
  (copy-command source)
  (put-point target 0 1)
  (yank-command target)
  (check "多行片段从行中间插入"
         (equal (eikonal.document:document-plain-text target)
                (format nil "xab~%cdy"))
         (format nil "~s" (eikonal.document:document-plain-text target))))

;;; 粘贴把目标缓冲区里插入点之后的 decorations 推过去。
(eikonal.base:kill-ring-reset)
(let ((source (make-buffer "AB"))
      (target (make-buffer "xy")))
  (select-region source 0 0 0 2)
  (copy-command source)
  (eikonal.base:add-decoration target 0 1 0 2 '(:ink :red))
  (put-point target 0 1)
  (yank-command target)
  (let ((decoration (first (eikonal.base:buffer-decorations target))))
    (check "粘贴把插入点后面的 decoration 推到右边"
           (equal (list (eikonal.base:decoration-start-line decoration)
                        (eikonal.base:decoration-start-column decoration)
                        (eikonal.base:decoration-end-line decoration)
                        (eikonal.base:decoration-end-column decoration))
                  '(0 3 0 4))
           (format nil "~s" (eikonal.base:buffer-decorations target)))))

;;; 多行片段：换行、对象、属性一起跨行搬。
(eikonal.base:kill-ring-reset)
(let* ((source (make-buffer (format nil "ab~%cd")))
       (formula (eikonal.math:make-math-formula '(+ a b)))
       (target (make-buffer "")))
  (insert-object-at source 1 1 formula)
  (eikonal.base:add-decoration source 0 0 1 3 '(:ink :blue))
  (select-region source 0 0 1 3)
  (copy-command source)
  (put-point target 0 0)
  (yank-command target)
  (check "多行片段粘贴后文本接起来"
         (equal (eikonal.document:document-plain-text target)
                (format nil "ab~%cd")))
  (check "多行片段里的对象落在原来的行"
         (typep (second (line-items target 1)) 'eikonal.math:formula))
  (check "跨行注解按整段落成 decoration"
         (let ((decoration (first (eikonal.base:buffer-decorations target))))
           (equal (list (eikonal.base:decoration-start-line decoration)
                        (eikonal.base:decoration-start-column decoration)
                        (eikonal.base:decoration-end-line decoration)
                        (eikonal.base:decoration-end-column decoration))
                  '(0 0 1 3)))))

;;; ---------------------------------------------------------------------------
;;; 11. 按键
;;; ---------------------------------------------------------------------------

(check "C-w 绑到 com-kill-region"
       (eq (bound-command 'eikonal.editor.base::delete-table '(#\w :control))
           'eikonal.editor.base::com-kill-region))
(check "M-w 绑到 com-copy"
       (eq (bound-command 'eikonal.editor.base::delete-table '(#\w :meta))
           'eikonal.editor.base::com-copy))
(check "C-y 绑到 com-yank"
       (eq (bound-command 'eikonal.editor.base::delete-table '(#\y :control))
           'eikonal.editor.base::com-yank))
(check "M-y 绑到 com-yank-pop"
       (eq (bound-command 'eikonal.editor.base::delete-table '(#\y :meta))
           'eikonal.editor.base::com-yank-pop))

;;; ---------------------------------------------------------------------------
;;; 12. 撤销历史的总组数上限
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer ""))
      (eikonal.document:+document-undo-limit+ 3))
  (dolist (char '(#\a #\b #\c #\d #\e))
    (eikonal.document:call-with-document-command-transaction
     buffer
     (lambda ()
       (eikonal.text.editing:insert-item (eikonal.text.editing:point buffer) char))))
  (check "五次编辑、上限 3：只留 3 组"
         (= (length (eikonal.document::%simple-undo-stack buffer)) 3)
         (format nil "~s" (length (eikonal.document::%simple-undo-stack buffer))))
  (check "撤三次回到 ab" (and (eikonal.document:document-undo buffer)
                              (eikonal.document:document-undo buffer)
                              (eikonal.document:document-undo buffer)
                              (equal (text-of buffer) "ab"))
         (format nil "~s" (text-of buffer)))
  (check "丢掉的旧历史撤不回来" (null (eikonal.document:document-undo buffer)))
  (check "但重做还能走回来" (and (eikonal.document:document-redo buffer)
                                (eikonal.document:document-redo buffer)
                                (eikonal.document:document-redo buffer)
                                (equal (text-of buffer) "abcde"))
         (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 13. 多行粘贴与 decorations 的算术
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abcd")))
  (eikonal.base:add-decoration buffer 0 1 0 3 '(:ink :red))
  (eikonal.base:adjust-decorations-for-string-insertion buffer 0 2 "X
Y")
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (check "在 span 中间插两行：span 的终点跟着走到下一行"
           (equal (list (eikonal.base:decoration-start-line decoration)
                        (eikonal.base:decoration-start-column decoration)
                        (eikonal.base:decoration-end-line decoration)
                        (eikonal.base:decoration-end-column decoration))
                  '(0 1 1 2))
           (format nil "~s" (eikonal.base:buffer-decorations buffer)))))

(let ((buffer (make-buffer "ab
cd")))
  (eikonal.base:add-decoration buffer 0 1 1 2 '(:ink :red))
  (eikonal.base:adjust-decorations-for-region-deletion buffer 0 2 1 1)
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (check "删一段跨行区域：后面那半截挪回起点"
           (equal (list (eikonal.base:decoration-start-line decoration)
                        (eikonal.base:decoration-start-column decoration)
                        (eikonal.base:decoration-end-line decoration)
                        (eikonal.base:decoration-end-column decoration))
                  '(0 1 0 3))
           (format nil "~s" (eikonal.base:buffer-decorations buffer)))))

;;; ---------------------------------------------------------------------------
;;; 14. 来源（origin）：片段带上原缓冲区/模式/位置，查看器可跳回
;;; ---------------------------------------------------------------------------

(eikonal.base:kill-ring-reset)
(let ((buffer (make-buffer "alpha beta")))
  (setf (eikonal.esclados.utils:name buffer) "origin-source")
  (select-region buffer 0 0 0 5)
  (copy-command buffer)
  (let* ((fragment (eikonal.base:kill-ring-current))
         (origins (eikonal.document:document-fragment-origins fragment))
         (origin (first origins)))
    (check "复制的片段带一条来源" (= (length origins) 1)
           (format nil "~s" origins))
    (check "来源记下源缓冲区与名字"
           (and (eq (eikonal.base:kill-ring-origin-buffer origin) buffer)
                (equal (eikonal.base:kill-ring-origin-name origin)
                       "origin-source")))
    (check "来源记下 kill 时的行/列"
           (equal (list (eikonal.base:kill-ring-origin-start-line origin)
                        (eikonal.base:kill-ring-origin-start-column origin)
                        (eikonal.base:kill-ring-origin-end-line origin)
                        (eikonal.base:kill-ring-origin-end-column origin))
                  '(0 0 0 5))
           (format nil "~s" origin))
    (check "来源描述含缓冲区名与位置"
           (search "origin-source"
                   (eikonal.base:kill-ring-origin-description origin)))
    (let* ((viewer (eikonal.editor.base::kill-ring-document))
           (nodes (loop for node in (eikonal.document:document-nodes viewer)
                        append (if (eq (eikonal.document:node-kind node) :block)
                                   (eikonal.document:node-children node)
                                   (list node))))
           (link (find-if
                  (lambda (node)
                    (and (eq (eikonal.document:node-kind node) :text)
                         (typep (getf (eikonal.document:node-attributes node)
                                      :link)
                                'eikonal.base:kill-ring-origin)))
                  nodes)))
      (check "kill-ring 查看器把来源行画成 origin 链接" (not (null link)))
      (check "查看器正文里有来源描述"
             (search "origin-source"
                     (eikonal.document:document-plain-text viewer)))
      (check "查看器画出的文本 box 也带 origin 链接"
             (not (null (find-if
                         (lambda (box)
                           (typep (nth 9 box) 'eikonal.base:kill-ring-origin))
                         (kill-ring-viewer-boxes))))
             (format nil "~s" (kill-ring-viewer-boxes))))))

(eikonal.base:kill-ring-reset)
(let ((buffer (make-buffer (format nil "ab~%cd"))))
  (setf (eikonal.esclados.utils:name buffer) "origin-lines")
  (put-point buffer 0 0)
  (kill-line-command buffer)
  (kill-line-command buffer)
  (kill-line-command buffer)
  (let* ((fragment (eikonal.base:kill-ring-current))
         (origins (eikonal.document:document-fragment-origins fragment)))
    (check "连续 kill 的来源按片段顺序累加" (= (length origins) 3)
           (format nil "~s" origins))
    (check "连续 kill 的每条来源都指向同一源缓冲区"
           (every (lambda (origin)
                    (eq (eikonal.base:kill-ring-origin-buffer origin) buffer))
                  origins)
           (format nil "~s" origins))))

;;; 系统剪贴板：没有窗口/没有文本时请求必须是 NIL，不能把编辑器弄挂。
(check "没有窗口时请求系统剪贴板返回 NIL"
       (null (eikonal.editor.base::request-clipboard-text)))

;;; ---------------------------------------------------------------------------
;;; 汇总
;;; ---------------------------------------------------------------------------

(eikonal.base:kill-ring-reset)
(format t "~&@@@ 检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
