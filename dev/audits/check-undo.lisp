;;; 审计 13：撤销/重做。
;;;
;;; 验证 CODE/BASE/UNDO.LISP 的设计承诺：
;;;
;;;   * 原始编辑（Cluffer 的四个原语）记成「怎么倒回去」，撤销按时间倒着放；
;;;   * 一组 = 一次命令；连续打字合成一组，非打字命令另起一组；
;;;   * 一次命令里的拆行/合行也能倒回去；
;;;   * **记行号不记行对象**：合行销毁行对象之后，组里更早那条插入的逆操作仍然有效
;;;     （第 8 节那条回归；记行对象的实现会在这里静默失效）；
;;;   * 装饰跟着一起倒回去，重做再摆回来；
;;;   * 撤销回到落盘那份时，BUFFER-MODIFIED-P 又变回「没改」；
;;;   * 撤销之后的新编辑让重做历史作废；
;;;   * 命令边界之外的编辑不进历史；
;;;   * 连续打字合并到 +UNDO-AMALGAMATION-LIMIT+ 就自动断组；
;;;   * COM-UNDO / COM-REDO 与它们的按键真的在命令表里。
;;;
;;; 这里跑的是引擎 + 命令边界的模拟（RUN-COMMAND 照 GUI.LISP 的 execute-frame-command
;;; 写）；真窗口里按 C-_ 那一路另在会话里验。
;;;
;;;   sbcl --non-interactive --load check-undo.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (incf *checks*)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

;;; ---------------------------------------------------------------------------
;;; 小工具
;;; ---------------------------------------------------------------------------

(defun make-buffer (&optional (text ""))
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream (eikonal.text.editing:point buffer) stream))
    ;; 读进来的那些不是「编辑」；明确清一次，免得测试之间互相影响。
    (eikonal.base:clear-undo-history buffer)
    buffer))

(defun text-of (buffer)
  (eikonal.base:buffer-text buffer))

(defun spans (buffer)
  (mapcar (lambda (decoration)
            (list (eikonal.base:decoration-start-line decoration)
                  (eikonal.base:decoration-start-column decoration)
                  (eikonal.base:decoration-end-line decoration)
                  (eikonal.base:decoration-end-column decoration)))
          (eikonal.base:buffer-decorations buffer)))

(defun undo-depth (buffer)
  (length (eikonal.base:undo-groups buffer)))

(defun redo-depth (buffer)
  (length (eikonal.base:redo-groups buffer)))

(defun open-entry-count (buffer)
  (let ((group (eikonal.base:undo-open-group buffer)))
    (if group (eikonal.base:undo-group-entry-count group) 0)))

(defun run-command (command buffer thunk)
  "模拟 GUI.LISP 里 EXECUTE-FRAME-COMMAND 的命令边界：非打字的命令**执行前**先把攒着
的打字封口（当前缓冲区就是这里传进来的 BUFFER），执行完再把这次命令碰过的缓冲区封口；
打字的命令两头都不封，于是接着打还是同一组。"
  (let ((eikonal.base:*undo-recording*      t)
        (eikonal.base:*undo-touched-buffers* '())
        (eikonal.base:*undo-direction*      :undo))
    (unless (eikonal.editor.base::undo-amalgamating-command-p command)
      (eikonal.base:seal-undo-group buffer))
    (unwind-protect (funcall thunk)
      (unless (eikonal.editor.base::undo-amalgamating-command-p command)
        (dolist (buffer eikonal.base:*undo-touched-buffers*)
          (eikonal.base:seal-undo-group buffer))))))

(defun type-command (buffer char)
  "当作一次 COM-INSERT-ITEM 命令插一个字符。"
  (let ((cursor (eikonal.text.editing:point buffer)))
    (run-command (list 'eikonal.editor.base::com-insert-item char) buffer
                 (lambda () (eikonal.text.editing:insert-item cursor char)))))

(defun type-command-string (buffer string)
  (loop for char across string
        do (type-command buffer char)))

(defun plain-delete (buffer position)
  "当作一次删除命令：删掉 POINT 处那一个 item（C-d 走的就是这条路）。"
  (let ((cursor (eikonal.text.editing:point buffer)))
    (setf (eikonal.cluffer:cursor-position cursor) position)
    (run-command '(eikonal.editor.base::com-delete-item) buffer
                 (lambda () (eikonal.text.editing:delete-item-forward cursor)))))

;;; ---------------------------------------------------------------------------
;;; 1. 打字：连续的命令合成一组，一次 C-_ 全撤
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer)))
  (type-command-string buffer "abc")
  (check "打 3 个字：还没到命令边界以外的封口，一组在攒" (= (undo-depth buffer) 0))
  (check "攒着的这组有 3 条记录" (= (open-entry-count buffer) 3)
         (format nil "~a" (open-entry-count buffer)))
  (check "一次撤销把 3 个字全撤掉"
         (and (eikonal.base:undo-once buffer) (equal (text-of buffer) ""))
         (format nil "~s" (text-of buffer)))
  (check "撤完：撤销栈空、重做栈一组"
         (and (zerop (undo-depth buffer)) (= (redo-depth buffer) 1))
         (format nil "撤销 ~a 组 / 重做 ~a 组" (undo-depth buffer) (redo-depth buffer))))

