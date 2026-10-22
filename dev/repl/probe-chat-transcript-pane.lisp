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
                                    (eikonal.editor.base::chat-transcript-buffer-page-entry-boxes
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
  (check "光标是整数行" (integerp (eikonal.editor.base::chat-transcript-buffer-point-line pane)))
  (check "页上有行几何"
         (plusp (length (eikonal.editor.base::chat-transcript-buffer-page-entry-boxes pane))))
  (let* ((line (eikonal.editor.base::chat-transcript-buffer-point-line pane))
         (box (find-if (lambda (box) (= (first box) line))
                       (eikonal.editor.base::chat-transcript-buffer-page-entry-boxes pane))))
    (check "光标行在页上有方块" (not (null box))))
  ;; 光标方块的左沿必须与真实字符的排版落点一致（拉丁字的 STREAM-CHARACTER-WIDTH
  ;; 是墨宽，不是步进；逐字累加会越走越偏）。
  (let* ((lines (eikonal.editor.base::chat-transcript-buffer-view-lines view))
         (runs (eikonal.editor.base::chat-transcript-buffer-view-line-runs view))
         (boxes (eikonal.editor.base::chat-transcript-buffer-page-entry-boxes pane))
         (line (or (loop for i from 0 below (length lines)
                         when (search "ABCD过程EFGH" (aref lines i)) return i)
                   (error "探针消息不在视图里")))
         (text (aref lines line))
         (line-runs (aref runs line))
         (box (find-if (lambda (box) (= (first box) line)) boxes))
         (saved-line (eikonal.editor.base::chat-transcript-buffer-point-line pane))
         (saved-column (eikonal.editor.base::chat-transcript-buffer-point-column pane))
         (max-diff 0))
    (setf (eikonal.editor.base::chat-transcript-buffer-point-line pane) line)
    (loop for column from 0 to (length text)
          do (setf (eikonal.editor.base::chat-transcript-buffer-point-column pane) column)
             (let* ((geometry
                      (eikonal.editor.base::chat-transcript-buffer-caret-geometry
                       pane view boxes 0))
                    (expected
                      (+ (third box)
                         (eikonal.clim:with-text-style
                             (pane (or (eikonal.editor.base::chat-transcript-run-style-at
                                        line-runs column)
                                       (eikonal.clim:medium-text-style pane)))
                           (eikonal.clim:stream-string-width
                            pane (subseq text 0 column))))))
               (when geometry
                 (setf max-diff (max max-diff (abs (- (first geometry) expected)))))))
    (setf (eikonal.editor.base::chat-transcript-buffer-point-line pane) saved-line
          (eikonal.editor.base::chat-transcript-buffer-point-column pane) saved-column)
    (check "光标左沿与字符落点一致" (<= max-diff 1)
           (format nil "最大偏差 ~d px" max-diff))))

;; 上移
(let* ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*))
       (line (eikonal.editor.base::chat-transcript-buffer-point-line pane)))
  (push-key-name :up)
  (check "上键移动光标"
         (wait-until (lambda () (< (eikonal.editor.base::chat-transcript-buffer-point-line pane) line))
                     :seconds 3)))

;; C-SPC + 上移 = 选区
(let ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*)))
  (push-key #\Space eikonal.clim.internals::+control-key+)
  (sleep 0.2)
  (push-key-name :up)
  (sleep 0.3)
  (check "C-SPC 后上移长出选区"
         (let ((text (eikonal.editor.base::chat-transcript-buffer-selection-text pane)))
           (and text (plusp (length text)))))
  (check "选区跨行"
         (and (eikonal.editor.base::chat-transcript-buffer-anchor-line pane)
              (/= (eikonal.editor.base::chat-transcript-buffer-anchor-line pane)
                  (eikonal.editor.base::chat-transcript-buffer-point-line pane)))))

;; 复制（不依赖系统剪贴板是否真的存在）
(let ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*)))
  (check "复制命令返回成功"
         (eikonal.editor.base::chat-transcript-buffer-copy *eikonal*)))

;; Tab 翻折叠：把光标放到折叠行再按 Tab
(let* ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*)))
  (let* ((view (eikonal.editor.base::chat-transcript-buffer-view pane))
         (fold-line (loop for line being the hash-keys of
                          (eikonal.editor.base::chat-transcript-buffer-view-fold-lines view)
                          return line)))
    (check "视图里有折叠行" (integerp fold-line))
    (when fold-line
      (setf (eikonal.editor.base::chat-transcript-buffer-point-line pane) fold-line
            (eikonal.editor.base::chat-transcript-buffer-point-column pane) 0
            (eikonal.editor.base::chat-transcript-buffer-goal-column pane) 0)
      (sleep 0.2)
      (let ((before (eikonal.editor.base::chat-transcript-buffer-view-text
                     (eikonal.editor.base::chat-transcript-buffer-view pane))))
        (push-key #\Tab)
        (check "Tab 展开折叠行"
               (wait-until
                (lambda ()
                  (let* ((after-view (eikonal.editor.base::chat-transcript-buffer-view pane))
                         (after (and after-view
                                     (eikonal.editor.base::chat-transcript-buffer-view-text after-view))))
                    (and after (not (string= before after)))))
                :seconds 5))))))

;; C-x h 全选
(push-key #\x eikonal.clim.internals::+control-key+)
(push-key #\h)
(let ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*)))
  (check "C-x h 全选"
         (wait-until
          (lambda ()
            (and (eql (eikonal.editor.base::chat-transcript-buffer-anchor-line pane) 0)
                 (eql (eikonal.editor.base::chat-transcript-buffer-anchor-column pane) 0)
                 (let ((text (eikonal.editor.base::chat-transcript-buffer-selection-text pane)))
                   (and text (plusp (length text))))))
          :seconds 5)))

