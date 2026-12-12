;;; check-picker-i18n.lisp --- FM1.2/FM1.6：picker 的 CJK/RTL 行标签在纯层保留。
;;;
;;;   sbcl --non-interactive --load dev/probes/check-picker-i18n.lisp
;;;
;;; 不验字体/RTL 排版（那要活窗截图）；只验 list-navigable/list-cursor 不假设
;;; 标签是 ASCII、不反转 RTL 字符串、移动/环绕后标签身份不变。

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.focus" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(let* ((labels (list "中文标签" "日本語ラベル" "עברית" "العربية"))
       (rows (coerce (loop for label in labels
                           for index from 0
                           collect (eikonal.focus:make-list-row
                                    :label label :id index :source-index index))
                     'vector))
       (navigable (eikonal.focus:make-list-navigable :rows rows :wrap-p t))
       (cursor (make-instance 'eikonal.focus:list-cursor
                              :location (eikonal.focus:make-location
                                         :navigable navigable :position 0
                                         :revision 0))))
  (check "四行 CJK/RTL 标签都保留"
         (equal labels
                (loop for row across rows
                      collect (eikonal.focus:list-row-label row))))
  (eikonal.focus:cursor-move
   cursor (eikonal.focus:make-move-operation :unit :item :direction :next))
  (check "next 到第 1 行"
         (= 1 (eikonal.focus:location-position
               (eikonal.focus:cursor-location cursor))))
  (eikonal.focus:cursor-jump
   cursor (eikonal.focus:make-location
           :navigable navigable :position 3 :revision 0))
  (eikonal.focus:cursor-move
   cursor (eikonal.focus:make-move-operation :unit :item :direction :next))
  (check "RTL 行后再 next 环绕到 0"
         (= 0 (eikonal.focus:location-position
               (eikonal.focus:cursor-location cursor))))
  (check "环绕后标签仍是第一行的中文"
         (string= "中文标签"
                  (eikonal.focus:list-row-label
                   (eikonal.focus:navigable-item-at navigable 0)))))

(format t "~&@@@ PICKER-I18N：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ PICKER-I18N-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ PICKER-I18N-FAILED~%") (uiop:quit 1)))
