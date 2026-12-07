;;; TEXT-BUFFER-DECORATIONS：text-buffer 的 decorations 就是它的 annotations。
;;;
;;; 方向：**decorations 是存储，annotations 是 document 协议的投影**。好处是现有
;;; decorations 代码（isearch 高亮、语法着色、replace-decorations）一行不改就能用；
;;; document 层（排版、命中、导出）看到的仍是 annotations。
;;;
;;; text-buffer 的编辑走 document 协议（TEXT-DOCUMENT-EDIT），所以装饰的平移由
;;; CAPTURE-BUFFER-DECORATIONS / MAP-BUFFER-DECORATIONS 在同一次编辑里完成——用的是
;;; 与注解相同的两个映射函数，规则不会分叉。
(cl:in-package #:eikonal.buffer)

;;; ---------------------------------------------------------------------------
;;; decorations → annotations（document 协议的读侧）
;;; ---------------------------------------------------------------------------

(defun %text-buffer-annotations (buffer)
  (let ((annotations '()))
    (dolist (decoration (decorations buffer))
      (let ((start (document-line-column-position
                    buffer
                    (decoration-start-line decoration)
                    (decoration-start-column decoration)))
            (end (document-line-column-position
                  buffer
                  (decoration-end-line decoration)
                  (decoration-end-column decoration))))
        (when (doc:position< start end)
          (push (doc:make-annotation
                 start end (decoration-attributes decoration))
                annotations))))
    (nreverse annotations)))

(defmethod doc:document-annotations ((buffer text-buffer))
  (%text-buffer-annotations buffer))

(defmethod doc:document-annotations-projection-p ((buffer text-buffer))
  "TEXT-BUFFER 的 annotations 是 decorations 的投影；不要写 %ANNOTATIONS 槽。"
  (declare (ignore buffer))
  t)

(defmethod doc:document-annotation-change-bumps-revision-p ((buffer text-buffer))
  "decorations 是视图属性：改它只通知，不前进内容 revision。"
  (declare (ignore buffer))
  nil)

(defmethod doc:document-add-annotation ((buffer text-buffer) annotation)
  "annotation 写进来就是一条 decoration（text-buffer 的属性真相在 decorations）。

DP1.1：document 注解现在接受嵌套路径，但 text-buffer 的注解投影是（行, 列），
只表达根级位置；块内注解属于 tree document，这里显式拒绝而不是让 line-column
去猜一个嵌套路径。"
  (dolist (position (list (doc:annotation-start annotation)
                          (doc:annotation-end annotation)))
    (when (> (length (doc:document-position-path position)) 1)
      (error 'doc:document-boundary-error :document buffer :position position)))
  (doc::check-annotation-span buffer annotation)
  (multiple-value-bind (start-line start-column)
      (document-position-line-column buffer (doc:annotation-start annotation))
    (multiple-value-bind (end-line end-column)
        (document-position-line-column buffer (doc:annotation-end annotation))
      (doc:with-document-edit (buffer)
        (add-decoration buffer start-line start-column end-line end-column
                        (doc:annotation-attributes annotation))))
    buffer))

(defmethod doc:document-clear-annotations ((buffer text-buffer))
  (doc:with-document-edit (buffer)
    (clear-decorations buffer))
  buffer)

;;; 事务快照 / 撤销恢复的是 decorations（与 adapter 的 document-change-state 同义）。
(defmethod doc:document-change-state ((buffer text-buffer))
  (decorations buffer))

(defmethod (setf doc:document-change-state) (state (buffer text-buffer))
  (setf (decorations buffer) state))

;;; ---------------------------------------------------------------------------
;;; 编辑后平移
;;; ---------------------------------------------------------------------------

(defmethod capture-buffer-decorations ((buffer text-buffer))
  (loop for decoration in (decorations buffer)
        collect (list decoration
                      (decoration-start-line decoration)
                      (decoration-start-column decoration)
                      (decoration-end-line decoration)
                      (decoration-end-column decoration))))

(defmethod map-buffer-decorations ((buffer text-buffer) locations mapper)
  (let ((result '()))
    (dolist (location locations)
      (destructuring-bind (decoration start-line start-column
                           end-line end-column)
          location
        (multiple-value-bind (new-start-line new-start-column)
            (funcall mapper start-line start-column t)
          (multiple-value-bind (new-end-line new-end-column)
              (funcall mapper end-line end-column nil)
            (when (or (< new-start-line new-end-line)
                      (and (= new-start-line new-end-line)
                           (< new-start-column new-end-column)))
              (push (make-decoration new-start-line new-start-column
                                     new-end-line new-end-column
                                     (decoration-attributes decoration))
                    result))))))
    (setf (decorations buffer) (nreverse result))
    (note-decoration-change buffer 0)
    buffer))