;;; ---------------------------------------------------------------------------
;;; 2. 非打字命令（换行）自成一步；重做一步一步走回来
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer)))
  (type-command-string buffer "ab")
  (type-command buffer #\Newline)
  ;; 换行前先把「ab」那一组封了口，换行自己又是（不合并的）一条命令、末尾再封一组，
  ;; 所以这里是两组：打字一组、换行一组。
  (check "换行的前后各封一组，换行不并进打字里" (= (undo-depth buffer) 2)
         (format nil "~a" (undo-depth buffer)))
  (type-command-string buffer "cd")
  (check "文本是两行" (equal (text-of buffer) (format nil "ab~%cd"))
         (format nil "~s" (text-of buffer)))
  (eikonal.base:undo-once buffer)
  (check "撤一次：只撤掉第二行的字" (equal (text-of buffer) (format nil "ab~%"))
         (format nil "~s" (text-of buffer)))
  (eikonal.base:undo-once buffer)
  (check "再撤：换行也回去了" (equal (text-of buffer) "ab")
         (format nil "~s" (text-of buffer)))
  (eikonal.base:undo-once buffer)
  (check "再撤：回到空缓冲区" (equal (text-of buffer) "")
         (format nil "~s" (text-of buffer)))
  (eikonal.base:redo-once buffer)
  (check "重做一次：ab" (equal (text-of buffer) "ab") (format nil "~s" (text-of buffer)))
  (eikonal.base:redo-once buffer)
  (check "重做两次：换行回来" (equal (text-of buffer) (format nil "ab~%"))
         (format nil "~s" (text-of buffer)))
  (eikonal.base:redo-once buffer)
  (check "重做三次：cd 回来" (equal (text-of buffer) (format nil "ab~%cd"))
         (format nil "~s" (text-of buffer)))
  (check "重做到头了给 NIL" (null (eikonal.base:redo-once buffer))))

;;; ---------------------------------------------------------------------------
;;; 3. 删除的逆操作：删掉的 item 要原样插回来
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abcdef")))
  (plain-delete buffer 3)
  (check "C-d 删掉 d" (equal (text-of buffer) "abcef") (format nil "~s" (text-of buffer)))
  (check "撤销把 d 插回来" (and (eikonal.base:undo-once buffer)
                               (equal (text-of buffer) "abcdef"))
         (format nil "~s" (text-of buffer)))
  ;; 光标不单独记：它按行/位置的粘性语义跟着回去 —— 恢复出来的 item 停在光标左边
  ;; （POINT 在列 3 上，插入进来的 d 是右粘的，于是光标停在它右边的列 4）。
  (check "撤销删除后光标在恢复出来的 item 右边"
         (= (eikonal.cluffer:cursor-position (eikonal.text.editing:point buffer)) 4)
         (format nil "~a" (eikonal.cluffer:cursor-position (eikonal.text.editing:point buffer))))
  (check "重做再删掉" (and (eikonal.base:redo-once buffer)
                          (equal (text-of buffer) "abcef"))
         (format nil "~s" (text-of buffer)))
  (check "重做之后光标又回到删除点"
         (= (eikonal.cluffer:cursor-position (eikonal.text.editing:point buffer)) 3)
         (format nil "~a" (eikonal.cluffer:cursor-position (eikonal.text.editing:point buffer)))))