;; C-SPC 再按一次取消全选
(push-key #\Space eikonal.clim.internals::+control-key+)
(check "再按 C-SPC 取消选区"
       (wait-until
        (lambda ()
          (null (eikonal.editor.base::chat-transcript-buffer-anchor-line
                 (eikonal.editor.base::frame-chat-buffer-pane *eikonal*))))
        :seconds 5))

;; Shift+↑ 拉选区（不需要先按 C-SPC）
(let ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*)))
  (let ((line (eikonal.editor.base::chat-transcript-buffer-point-line pane)))
    (push-key-name :up eikonal.clim.internals::+shift-key+)
    (check "Shift+↑ 拉出选区"
           (wait-until
            (lambda ()
              (and (< (eikonal.editor.base::chat-transcript-buffer-point-line pane) line)
                   (eikonal.editor.base::chat-transcript-buffer-anchor-line pane)))
            :seconds 3))))

;; Escape 先取消选区，焦点仍留在面板
(push-key #\Escape)
(check "Escape 取消选区"
       (wait-until
        (lambda ()
          (null (eikonal.editor.base::chat-transcript-buffer-anchor-line
                 (eikonal.editor.base::frame-chat-buffer-pane *eikonal*))))
        :seconds 5))
(check "取消选区后焦点仍在面板"
       (eikonal.editor.base::frame-chat-transcript-active *eikonal*))

;; 鼠标点一行：光标落到那一行（右对齐的用户气泡也点得到，但坐标要按它的 x1 量）
(let* ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*))
       (box (find-if (lambda (candidate)
                       (< (third candidate) 1000))
                     (eikonal.editor.base::chat-transcript-buffer-page-entry-boxes pane)))
       (line (first box))
       (x (+ (third box) 20))
       (y (round (+ (fifth box) (sixth box)) 2)))
  (push-button pane x y)
  (check "鼠标点击落光标"
         (wait-until (lambda ()
                       (eql (eikonal.editor.base::chat-transcript-buffer-point-line pane) line))
                     :seconds 5)))

;; 拖动选区：按下、移动、松开
(let* ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*))
       (boxes (eikonal.editor.base::chat-transcript-buffer-page-entry-boxes pane))
       (left-boxes (remove-if (lambda (box) (>= (third box) 1000)) boxes))
       (a (first left-boxes))
       (b (third left-boxes))
       (x1 (+ (third a) 8))
       (y1 (round (+ (fifth a) (sixth a)) 2))
       (x2 (+ (third b) 8))
       (y2 (round (+ (fifth b) (sixth b)) 2))
       (port (eikonal.clim:find-port)))
  (eikonal.editor.base::chat-transcript-buffer-focus *eikonal*
                                                    :line (first a) :column 0)
  (eikonal.clim:distribute-event
   port (make-pointer
         'eikonal.clim:pointer-button-press-event pane x1 y1
         :pointer (eikonal.clim:port-pointer port) :button 1 :modifier-state 0))
  (eikonal.clim:distribute-event
   port (make-pointer
         'eikonal.clim:pointer-motion-event pane x2 y2
         :pointer (eikonal.clim:port-pointer port) :modifier-state 0))
  (eikonal.clim:distribute-event
   port (make-pointer
         'eikonal.clim:pointer-button-release-event pane x2 y2
         :pointer (eikonal.clim:port-pointer port) :button 1 :modifier-state 0))
  (sleep 0.5)
  (check "拖动选中多行"
         (let ((text (eikonal.editor.base::chat-transcript-buffer-selection-text pane)))
           (and text (search (format nil "~%") text)))))

;; 滚动：C-c C-u / C-c C-n
(let ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*)))
  (push-key #\c eikonal.clim.internals::+control-key+)
  (push-key #\u eikonal.clim.internals::+control-key+)
  (check "C-c C-u 向旧消息翻页"
         (wait-until (lambda ()
                       (plusp (eikonal.editor.base::chat-transcript-buffer-scroll pane)))
                     :seconds 3))
  (push-key #\c eikonal.clim.internals::+control-key+)
  (push-key #\n eikonal.clim.internals::+control-key+)
  (check "C-c C-n 向新消息翻页"
         (wait-until (lambda ()
                       (zerop (eikonal.editor.base::chat-transcript-buffer-scroll pane)))
                     :seconds 3)))

;; 编辑区开出来（面板窄到 560）后新窗格还画得下吗
(push-key #\x eikonal.clim.internals::+control-key+)
(push-key #\e)
(check "编辑区开出来了"
       (wait-until (lambda () (eikonal.editor.base::frame-editor-visible-p *eikonal*)) :seconds 5))
(sleep 1)
(let* ((pane (eikonal.editor.base::frame-chat-buffer-pane *eikonal*))
       (scroller (eikonal.editor.base::frame-chat-buffer-scroller *eikonal*))
       (boxes (eikonal.editor.base::chat-transcript-buffer-page-entry-boxes pane))
       (max-x (loop for box in boxes maximize (fourth box))))
  (check "窄面板里正文不超出可视区"
         (<= (or max-x 0)
             (or (ignore-errors (eikonal.clim:bounding-rectangle-width scroller)) 0))))

(format t "~&@@@ ===== ~d 项，失败 ~d =====~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
