;;; 审计：输入法 (IME) 的合成事件与组合态管线（不启动真输入法）。
;;;
;;;   sbcl --non-interactive --load check-ime.lisp
;;;
;;; 真 fcitx5/ibus 的候选窗、XIM 连接仍要手工验；这里锁住的是 eikonal 这一侧：
;;; SDL2 的 committed text 被翻成逐字 key-press，组合态能从 port 读到并被绘制层消费。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(load (merge-pathnames "audit-support.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defclass fake-ime-port ()
  ((text :initarg :text :initform "" :reader fake-ime-text)
   (caret :initarg :caret :initform 0 :reader fake-ime-caret)))

(defclass fake-ime-pane (eikonal.editor.base:document-surface-pane) ())

(defvar *fake-ime-port* nil)

(defmethod eikonal.clim:port ((pane fake-ime-pane))
  (declare (ignore pane))
  *fake-ime-port*)

(defmethod eikonal.clim:text-editing-state ((port fake-ime-port) sheet)
  (declare (ignore sheet))
  (values (fake-ime-text port) (fake-ime-caret port)))

(let ((pane (make-instance 'fake-ime-pane)))
  (setf *fake-ime-port* (make-instance 'fake-ime-port :text "ni" :caret 2))
  (multiple-value-bind (text caret)
      (eikonal.editor.base::%document-surface-text-editing pane)
    (check "组合态从 port 读到绘制层" (equal text "ni"))
    (check "组合态的光标位置是输入法的位置" (= caret 2))))

(let ((pane (make-instance 'eikonal.editor.base:document-surface-pane)))
  (let ((events (eikonal.clim.sdl2::translate-text-input pane "你好" 0 10 20)))
    (check "committed text 逐字翻成 key-press"
           (equal (mapcar #'eikonal.clim:keyboard-event-character events)
                  (list #\你 #\好))))
  (check "Ctrl 组合不插入 committed text"
         (null (eikonal.clim.sdl2::translate-text-input
                pane "x" eikonal.clim:+control-key+ 0 0))))

(let ((pane (make-instance 'fake-ime-pane)))
  (setf *fake-ime-port* (make-instance 'fake-ime-port :text "" :caret 0))
  (multiple-value-bind (text caret)
      (eikonal.editor.base::%document-surface-text-editing pane)
    (check "空组合态清掉旧 preedit" (equal text ""))
    (check "空组合态的光标回到 0" (= caret 0))))

(unless (report-audit :label "IME 合成")
  (uiop:quit 1))
