;;; 标题字体的活窗口探针：真开一个编辑器窗口，往面板里放一条带 Markdown 标题（`##`）的助手
;;; 回答，确认标题走的是 FreeType 那份**真粗体黑体**、而且在**真面板流**（不是离屏
;;; RasterImage 流）上画得出来、布局没被搞乱：
;;;
;;;   1. 标题文字在输出记录里只出现一遍（叠画加重已经删掉：标题的粗是字重，不是多画几遍）；
;;;   2. 后面那行正文回到左边距（标题没有把后面的内容挤到右边）；
;;;   3. :HEI 族确实注册在 FreeType 那张表上、指向 Noto Sans CJK SC Bold（.ttc 索引 2）。
;;;
;;;   sbcl --non-interactive --load probe-heading-bold.lisp
;;;   # 不占屏幕：SDL_VIDEODRIVER=offscreen DISPLAY=:0 sbcl --non-interactive --load …
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-heading-bold-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 20)) until (funcall predicate) do (sleep 0.05))
  (funcall predicate))

;;; ---------------------------------------------------------------------------
;;; 开窗
;;; ---------------------------------------------------------------------------

(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "heading font probe")

(check "编辑器窗口起来了"
       (wait-until (lambda () (typep *eikonal* 'eikonal.clim:application-frame)))
       (format nil "~s" *eikonal*))
(sleep 3)

(defun frame-session ()
  (eikonal.editor.base::frame-chat-session *eikonal*))

(defun ensure-session ()
  (or (frame-session)
      (let ((session (eikonal.chat:make-chat-session)))
        (setf (eikonal.editor.base::frame-chat-session *eikonal*) session)
        session)))

(defun transcript-pane ()
  (eikonal.editor.base::frame-chat-transcript *eikonal*))

(defun transcript-text ()
  "把对话区最近一帧画出来的文本按顺序拼起来。"
  (let ((out (make-string-output-stream)))
    (labels ((walk (record)
               (when (eikonal.clim:text-displayed-output-record-p record)
                 (write-string (eikonal.clim:text-displayed-output-record-string record) out))
               (map nil #'walk (eikonal.clim:output-record-children record))))
      (walk (eikonal.clim:stream-output-history (transcript-pane))))
    (get-output-stream-string out)))

(defun count-occurrences (needle haystack)
  "NEEDLE 在 HAYSTACK 里出现几次（不重叠）。"
  (let ((count 0) (start 0) (n (length needle)))
    (loop for hit = (search needle haystack :start2 start)
          while hit
          do (incf count)
             (setf start (+ hit n)))
    count))

(defun text-record-x-containing (needle)
  "第一条含 NEEDLE 的文本记录的左沿 x（抠不到给 NIL）。"
  (let ((found nil))
    (labels ((walk (record)
               (when (and (null found)
                          (eikonal.clim:text-displayed-output-record-p record)
                          (search needle (eikonal.clim:text-displayed-output-record-string record)))
                  ;; BOUNDING-RECTANGLE* 返回 (values x1 y1 x2 y2)，SETF 只接第一个值 x1。
                  (setf found (eikonal.clim:bounding-rectangle* record)))
               (unless found (map nil #'walk (eikonal.clim:output-record-children record)))))
      (walk (eikonal.clim:stream-output-history (transcript-pane))))
    found))

;;; ---------------------------------------------------------------------------
;;; :HEI 注册在 FreeType 表上
;;; ---------------------------------------------------------------------------

(let ((entry (assoc '(:hei :roman) eikonal.clim.truetype:*freetype-families/faces*
                    :test #'equal)))
  (check ":HEI 注册在 FreeType 表上、指向 Noto Sans CJK SC Bold"
         (and entry
              (search "NotoSansCJK-Bold" (namestring (getf (cdr entry) :path)))
              (eql (getf (cdr entry) :index) 2))
         (format nil "~s" (cdr entry))))

;;; ---------------------------------------------------------------------------
;;; 放一条带 `##` 标题的助手回答，看标题画了几遍、后面正文有没有被挤走
;;; ---------------------------------------------------------------------------

(ensure-session)
(eikonal.chat:chat-append-message (frame-session) :assistant
                                  "## 标题不够黑
正文一行 abc 结束")
(eikonal.clim:execute-frame-command *eikonal* '(eikonal.editor.base::com-chat-refresh))
(sleep 1)

(let ((text (transcript-text)))
  (check "标题只进输出记录一遍（粗来自 Bold 字重，不再叠画四遍）"
         (= 1 (count-occurrences "标题不够黑" text))
         (format nil "出现 ~d 次" (count-occurrences "标题不够黑" text)))
  (check "正文那行也在（标题之后的面板内容没被吃掉）"
         (and text (search "正文一行" text))))

(let ((body-x (text-record-x-containing "正文一行")))
  (check "标题之后正文回到左边距（没有把后面的内容挤到右边）"
         (and body-x (< body-x 40))
         (format nil "正文记录左沿 x=~a" body-x)))

(format t "~&@@@ 通过 ~a，失败数 = ~a~%@@@ PROBE-DONE~%" *checks* *failures*)
(finish-output)
(uiop:quit 0)