;;; ---------------------------------------------------------------------------
;;; 4. 跨行结构的删除：删换行（合行）也要能倒回去
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer (format nil "abc~%def"))))
  (let ((cursor (eikonal.text.editing:point buffer)))
    ;; 把 POINT 挪到第二行行首，Backspace 一下：合行。
    (eikonal.cluffer:detach-cursor cursor)
    (eikonal.cluffer:attach-cursor cursor (eikonal.cluffer:find-line buffer 1) 0)
    (run-command '(eikonal.editor.base::com-erase-item) buffer
                 (lambda () (eikonal.text.editing:delete-item-backward cursor))))
  (check "Backspace 在行首把两行并起来" (equal (text-of buffer) "abcdef")
         (format nil "~s" (text-of buffer)))
  (eikonal.base:undo-once buffer)
  (check "撤销把换行拆回来" (equal (text-of buffer) (format nil "abc~%def"))
         (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 5. 一次命令里先插字再合行：两个原始编辑同属一步，一次撤销都要倒回去
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer (format nil "ab~%cd"))))
  (eikonal.base:with-undo-group
    (eikonal.cluffer:insert-item-at-position (eikonal.cluffer:find-line buffer 1) #\X 0)
    (eikonal.cluffer:join-line (eikonal.cluffer:find-line buffer 0)))
  (check "插字 + 合行" (equal (text-of buffer) "abXcd") (format nil "~s" (text-of buffer)))
  (eikonal.base:undo-once buffer)
  (check "一次撤销把这一组里的两个原始编辑都倒回去"
         (equal (text-of buffer) (format nil "ab~%cd"))
         (format nil "~s" (text-of buffer)))
  (eikonal.base:redo-once buffer)
  (check "重做把两个都再做一遍" (equal (text-of buffer) "abXcd")
         (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 6. 记行号不记行对象：被合行销毁的是那**后一行**，而更早一组里那条插入正是冲着它去的
;;;
;;; 时序：第一组往第二行插入 X（记下「第二行、列 0」）；第二组再把第二行并进第一行 ——
;;; 那个行对象从此不在缓冲区里。撤销合行会造出一个**新的**第二行对象；接着撤销插入时，
;;; 只有按行号重新找，才找得到那行。记行对象的实现会在这一步静默什么也不做。
;;; ---------------------------------------------------------------------------

(let* ((buffer (make-buffer (format nil "ab~%cd")))
       (doomed (eikonal.cluffer:find-line buffer 1)))
  (eikonal.base:with-undo-group
    (eikonal.cluffer:insert-item-at-position doomed #\X 0))
  (check "起点：X 插在第二行上" (equal (text-of buffer) (format nil "ab~%Xcd"))
         (format nil "~s" (text-of buffer)))
  (eikonal.base:with-undo-group
    (eikonal.cluffer:join-line (eikonal.cluffer:find-line buffer 0)))
  (check "合行之后 X 在第一行里" (equal (text-of buffer) "abXcd")
         (format nil "~s" (text-of buffer)))
  (eikonal.base:undo-once buffer)
  (check "撤销合行：拆回两行" (equal (text-of buffer) (format nil "ab~%Xcd"))
         (format nil "~s" (text-of buffer)))
  (check "回归的前提：合行确实换掉了第二行那个对象"
         (not (eq doomed (eikonal.cluffer:find-line buffer 1)))
         (format nil "~s" (eikonal.cluffer:find-line buffer 1)))
  (eikonal.base:undo-once buffer)
  (check "按行号撤销插入：X 被拿掉（记行对象的实现在这里会是 ab~%Xcd）"
         (equal (text-of buffer) (format nil "ab~%cd"))
         (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 7. 装饰跟着一起回去
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abcdef")))
  (eikonal.base:add-decoration buffer 0 1 0 3 '(:ink :red))
  (eikonal.base:clear-undo-history buffer)
  (check "起点：span 1..3" (equal (spans buffer) '((0 1 0 3)))
         (format nil "~s" (spans buffer)))
  (eikonal.base:with-undo-group
    (let ((cursor (eikonal.text.editing:point buffer)))
      (setf (eikonal.cluffer:cursor-position cursor) 2)
      (eikonal.text.editing:insert-item cursor #\X))
    (eikonal.base:adjust-decorations-for-insertion buffer 0 2 1))
  (check "插入后：文本长了，span 也跟着长" (and (equal (text-of buffer) "abXcdef")
                                                (equal (spans buffer) '((0 1 0 4))))
         (format nil "~s ~s" (text-of buffer) (spans buffer)))
  (eikonal.base:undo-once buffer)
  (check "撤销：文本回来" (equal (text-of buffer) "abcdef") (format nil "~s" (text-of buffer)))
  (check "撤销：装饰也回来" (equal (spans buffer) '((0 1 0 3)))
         (format nil "~s" (spans buffer)))
  (eikonal.base:redo-once buffer)
  (check "重做：文本与装饰一起回来"
         (and (equal (text-of buffer) "abXcdef") (equal (spans buffer) '((0 1 0 4))))
         (format nil "~s ~s" (text-of buffer) (spans buffer))))

;;; 装饰真的整张表被换掉时（清空 / 重新铺）也要回得来。
(let ((buffer (make-buffer "abc")))
  (eikonal.base:clear-undo-history buffer)
  (eikonal.base:with-undo-group
    (eikonal.base:add-decoration buffer 0 0 0 2 '(:ink :blue)))
  (check "加了装饰" (equal (spans buffer) '((0 0 0 2))) (format nil "~s" (spans buffer)))
  (eikonal.base:undo-once buffer)
  (check "撤销装饰的添加" (null (spans buffer)) (format nil "~s" (spans buffer)))
  (eikonal.base:redo-once buffer)
  (check "重做装饰的添加" (equal (spans buffer) '((0 0 0 2))) (format nil "~s" (spans buffer))))

;;; ---------------------------------------------------------------------------
;;; 8. 改没改是比出来的：撤销回到落盘那份就又是「没改」
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abc")))
  (eikonal.base:note-buffer-saved buffer)
  (check "刚记完「盘上那份」-> 没改" (not (eikonal.base:buffer-modified-p buffer)))
  (type-command buffer #\d)
  (check "打一个字 -> 改了" (eikonal.base:buffer-modified-p buffer))
  (eikonal.base:undo-once buffer)
  (check "撤销回去 -> 又算没改" (not (eikonal.base:buffer-modified-p buffer)))
  (check "文本也回来了" (equal (text-of buffer) "abc")))

;;; ---------------------------------------------------------------------------
;;; 9. 撤销之后的新编辑让重做历史作废
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abc")))
  (type-command buffer #\d)
  (eikonal.base:undo-once buffer)
  (check "撤销后有得重做" (= (redo-depth buffer) 1) (format nil "~a" (redo-depth buffer)))
  (type-command buffer #\Z)
  ;; 打字命令不封口，所以「作废」发生在这一组落定的那一刻 —— REDO-ONCE 一进来就会
  ;; 把攒着的那组封掉，于是它撤不出任何东西。
  (check "新编辑一落定，重做历史就作废" (null (eikonal.base:redo-once buffer)))
  (check "重做栈空了" (zerop (redo-depth buffer)) (format nil "~a" (redo-depth buffer)))
  (check "文本是 abcZ（重做没有把它改回去）" (equal (text-of buffer) "abcZ")
         (format nil "~s" (text-of buffer)))
  (check "新编辑自己可以撤销" (and (eikonal.base:undo-once buffer)
                                  (equal (text-of buffer) "abc"))
         (format nil "~s" (text-of buffer))))

;;; ---------------------------------------------------------------------------
;;; 10. 命令之外的编辑不进历史（读文件、REPL、脚本直接改缓冲区）
;;; ---------------------------------------------------------------------------

(let ((buffer (make-buffer "abc")))
  (eikonal.text.editing:insert-item (eikonal.text.editing:point buffer) #\Z)
  (check "没在命令/组里的编辑：文本确实改了" (equal (text-of buffer) "abcZ"))
  (check "但没进历史" (and (zerop (undo-depth buffer)) (zerop (open-entry-count buffer))))
  (check "于是也没得撤销" (null (eikonal.base:undo-once buffer))))

;;; ---------------------------------------------------------------------------
;;; 11. 连续打字合并到上限就断组
;;; ---------------------------------------------------------------------------

(let* ((limit eikonal.base:+undo-amalgamation-limit+)
       (buffer (make-buffer)))
  (type-command-string buffer (make-string (1+ limit) :initial-element #\x))
  (check "攒到上限就断出一组" (= (undo-depth buffer) 1)
         (format nil "~a" (undo-depth buffer)))
  (check "断出来的那组只有最后 1 条" (= (open-entry-count buffer) 1)
         (format nil "~a" (open-entry-count buffer)))
  (eikonal.base:undo-once buffer)
  (check "撤销只吃掉断出来的那一个" (= (length (text-of buffer)) limit)
         (format nil "~a" (length (text-of buffer)))))

;;; ---------------------------------------------------------------------------
;;; 12. 历史跟着缓冲区走：两块缓冲区互不影响
;;; ---------------------------------------------------------------------------

(let ((one (make-buffer "one")) (two (make-buffer "two")))
  (type-command one #\1)
  (type-command two #\2)
  (eikonal.base:undo-once one)
  (check "撤一块不动另一块" (and (equal (text-of one) "one")
                                (equal (text-of two) "two2"))
         (format nil "~s / ~s" (text-of one) (text-of two)))
  (eikonal.base:undo-once two)
  (check "另一块自己也撤得掉" (equal (text-of two) "two"))
  (check "撤光了给 NIL" (null (eikonal.base:undo-once two))))

;;; ---------------------------------------------------------------------------
;;; 13. 命令层：按键绑定与「哪些命令算打字」
;;; ---------------------------------------------------------------------------

(defun find-gesture-item (table char &rest modifiers)
  "在 TABLE 里按键（字符 + 修饰键）找菜单项。多键绑定的第一键会是一张前缀子表。"
  (block nil
    (eikonal.clim:map-over-command-table-keystrokes
     (lambda (name gesture item)
       (declare (ignore name))
       (when (and (eql (car gesture) char)
                  (eql (apply #'eikonal.clim:make-modifier-state (cdr gesture))
                       (apply #'eikonal.clim:make-modifier-state modifiers)))
         (return item)))
     table)))

(defun bound-command (table char &rest modifiers)
  "TABLE 里这条按键绑到哪条命令（返回命令形式，如 (COM-UNDO)）；绑的是前缀表就把那张
子命令表（真的表对象）给出来。"
  (let ((item (apply #'find-gesture-item table char modifiers)))
    (when item
      (case (eikonal.clim:command-menu-item-type item)
        (:menu (eikonal.clim:find-command-table
                (eikonal.clim:command-menu-item-value item)))
        (:command (eikonal.clim:command-menu-item-value item))
        (otherwise nil)))))

(let* ((table (eikonal.clim:find-command-table 'eikonal.editor.base::global-table))
       (fundamental (eikonal.clim:find-command-table
                     'eikonal.editor.base:fundamental-table))
       (prefix (bound-command table #\x :control))
       (undo (list 'eikonal.editor.base::undo))
       (redo (list 'eikonal.editor.base::redo)))
  ;; 按键绑在 global-table 上，而文本窗格查的是 fundamental-table（它继承前者）——
  ;; 两件事都要验：绑定在不在，以及编辑区那张表真的继承得到。MAP-OVER-COMMAND-TABLE-
  ;; KEYSTROKES 默认**不**看继承（INHERIT-KEYSTROKES 是另一回事），所以这里分开验。
  (check "编辑区那张表继承 global-table"
         (member table (eikonal.clim:command-table-inherit-from fundamental))
         (format nil "~s" (eikonal.clim:command-table-inherit-from fundamental)))
  (check "C-_ 绑到 undo" (equal (bound-command table #\_ :control) undo)
         (format nil "~s" (bound-command table #\_ :control)))
  (check "C-/ 绑到 undo" (equal (bound-command table #\/ :control) undo)
         (format nil "~s" (bound-command table #\/ :control)))
  (check "C-x 是前缀命令表" (typep prefix 'eikonal.clim:command-table)
         (format nil "~s" prefix))
  (check "C-x u 绑到 undo" (equal (and prefix (bound-command prefix #\u)) undo)
         (format nil "~s" (and prefix (bound-command prefix #\u))))
  (check "C-? 绑到 redo" (equal (bound-command table #\? :control) redo)
         (format nil "~s" (bound-command table #\? :control))))

(check "打字的命令算合并（普通字符）"
       (eikonal.editor.base::undo-amalgamating-command-p
        (list 'eikonal.editor.base::com-insert-item #\a)))
(check "换行的 command 不算合并"
       (not (eikonal.editor.base::undo-amalgamating-command-p
             (list 'eikonal.editor.base::com-insert-item #\Newline))))
(check "删除命令不算合并"
       (not (eikonal.editor.base::undo-amalgamating-command-p
             '(eikonal.editor.base::com-delete-item))))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ DONE~%"
        (- *checks* *failures*) *failures*)
(finish-output)
;; 有失败就非零退出：CHECK-ALL 只看退出码。
(uiop:quit (if (zerop *failures*) 0 1))
