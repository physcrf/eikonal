;;; check-selection-text-range-cross-child.lisp --- 选区跨块内子节点时不能丢底色。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive \
;;;     --load dev/probes/check-selection-text-range-cross-child.lisp
;;;
;;; 用户 2026-12 报：shift+right 启动选区后按 C-e 跳到行末或下移到下一行，
;;; 被选到的内容没有蓝色底色。根因：`DOCUMENT-SELECTION-TEXT-RANGE` 用
;;; 「根层下标 + 偏移」手算比较端点，而页文档的端点是路径位置
;;; （如 #(13 6):30 与 #(13 12):0：根层下标同为 13、偏移 30 > 0），
;;; 于是非空选区被判成空 → 装饰矩形 0 个 → 不画选区底色。
;;;
;;; 不是门禁，不进 `make test`。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defun text-range-fn ()
  (let ((symbol (find-symbol "DOCUMENT-SELECTION-TEXT-RANGE" "EIKONAL.EDITOR.BASE")))
    (unless (and symbol (fboundp symbol))
      (error "找不到 DOCUMENT-SELECTION-TEXT-RANGE"))
    (symbol-function symbol)))

(defun path-pos (path offset &optional internal)
  (eikonal.document:make-document-position-path path offset internal))

(defun range-of (start end)
  (eikonal.document:make-document-range start end))

(defun range-path (range)
  (and range
       (list (coerce (eikonal.document:document-position-path
                      (eikonal.document:document-range-start range))
                     'list)
             (coerce (eikonal.document:document-position-path
                      (eikonal.document:document-range-end range))
                     'list))))

(let ((fn (text-range-fn)))
  ;; 1. 页文档跨子节点：根层下标相同、偏移一大一小（旧代码误判为空）。
  (let ((range (range-of (path-pos #(13 6) 30)
                         (path-pos #(13 12) 0))))
    (check "块内跨子节点选区保留文本段"
           (equal (range-path (funcall fn nil range))
                  '((13 6) (13 12)))
           (format nil "~s" (funcall fn nil range))))

  ;; 2. 扁平（顶层）选区行为不变。
  (let ((range (range-of (path-pos #(3) 5) (path-pos #(5) 2))))
    (check "顶层跨节点选区行为不变"
           (equal (range-path (funcall fn nil range)) '((3) (5)))
           (format nil "~s" (funcall fn nil range))))

  ;; 3. 行内对象端点的裁剪仍生效（起点在对象内部 → 从下一个兄弟开始）。
  (let ((range (range-of (path-pos #(2 1) 0 #(0 1))
                         (path-pos #(2 3) 4))))
    (check "行内对象起点裁剪到下一兄弟"
           (equal (range-path (funcall fn nil range)) '((2 2) (2 3)))
           (format nil "~s" (funcall fn nil range))))

  ;; 4. 整个选区都在一个行内对象内部 → 没有文本段。
  (let ((range (range-of (path-pos #(2 1) 0 #(0 1))
                         (path-pos #(2 1) 0 #(0 3)))))
    (check "纯对象内选区没有文本段"
           (null (funcall fn nil range))
           (format nil "~s" (funcall fn nil range))))

  ;; 5. 空选区仍返回 NIL。
  (let ((range (range-of (path-pos #(13 6) 30) (path-pos #(13 6) 30))))
    (check "空选区返回 NIL"
           (null (funcall fn nil range)))))

(format t "~&@@@ 汇总 ~d 项，失败 ~d 项~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
