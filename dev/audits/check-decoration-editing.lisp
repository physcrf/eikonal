;;; 审计 10：编辑时 decorations 会不会跟着动。
;;;
;;; 富文本的真正门槛不是"能不能画"，而是"打字时属性还在不在"。这里直接验证
;;; ADJUST-DECORATIONS-FOR-INSERTION / -DELETION 的算术（这两个函数由
;;; COM-INSERT-ITEM 与 COM-DELETE 调用，插字符 / C-d / Backspace 都会走到）。
;;;
;;;   sbcl --non-interactive --load check-decoration-editing.lisp
(cl:in-package #:cl-user)
;; 脚本按设计跑在 CL-USER（包内昵称在这里不存在，符号一律写真名）

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *failures* 0)

(defun check (label ok &optional detail)
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok label detail)
  (unless ok (incf *failures*)))

(defun make-buffer (&optional (text "abcdef"))
  (let ((buffer (eikonal.base:make-empty-standard-buffer)))
    (with-input-from-string (stream text)
      (eikonal.base:fill-buffer-from-stream
       (eikonal.text.editing:point buffer) stream))
    buffer))

(defun span (buffer)
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (if (null decoration)
        nil
        (list (eikonal.base:decoration-start-column decoration)
              (eikonal.base:decoration-end-column decoration)))))

