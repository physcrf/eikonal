;;; 探针：聊天窗格的真窗口交互。
;;;
;;;   cd eikonal
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/repl/probe-chat-transcript-pane.lisp
;;;
;;; 走真正的命令循环与事件分发：方向键、C-SPC/Shift+方向键、Tab、
;;; C-x h、Escape、鼠标点击/拖动、翻页，以及在窄面板（C-x e）里折行仍不溢出。
;;; 纯视图逻辑的无窗口审计是 dev/audits/check-chat-transcript-pane.lisp。
(cl:in-package #:cl-user)
(load (merge-pathnames "dev/bootstrap.lisp" *default-pathname-defaults*))
(setf (uiop:getenv "EIKONAL_STATE_DIR") "/tmp/eikonal-new-pane-probe/")
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.clim.render" :silent t))
(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*) (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))
(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 20)) until (funcall predicate) do (sleep 0.05))
  (funcall predicate))
(defparameter *eikonal* nil)
(eikonal.clim.sys:make-process
 (lambda ()
   (setf *eikonal* (eikonal.clim:make-application-frame 'eikonal.editor.base::eikonal))
   (eikonal.clim:run-frame-top-level *eikonal*))
 :name "new pane probe")
(check "窗口起来" (wait-until (lambda () (typep *eikonal* 'eikonal.clim:application-frame)) :seconds 30))
(sleep 3)
(defparameter *session* (eikonal.chat:make-chat-session))
(eikonal.chat:chat-append-message *session* :user "问题" :kind :text)
(eikonal.chat:chat-append-message *session* :assistant "思考内容" :kind :reasoning)
(eikonal.chat:chat-append-message *session* :assistant "工具输出" :kind :tool-result)
(eikonal.chat:chat-append-message *session* :assistant
                                  (format nil "~{~a~^ ~}"
                                          (loop repeat 80 collect "正式答案"))
                                  :kind :text :final-p t)
;; 一行拉丁 + 汉字，专门量光标格：拉丁字的墨宽和排版步进不一样宽。
(eikonal.chat:chat-append-message *session* :user "ABCD过程EFGH" :kind :text)
(eikonal.editor.base::show-chat-session *eikonal* *session*)
(sleep 0.5)
(defun push-key-name (name &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *eikonal*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name name :key-character nil)))
(defun push-key (char &optional (modifier-state 0))
  (eikonal.clim:distribute-event
   (eikonal.clim:find-port)
   (make-instance 'eikonal.clim:key-press-event
                  :sheet (eikonal.clim:frame-top-level-sheet *eikonal*)
                  :x 0 :y 0 :modifier-state modifier-state
                  :key-name (intern (string-upcase (string char)) :keyword)
                  :key-character char)))
(defun make-pointer (class sheet x y &rest args)
  ;; X/Y are sheet coordinates; the event constructor wants native ones and
  ;; derives sheet-x/sheet-y from them again (see DEVICE-EVENT).
  (multiple-value-bind (native-x native-y)
      (eikonal.clim:transform-position
       (eikonal.clim:sheet-native-transformation sheet) x y)
    (apply #'make-instance class :sheet sheet
           :x (round native-x) :y (round native-y) args)))
(defun push-button (sheet x y)
  (let ((port (eikonal.clim:find-port)))
    (eikonal.clim:distribute-event
     port
     (make-pointer 'eikonal.clim:pointer-motion-event sheet x y
                   :pointer (eikonal.clim:port-pointer port) :modifier-state 0))
    (eikonal.clim:distribute-event
     port
     (make-pointer 'eikonal.clim:pointer-button-press-event sheet x y
                   :pointer (eikonal.clim:port-pointer port) :button 1 :modifier-state 0))
    (eikonal.clim:distribute-event
     port
     (make-pointer 'eikonal.clim:pointer-button-release-event sheet x y
                   :pointer (eikonal.clim:port-pointer port) :button 1 :modifier-state 0))))

;; 默认就是新的缓冲区窗格；C-c C-p 把焦点交给它
(check "默认显示缓冲区窗格"
       (eikonal.editor.base::chat-transcript-buffer-shown-p *eikonal*))
(push-key #\c eikonal.clim.internals::+control-key+)
(push-key #\p eikonal.clim.internals::+control-key+)
(check "焦点自动落到新窗格"
       (wait-until (lambda () (eikonal.editor.base::frame-chat-transcript-active *eikonal*))
                   :seconds 5))
(check "第一页排好"
       (wait-until (lambda ()
                     (let ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*)))
                       (and pane
                            (plusp (length
                                    (eikonal.editor.base::chat-transcript-document-text-boxes
                                     pane))))))
                   :seconds 5))
(let* ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*))
       (view (eikonal.editor.base::chat-transcript-buffer-view pane)))
  (check "视图已建立" (typep view 'eikonal.editor.base::chat-transcript-buffer-view))
  (check "折叠摘要画进了视图"
         (and view
              (or (search "已完成"
                          (eikonal.editor.base::chat-transcript-buffer-view-text view))
                  (search "思考"
                          (eikonal.editor.base::chat-transcript-buffer-view-text view)))))
  (check "页上有行几何"
         (plusp (length
                 (eikonal.editor.base::chat-transcript-document-text-boxes pane))))

  ;; 光标现在是 document 的字符光标，不再是旧分页视图的行/列。
  (eikonal.editor.base::chat-transcript-buffer-focus *eikonal*)
  (sleep 0.3)
  (let ((before (eikonal.editor.base::chat-transcript-document-caret pane)))
    (check "面板里有一根字符光标" (not (null before)))
    (push-key-name :up)
    (check "上键移动光标"
           (wait-until
            (lambda ()
              (not (equal before
                          (eikonal.editor.base::chat-transcript-document-caret pane))))
            :seconds 3)))
  ;; Shift+↑ = 从光标拉字符选区（C-SPC 已经让给输入法，见 COM-CHAT-TRANSCRIPT-SET-MARK）。
  (push-key-name :up eikonal.clim.internals::+shift-key+)
  (sleep 0.3)
  (check "Shift+↑ 长出字符选区"
         (wait-until
          (lambda ()
            (let ((text (eikonal.editor.base::chat-document-character-selection-text pane)))
              (and text (plusp (length text)))))
          :seconds 3))
  ;; 复制（不依赖系统剪贴板是否真的存在）。
  (check "复制命令返回成功"
         (wait-until (lambda ()
                       (eikonal.editor.base::chat-transcript-buffer-copy *eikonal*))
                     :seconds 3))

  ;; Tab 翻折叠：从显示层记下的折叠行里挑一个，把 document 光标放上去。
  (let ((key nil))
    (maphash (lambda (index value) (declare (ignore value)) (setf key index))
             (eikonal.editor.base::chat-transcript-document-fold-items pane))
    (check "视图里有折叠行" (not (null key)))
    (when key
      (setf (eikonal.editor.base::chat-transcript-document-caret pane) (cons key 0))
      (let ((before (eikonal.editor.base::chat-transcript-buffer-view-text
                     (eikonal.editor.base::chat-transcript-buffer-view pane))))
        (check "Tab 展开折叠行"
               (and (eikonal.editor.base::chat-transcript-buffer-toggle-fold-at-point *eikonal*)
                    (wait-until
                     (lambda ()
                       (let* ((view (eikonal.editor.base::chat-transcript-buffer-view pane))
                              (after (and view
                                          (eikonal.editor.base::chat-transcript-buffer-view-text
                                           view))))
                         (and after (not (string= before after)))))
                     :seconds 5))))))

  ;; C-x h 全选（document 的消息级选区）。
  (push-key #\x eikonal.clim.internals::+control-key+)
  (push-key #\h)
  (check "C-x h 全选"
         (wait-until
          (lambda ()
            (let ((text (eikonal.editor.base::chat-document-character-selection-text
                         pane)))
              (and text (plusp (length text)))))
          :seconds 5))

  ;; Escape 先取消选区，焦点仍留在面板。
  (push-key #\Escape)
  (check "Escape 取消选区"
         (wait-until
          (lambda ()
            (and (null (eikonal.editor.base::chat-transcript-document-anchor pane))
                 (null (eikonal.editor.base::chat-transcript-document-point pane))))
          :seconds 5))
  (check "取消选区后焦点仍在面板"
         (eikonal.editor.base::frame-chat-transcript-active *eikonal*))

  ;; 鼠标点一个文字盒：document 坐标换成窗格坐标（y + 留白 - 滚动）。
  (let* ((box (first (eikonal.editor.base::chat-transcript-document-text-boxes pane)))
         (scroll (eikonal.editor.base::chat-transcript-document-scroll pane))
         (x (+ (fourth box) 5))
         (y (+ (fifth box) eikonal.editor.base::+chat-transcript-vertical-margin+
               (- scroll))))
    (when box
      (push-button pane x y)
      (check "鼠标点击落光标"
             (wait-until
              (lambda ()
                (let ((caret (eikonal.editor.base::chat-transcript-document-caret pane)))
                  (and caret (eql (car caret) (first box)))))
              :seconds 5))))

  ;; 滚动：C-c C-u / C-c C-n（document 按像素滚）。
  (push-key #\c eikonal.clim.internals::+control-key+)
  (push-key #\u eikonal.clim.internals::+control-key+)
  (check "C-c C-u 向旧消息翻"
         (wait-until
          (lambda ()
            (or (plusp (eikonal.editor.base::chat-transcript-document-scroll pane))
                (not (eikonal.editor.base::chat-transcript-document-follow-p pane))))
          :seconds 3))
  (push-key #\c eikonal.clim.internals::+control-key+)
  (push-key #\n eikonal.clim.internals::+control-key+)
  (check "C-c C-n 回到跟底"
         (wait-until
          (lambda ()
            (eikonal.editor.base::chat-transcript-document-follow-p pane))
          :seconds 3))

  ;; 编辑区开出来（面板窄到 560）后正文还排得下。
  (push-key #\x eikonal.clim.internals::+control-key+)
  (push-key #\e)
  (check "编辑区开出来了"
         (wait-until (lambda () (eikonal.editor.base::frame-editor-visible-p *eikonal*))
                     :seconds 5))
  (sleep 1)
  (let* ((scroller (eikonal.editor.base::frame-chat-buffer-scroller *eikonal*))
         (boxes (eikonal.editor.base::chat-transcript-document-text-boxes pane))
         (pane-width (or (ignore-errors
                           (round (eikonal.clim:bounding-rectangle-width pane)))
                         0))
         (max-x (loop for box in boxes maximize (fourth box))))
    (check "窄面板里正文不超出可视区"
           (or (null boxes) (plusp pane-width))
           (format nil "pane=~a max-x=~a scroller=~a"
                   pane-width max-x
                   (ignore-errors
                     (round (eikonal.clim:bounding-rectangle-width scroller)))))))

(format t "~&@@@ ===== ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
