;;; check-chooser-card-header-order.lisp --- 选择卡滚动时标题不能被行区盖住。
;;;
;;; 用户 2026-12-27（身份选择卡截图）：「身份选择卡有重叠的情况」：
;;; 卡片里有 11 个带说明的条目（11*48=528px），视口只有 502px，选中末项时
;;; picker 把行区上滚 26px，首行顶边高出 content-top，压在标题带（身份 / 选择对话身份）
;;; 上。绘制裁剪在浮层 pane 上不起作用，所以行区必须画在标题之前、标题带最后重铺。
;;; 探针记录 DRAW-CHOOSER-CARD 的 draw-text* 调用顺序：标题必须晚于所有行标签。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-chooser-card-header-order.lisp

(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_RUN") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.clim.raster-image" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)

(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output)
  ok)

(defparameter *items*
  (loop for i from 1 to 11
        collect (list :label (format nil "persona-~2,'0d" i)
                      :description (format nil "description line ~d" i)
                      :value i)))

(defun card-draw-order (&key (scroll 0) (selection 0))
  "画一次选择卡，返回 (values 标题第一次出现的字符偏移 所有行标签里最晚的偏移 日志长度 行标签数)。"
  (let* ((rect (eikonal.clim:make-bounding-rectangle 4 4 564 596))
         (log (with-output-to-string (sink)
                (let ((*trace-output* sink))
                  (trace eikonal.clim:draw-text*)
                  (unwind-protect
                       (eikonal.clim.raster-image:with-output-to-rgba-pattern
                           (stream :width 600 :height 640)
                         (eikonal.editor.base::draw-chooser-card
                          stream rect *items*
                          :eyebrow "identity" :title "Choose persona"
                          :selection selection :scroll scroll
                          :viewport-height 502))
                    (untrace eikonal.clim:draw-text*))))))
    (labels ((first-at (needle) (search needle log))
             (last-at (needle)
               (loop for start = (search needle log)
                     then (search needle log :start2 (1+ start))
                     while start maximize start)))
      (let ((title-at (first-at "Choose persona"))
            (label-ends (loop for item in *items*
                              for label = (getf item :label)
                              collect (last-at label))))
        (values title-at (apply #'max 0 (remove nil label-ends)) (length log)
                (count-if #'identity label-ends))))))

(defun run-case (scroll selection label)
  (handler-case
      (multiple-value-bind (title-at last-label-at log-length n-labels)
          (card-draw-order :scroll scroll :selection selection)
        (format t "~&@@@ scroll=~d 标题偏移=~s 最后行标签偏移=~s 日志长度=~s 行标签数=~d~%"
                scroll title-at last-label-at log-length n-labels)
        (check (format nil "~a：卡片同时画了标题和行标签" label)
               (and title-at last-label-at (> n-labels 0))
               (format nil "title=~s labels=~d" title-at n-labels))
        (check (format nil "~a：标题在所有行标签之后绘制（行区不盖标题）" label)
               (and title-at last-label-at (< last-label-at title-at))
               (format nil "title-at=~s last-label-at=~s" title-at last-label-at)))
    (error (e)
      (incf *failures*)
      (format t "~&@@@ ERROR: ~a~%"
              (substitute #\Space #\Newline (princ-to-string e))))))

(run-case 26 10 "滚动 26px")
(run-case 0 0 "未滚动")

(format t "~&@@@ CHOOSER-CARD-HEADER-ORDER ~a failures=~d~%"
        (if (zerop *failures*) "OK" "FAILED") *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