(defun decorate (buffer start end)
  (eikonal.base:add-decoration buffer 0 start 0 end '(:ink :red))
  buffer)

;;; 1. 在 span 内部插入：span 变长（打进去的字继承属性）
(let ((buffer (decorate (make-buffer) 1 3)))
  (eikonal.base:adjust-decorations-for-insertion buffer 0 2 1)
  (check "在 span 内部插入 -> span 变长" (equal (span buffer) '(1 4))
         (format nil "~s" (span buffer))))

;;; 2. 在 span 起点插入：不进 span（Emacs 默认行为：前面的字不属于 span）
(let ((buffer (decorate (make-buffer) 1 3)))
  (eikonal.base:adjust-decorations-for-insertion buffer 0 1 1)
  (check "在 span 起点插入 -> span 右移" (equal (span buffer) '(2 4))
         (format nil "~s" (span buffer))))

;;; 2b. 在 span 之前插入：整体右移
(let ((buffer (decorate (make-buffer) 1 3)))
  (eikonal.base:adjust-decorations-for-insertion buffer 0 0 1)
  (check "在 span 之前插入 -> 整体右移" (equal (span buffer) '(2 4))
         (format nil "~s" (span buffer))))

;;; 3. 在 span 之后插入：不受影响
(let ((buffer (decorate (make-buffer) 1 3)))
  (eikonal.base:adjust-decorations-for-insertion buffer 0 4 1)
  (check "在 span 之后插入 -> 不变" (equal (span buffer) '(1 3))
         (format nil "~s" (span buffer))))

;;; 4. 在 span 内部删除一个 item：span 变短
(let ((buffer (decorate (make-buffer) 1 4)))
  (eikonal.base:adjust-decorations-for-deletion buffer 0 2 1)
  (check "在 span 内部删除 -> span 变短" (equal (span buffer) '(1 3))
         (format nil "~s" (span buffer))))

;;; 5. 删除 span 之前的 item：整体左移
(let ((buffer (decorate (make-buffer) 2 4)))
  (eikonal.base:adjust-decorations-for-deletion buffer 0 0 1)
  (check "在 span 之前删除 -> 整体左移" (equal (span buffer) '(1 3))
         (format nil "~s" (span buffer))))

;;; 6. 删掉整个 span：decoration 消失
(let ((buffer (decorate (make-buffer) 2 4)))
  (eikonal.base:adjust-decorations-for-deletion buffer 0 2 2)
  (check "整个 span 被删 -> decoration 消失" (null (span buffer))
         (format nil "~s" (span buffer))))

;;; 7. 跨行的 decoration 不动（本回合不处理跨行编辑）
(let ((buffer (make-buffer (format nil "ab~%cd"))))
  (eikonal.base:add-decoration buffer 0 1 1 1 '(:ink :red))
  (eikonal.base:adjust-decorations-for-insertion buffer 0 0 1)
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (check "跨行 decoration 在单行编辑时保持原样"
           (and (= (eikonal.base:decoration-start-line decoration) 0)
                (= (eikonal.base:decoration-start-column decoration) 1)
                (= (eikonal.base:decoration-end-line decoration) 1)
                (= (eikonal.base:decoration-end-column decoration) 1))
           (format nil "~s" decoration))))

;;; 8. 变更通知：编辑过的那一行会被报出来
(let ((buffer (decorate (make-buffer) 1 3)))
  (eikonal.base:consume-decoration-change buffer)   ; 清掉 add 的
  (eikonal.base:adjust-decorations-for-insertion buffer 0 1 1)
  (check "编辑后报出受影响的行" (= (eikonal.base:consume-decoration-change
                                    buffer)
                                   0)
         (format nil "~a" (eikonal.base:consume-decoration-change buffer))))

;;; --- 换行：行被切开 / 两行合并时，属性要跟着走 ---

(defun span* (buffer)
  (let ((decoration (first (eikonal.base:buffer-decorations buffer))))
    (if (null decoration)
        nil
        (list (eikonal.base:decoration-start-line decoration)
              (eikonal.base:decoration-start-column decoration)
              (eikonal.base:decoration-end-line decoration)
              (eikonal.base:decoration-end-column decoration)))))

(defun decorate-line (buffer start-line start-column end-line end-column)
  (eikonal.base:add-decoration buffer start-line start-column
                                      end-line end-column '(:ink :red))
  buffer)

;;; 9. 真的切开一行（eikonal.cluffer:split-line）后迁移 span
(let* ((buffer (decorate (make-buffer) 2 5))
       (cursor (eikonal.text.editing:point buffer)))
  (setf (eikonal.cluffer:cursor-position cursor) 3)
  (eikonal.cluffer:split-line cursor)
  (eikonal.base:adjust-decorations-for-line-split buffer 0 3)
  (check "行在 span 中间切开 -> span 跨到新行"
         (equal (span* buffer) '(0 2 1 2))
         (format nil "~s（缓存区 = ~s）" (span* buffer)
                 (loop for i from 0 below (eikonal.cluffer:line-count buffer)
                       collect (coerce (eikonal.cluffer:items
                                        (eikonal.cluffer:find-line buffer i)) 'string)))))

;;; 10. 切点在 span 之前：整个 span 移到下一行
(let ((buffer (decorate (make-buffer) 4 6)))
  (eikonal.base:adjust-decorations-for-line-split buffer 0 3)
  (check "切点在 span 之前 -> span 下移一行" (equal (span* buffer) '(1 1 1 3))
         (format nil "~s" (span* buffer))))

;;; 11. 切点在 span 之后：不变
(let ((buffer (decorate (make-buffer) 0 2)))
  (eikonal.base:adjust-decorations-for-line-split buffer 0 3)
  (check "切点在 span 之后 -> 不变" (equal (span* buffer) '(0 0 0 2))
         (format nil "~s" (span* buffer))))

;;; 11b. 切点在**下面一行**之前：那一行整体下移，与它自己的列无关
;;;      —— 这一条原来会红：列 <= 切点列时下面各行不下移（实测 span (1,0)-(1,2)
;;;      在第 0 行第 3 列切分后停在 (1,0)-(1,2)，而它该到第 2 行）。
(let ((buffer (make-buffer (format nil "abcdef~%ghijkl"))))
  (decorate-line buffer 1 0 1 2)
  (eikonal.base:adjust-decorations-for-line-split buffer 0 3)
  (check "切点在上面 -> 下面那一行整体下移" (equal (span* buffer) '(2 0 2 2))
         (format nil "~s" (span* buffer))))

;;; 11c. 更下面的一行同理（列同样小于切点列）
(let ((buffer (make-buffer (format nil "abcdef~%ghijkl~%mnopqr"))))
  (decorate-line buffer 2 1 2 3)
  (eikonal.base:adjust-decorations-for-line-split buffer 0 3)
  (check "切点隔一行 -> 更下面那行也下移" (equal (span* buffer) '(3 1 3 3))
         (format nil "~s" (span* buffer))))

;;; 12. 合并两行：下一行的 span 移到本行末尾之后
(let ((buffer (decorate-line (make-buffer (format nil "abc~%def")) 1 0 1 2)))
  (eikonal.base:adjust-decorations-for-line-join buffer 0 3)
  (check "合并两行 -> 下一行的 span 接在本行后面"
         (equal (span* buffer) '(0 3 0 5))
         (format nil "~s" (span* buffer))))

;;; 13. 合并后，再下面的行整体上移
(let ((buffer (decorate-line (make-buffer (format nil "abc~%def~%ghi")) 2 0 2 2)))
  (eikonal.base:adjust-decorations-for-line-join buffer 0 3)
  (check "合并后第三行变第二行" (equal (span* buffer) '(1 0 1 2))
         (format nil "~s" (span* buffer))))

;;; 14. 跨合并点的 span 连成一段
(let ((buffer (decorate-line (make-buffer (format nil "abc~%def")) 0 1 1 2)))
  (eikonal.base:adjust-decorations-for-line-join buffer 0 3)
  (check "跨合并点的 span 连成一段" (equal (span* buffer) '(0 1 0 5))
         (format nil "~s" (span* buffer))))

;;; --- 删除命令的判断：删的是"行内一个 item"还是"两行之间的换行" ---

(defun deletion-at (text line column direction &optional (unit 'eikonal.text.editing:item))
  (let* ((buffer (make-buffer text))
         (cursor (eikonal.text.editing:point buffer)))
    (eikonal.cluffer:detach-cursor cursor)
    (eikonal.cluffer:attach-cursor cursor (eikonal.cluffer:find-line buffer line))
    (setf (eikonal.cluffer:cursor-position cursor) column)
    (eikonal.editor.base::decorated-deletion buffer unit direction)))

(check "C-d 在行中 -> 删一个 item"
       (equal (deletion-at (format nil "abc") 0 1 :forward) '(:items 0 1 1))
       (format nil "~s" (deletion-at (format nil "abc") 0 1 :forward)))
(check "C-d 在行尾（不是最后一行）-> 删换行，带上本行长度"
       (equal (deletion-at (format nil "abc~%def") 0 3 :forward) '(:newline 0 3))
       (format nil "~s" (deletion-at (format nil "abc~%def") 0 3 :forward)))
(check "C-d 在最后一行行尾 -> 无事可做"
       (null (deletion-at (format nil "abc") 0 3 :forward))
       (format nil "~s" (deletion-at (format nil "abc") 0 3 :forward)))
(check "Backspace 在行中 -> 删前一个 item"
       (equal (deletion-at (format nil "abc") 0 2 :backward) '(:items 0 1 1))
       (format nil "~s" (deletion-at (format nil "abc") 0 2 :backward)))
(check "Backspace 在行首（不是第一行）-> 合并到上一行"
       (equal (deletion-at (format nil "abc~%def") 1 0 :backward) '(:newline 0 3))
       (format nil "~s" (deletion-at (format nil "abc~%def") 1 0 :backward)))
(check "非 item 单位（词）不迁移"
       (null (deletion-at (format nil "abc def") 0 2 :forward 'eikonal.text.editing:word))
       (format nil "~s" (deletion-at (format nil "abc def") 0 2 :forward 'eikonal.text.editing:word)))

(format t "~&@@@ 失败数 = ~a~%@@@ DONE~%" *failures*)
(finish-output)
