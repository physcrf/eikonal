;;; check-question-focus.lisp --- FM1.2：问题框的 :question modal binding。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-question-focus.lisp
;;;
;;; 不驱动完整卡片（离屏按键事件另测），只验 binding 合同：
;;;   * 打开后 current-binding 是 :question，port focus == event-target；
;;;   * 重复点击/确认不会 push 第二层；
;;;   * 关闭走 (to nil)，port focus 恢复到打开前；
;;;   * list cursor 在 picker 上的移动/可见性。
;;; 这是探针，不是门禁。

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t)
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  ok)

(defvar *frame* nil)
(defvar *process* nil)
(defvar *result* nil)
(defvar *error* nil)

(defun caret-role-count (frame pane)
  "CG6.3: caret is a decoration now, not a content-history record."
  (declare (ignore frame))
  (if pane
      (count :caret (eikonal.clim:pane-decorations pane)
             :key #'eikonal.clim:decoration-role :test #'eq)
      0))

(defun wait-until (predicate &key (seconds 10))
  (loop repeat (round (* seconds 100))
        until (funcall predicate)
        do (sleep 0.01))
  (funcall predicate))

(cl:in-package #:eikonal.editor.base)
(define-internal-command (com-probe-question-focus :command-table global-table) ()
  (setf cl-user::*result* nil
        cl-user::*error* nil)
  (handler-case
      (let* ((frame eikonal.clim:*application-frame*)
             (pane (eikonal.editor.chat:chat-surface-pane frame))
             (port (eikonal.clim:port frame))
             (before (eikonal.clim:port-keyboard-input-focus port))
             (rows (coerce (loop for label in '("A" "B" "C")
                                 for index from 0
                                 collect (eikonal.focus:make-list-row
                                          :label label :kind :option
                                          :source-index index))
                           'vector))
             (navigable (eikonal.focus:make-list-navigable :rows rows :wrap-p t))
             (cursor (make-instance 'eikonal.focus:list-cursor
                                    :location (eikonal.focus:make-location
                                               :navigable navigable
                                               :position 0 :revision 0)))
             (picker (eikonal.focus:make-picker-model
                      :source navigable :cursor cursor
                      :row-height 34 :viewport-height 102 :width 400)))
        (eikonal.editor.chat::question-focus-open frame cursor :pane pane)
        (let* ((focus (eikonal.editor.base::frame-question-focus frame))
               (binding (and focus (eikonal.focus:current-binding focus))))
          (setf cl-user::*result*
                (list :pane pane
                      :port-focus (eikonal.clim:port-keyboard-input-focus port)
                      :before before
                      :binding-kind (and binding (eikonal.focus:binding-kind binding))
                      :binding-cursor-ok (and binding
                                              (eq cursor (eikonal.focus:binding-cursor binding)))
                      :depth (and focus (length (eikonal.focus:frame-binding-stack focus)))
                      :picker-rows (eikonal.focus:picker-row-count picker)
                      :cursor-before (eikonal.focus:location-position
                                      (eikonal.focus:cursor-location cursor)))))
        ;; 移动两次再回到最前（wrap）；picker 仍跟得住。
        (eikonal.focus:cursor-move cursor
                                   (eikonal.focus:make-move-operation
                                    :unit :item :direction :next :count 2))
        (eikonal.focus:picker-ensure-cursor-visible picker)
        (setf (getf cl-user::*result* :cursor-after-move)
              (eikonal.focus:location-position (eikonal.focus:cursor-location cursor)))
        ;; 重复「点卡片」：只确认 binding，不 push 第二层。
        (eikonal.editor.chat::question-focus-activate frame)
        (let ((focus (eikonal.editor.base::frame-question-focus frame)))
          (setf (getf cl-user::*result* :depth-after-activate)
                (length (eikonal.focus:frame-binding-stack focus)))
          (setf (getf cl-user::*result* :port-after-activate)
                (eikonal.clim:port-keyboard-input-focus port)))
        (eikonal.editor.chat::question-focus-close frame)
        (setf (getf cl-user::*result* :focus-after-close)
              (eikonal.editor.base::frame-question-focus frame))
        (setf (getf cl-user::*result* :port-after-close)
              (eikonal.clim:port-keyboard-input-focus port))
        ;; 整条 overlay 路径：打开 → 移动 → 取消。
        (let* ((request '(:questions #((:question "Pick?"
                                        :options #((:label "A") (:label "B"))))))
               (pending (eikonal.editor.chat::%make-pending-question request nil))
               (question (aref (getf request :questions) 0))
               (state (eikonal.editor.chat::%open-question-overlay
                       frame pending question '("A" "B")))
               (focus (eikonal.editor.base::frame-question-focus frame)))
          (setf (getf cl-user::*result* :overlay-open) (and state t))
          (setf (getf cl-user::*result* :overlay-binding)
                (eq :question
                    (eikonal.focus:binding-kind
                     (eikonal.focus:current-binding focus))))
          (let ((caret-pane (focus-target-caret-pane
                             (eikonal.editor.surface:focus-target frame))))
            (setf (getf cl-user::*result* :caret-during-question)
                  (and caret-pane (caret-shown-p caret-pane)))
            (setf (getf cl-user::*result* :caret-records-during)
                  (and caret-pane (cl-user::caret-role-count frame caret-pane))))
          (let ((ui (eikonal.editor.platform:platform-ui-state
                     frame :records nil :trace 0)))
            (setf (getf cl-user::*result* :state-binding)
                  (getf (getf ui :focus) :binding))
            (setf (getf cl-user::*result* :state-stack)
                  (getf (getf ui :focus) :binding-stack))
            (setf (getf cl-user::*result* :overlay-stack)
                  (getf (getf ui :overlays) :stack)))
          (setf (getf cl-user::*result* :overlay-port)
                (eikonal.clim:port-keyboard-input-focus port))
          (eikonal.editor.chat::%question-overlay-move state 1)
          (let ((trace (eikonal.editor.platform:platform-paint-trace frame :limit 20)))
            (setf (getf cl-user::*result* :partial-paint)
                  (some (lambda (entry)
                          (and (eq :repaint-rect (getf entry :source))
                               (eq :partial (getf entry :kind))))
                        (getf trace :entries))))
          (setf (getf cl-user::*result* :overlay-index)
                (eikonal.focus:location-position
                 (eikonal.focus:cursor-location
                  (eikonal.editor.chat::question-overlay-state-cursor state))))
          (setf (getf cl-user::*result* :question-txn-during)
                (eikonal.focus:cursor-transaction-active-p
                 (eikonal.editor.chat::question-overlay-state-cursor state)))
          (eikonal.editor.chat::%question-overlay-cancel state)
          (setf (getf cl-user::*result* :question-txn-after)
                (eikonal.focus:cursor-transaction-active-p
                 (eikonal.editor.chat::question-overlay-state-cursor state)))
          (setf (getf cl-user::*result* :overlay-closed)
                (null (eikonal.editor.base::frame-question-focus frame)))
          (setf (getf cl-user::*result* :overlay-cancelled)
                (eikonal.editor.chat::pending-question-cancelled-p pending))
          (setf (getf cl-user::*result* :overlay-stack-after)
                (getf (getf (eikonal.editor.platform:platform-ui-state
                             frame :records nil :trace 0)
                            :overlays)
                      :stack))
          (let ((caret-pane (focus-target-caret-pane
                             (eikonal.editor.surface:focus-target frame))))
            (setf (getf cl-user::*result* :caret-after-question)
                  (and caret-pane (caret-shown-p caret-pane)))
            (setf (getf cl-user::*result* :caret-records-after)
                  (and caret-pane (cl-user::caret-role-count frame caret-pane))))
          (setf (getf cl-user::*result* :overlay-port-after)
                (eikonal.clim:port-keyboard-input-focus port)))
        ;; 键盘归属：用户点过输入框之后键盘焦点就在输入框上，选择框仍是模态。
        ;; 2026-12-11 报「按 Enter 一点反应都没有」——那一次 Enter 进了空输入框。
        (let* ((request '(:questions #((:question "Focus?"
                                        :options #((:label "A") (:label "B"))))))
               (pending (eikonal.editor.chat::%make-pending-question request nil))
               (question (aref (getf request :questions) 0)))
          ;; 真实路径由 COM-ANSWER-USER-QUESTIONS 先把 pending 挂到 frame 上
          ;; （QUESTIONS-ASK.LISP:794）；不挂的话转发守卫看不到问题、探针假红。
          (setf (eikonal.editor.base:frame-user-question frame) pending)
          (let* ((state (eikonal.editor.chat::%open-question-overlay
                         frame pending question '("A" "B")))
                 (input (eikonal.editor.chat::frame-chat-input frame))
                 (sheet (eikonal.clim:frame-top-level-sheet frame)))
            (flet ((send (name char)
                     (when input
                       (eikonal.clim:handle-event
                        input
                        (make-instance 'eikonal.clim:key-press-event
                                       :sheet sheet :x 0 :y 0 :modifier-state 0
                                       :key-name name :key-character char)))))
              (when input (eikonal.clim:activate-sheet-input-focus input))
              (setf (getf cl-user::*result* :input-focus-wins)
                    (and input
                         (eq input (eikonal.clim:port-keyboard-input-focus port))))
              (setf (getf cl-user::*result* :input-focus-index-before)
                    (eikonal.editor.chat::%question-overlay-current-index state))
              (send :down nil)
              (setf (getf cl-user::*result* :input-focus-index-after)
                    (eikonal.editor.chat::%question-overlay-current-index state))
              (send :return #\Return)
              (setf (getf cl-user::*result* :input-focus-closed)
                    (null (eikonal.editor.base::frame-question-focus frame)))
              (let ((answers (getf (eikonal.editor.chat::pending-question-answer pending)
                                   :answers)))
                (setf (getf cl-user::*result* :input-focus-answer)
                      (and answers (plusp (length answers))
                           (getf (aref answers 0) :selected))))))
          (setf (eikonal.editor.base::frame-user-question frame) nil)
          (cl-user::check "（前提）键盘焦点确实落在输入框上"
                          (getf cl-user::*result* :input-focus-wins))
          (cl-user::check "输入框抢到焦点后 ↓ 仍归选择框"
                          (= 1 (getf cl-user::*result* :input-focus-index-after))
                          (format nil "before=~s after=~s"
                                  (getf cl-user::*result* :input-focus-index-before)
                                  (getf cl-user::*result* :input-focus-index-after)))
          (cl-user::check "输入框抢到焦点后 Enter 仍作答（选中 B）"
                          (equalp (coerce '("B") 'vector)
                                  (getf cl-user::*result* :input-focus-answer))
                          (format nil "answer=~s"
                                  (getf cl-user::*result* :input-focus-answer)))
          (cl-user::check "从输入框作答后 binding 关闭"
                          (getf cl-user::*result* :input-focus-closed)))
        ;; 多选 overlay：推荐项预勾、空格/数字勾选、确认后答案按行序。
        (let* ((request '(:questions #((:question "Pick many?"
                                        :multi-select t
                                        :options #((:label "A")
                                                   (:label "B (recommended)")
                                                   (:label "C"))))))
               (pending (eikonal.editor.chat::%make-pending-question request nil))
               (question (aref (getf request :questions) 0))
               (state (eikonal.editor.chat::%open-question-overlay
                       frame pending question
                       '("A" "B (recommended)" "C")))
               (cursor (eikonal.editor.chat::question-overlay-state-cursor state)))
          (setf (getf cl-user::*result* :multi-open) (and state t))
          (setf (getf cl-user::*result* :multi-select-p)
                (eikonal.editor.chat::question-overlay-state-multi-select-p state))
          (setf (getf cl-user::*result* :multi-rows)
                (length (eikonal.editor.chat::question-overlay-state-rows state)))
          (setf (getf cl-user::*result* :multi-initial-marks)
                (sort (copy-list (eikonal.focus:cursor-marks cursor)) #'<))
          ;; 勾上第一项（推荐项 B 已经预勾）。
          (eikonal.editor.chat::%question-overlay-toggle-mark state)
          (setf (getf cl-user::*result* :multi-after-toggle)
                (sort (copy-list (eikonal.focus:cursor-marks cursor)) #'<))
          ;; 提交/取消已挪到页脚按钮；列表里只有选项。回车确认（多选从任意行）。
          (eikonal.editor.chat::%question-overlay-key
           state
           (make-instance 'eikonal.clim:key-press-event
                          :sheet (eikonal.clim:frame-top-level-sheet frame)
                          :x 0 :y 0 :modifier-state 0
                          :key-name :return :key-character #\Return))
          (let ((answers (getf (eikonal.editor.chat::pending-question-answer pending)
                               :answers)))
            (setf (getf cl-user::*result* :multi-answer)
                  (and answers (plusp (length answers))
                       (getf (aref answers 0) :selected))))
          (setf (getf cl-user::*result* :multi-closed)
                (null (eikonal.editor.base::frame-question-focus frame))))
        ;; 点行只移动当前项，不直接作答；回车才确认。
        (let* ((request '(:questions #((:question "Click?"
                                        :options #((:label "A") (:label "B"))))))
               (pending (eikonal.editor.chat::%make-pending-question request nil))
               (question (aref (getf request :questions) 0))
               (state (eikonal.editor.chat::%open-question-overlay
                       frame pending question '("A" "B")))
               (rect (eikonal.editor.chat::%question-overlay-row-rect
                      (eikonal.editor.chat::question-overlay-state-pane state)
                      state 1)))
          (multiple-value-bind (x1 y1 x2 y2)
              (eikonal.clim:bounding-rectangle* rect)
            (declare (ignore x2 y2))
            (setf (getf cl-user::*result* :hover-index-before)
                  (eikonal.editor.chat::%question-overlay-current-index state))
            (eikonal.editor.chat::%question-overlay-hover
             state (+ x1 20) (+ y1 5))
            (setf (getf cl-user::*result* :hover-index-after)
                  (eikonal.editor.chat::%question-overlay-current-index state))
            (setf (getf cl-user::*result* :click-consumed)
                  (eikonal.editor.chat::%question-overlay-click state (+ x1 20) (+ y1 5))))
          (setf (getf cl-user::*result* :click-index)
                (eikonal.editor.chat::%question-overlay-current-index state))
          (setf (getf cl-user::*result* :click-cursor)
                (eikonal.clim:sheet-pointer-cursor
                 (eikonal.editor.chat::question-overlay-state-pane state)))
          (setf (getf cl-user::*result* :click-answer-before-enter)
                (let ((answers (getf (eikonal.editor.chat::pending-question-answer
                                      pending)
                                     :answers)))
                  (and answers (plusp (length answers))
                       (getf (aref answers 0) :selected))))
          (setf (getf cl-user::*result* :click-open-before-enter)
                (not (null (eikonal.editor.base::frame-question-focus frame))))
          (eikonal.editor.chat::%question-overlay-key
           state
           (make-instance 'eikonal.clim:key-press-event
                          :sheet (eikonal.clim:frame-top-level-sheet frame)
                          :x 0 :y 0 :modifier-state 0
                          :key-name :return :key-character #\Return))
          (let ((answers (getf (eikonal.editor.chat::pending-question-answer pending)
                               :answers)))
            (setf (getf cl-user::*result* :click-answer)
                  (and answers (plusp (length answers))
                       (getf (aref answers 0) :selected))))
          (setf (getf cl-user::*result* :click-closed)
                (null (eikonal.editor.base::frame-question-focus frame))))
        ;; 页脚按钮：点「提交」= 回车，点「取消」= Esc（鼠标不用键盘也能作答/取消）。
        (let* ((request '(:questions #((:question "Submit button?"
                                        :options #((:label "A") (:label "B"))))))
               (pending (eikonal.editor.chat::%make-pending-question request nil))
               (question (aref (getf request :questions) 0))
               (state (eikonal.editor.chat::%open-question-overlay
                       frame pending question '("A" "B")))
               (buttons (eikonal.editor.chat::question-overlay-state-footer-buttons
                         state))
               (submit (find :submit buttons :key (lambda (b) (getf b :id)))))
          (setf (getf cl-user::*result* :submit-button-p) (and submit t))
          (setf (getf cl-user::*result* :submit-button-consumed)
                (and submit
                     (eikonal.editor.chat::%question-overlay-click
                      state
                      (round (/ (+ (getf submit :x1) (getf submit :x2)) 2))
                      (round (/ (+ (getf submit :y1) (getf submit :y2)) 2)))))
          (let ((answers (getf (eikonal.editor.chat::pending-question-answer
                               pending)
                              :answers)))
            (setf (getf cl-user::*result* :submit-button-answer)
                  (and answers (plusp (length answers))
                       (getf (aref answers 0) :selected))))
          (setf (getf cl-user::*result* :submit-button-closed)
                (null (eikonal.editor.base::frame-question-focus frame))))
        (let* ((request '(:questions #((:question "Cancel button?"
                                        :options #((:label "A") (:label "B"))))))
               (pending (eikonal.editor.chat::%make-pending-question request nil))
               (question (aref (getf request :questions) 0))
               (state (eikonal.editor.chat::%open-question-overlay
                       frame pending question '("A" "B")))
               (buttons (eikonal.editor.chat::question-overlay-state-footer-buttons
                         state))
               (cancel (find :cancel buttons :key (lambda (b) (getf b :id)))))
          (setf (getf cl-user::*result* :cancel-button-p) (and cancel t))
          (setf (getf cl-user::*result* :cancel-button-consumed)
                (and cancel
                     (eikonal.editor.chat::%question-overlay-click
                      state
                      (round (/ (+ (getf cancel :x1) (getf cancel :x2)) 2))
                      (round (/ (+ (getf cancel :y1) (getf cancel :y2)) 2)))))
          (setf (getf cl-user::*result* :cancel-button-cancelled)
                (eikonal.editor.chat::pending-question-cancelled-p pending))
          (setf (getf cl-user::*result* :cancel-button-closed)
                (null (eikonal.editor.base::frame-question-focus frame))))
        ;; 自由文本：没有选项时走 ASK-PANE，但仍是 :question binding。
        (let* ((request '(:questions #((:question "Free?"))))
               (pending (eikonal.editor.chat::%make-pending-question request nil))
               (question (aref (getf request :questions) 0))
               (state (eikonal.editor.chat::%open-question-pane
                       frame pending question 1 1))
               (focus (eikonal.editor.base::ask-pane-state-focus state))
               (binding (and focus (eikonal.focus:current-binding focus))))
          (setf (getf cl-user::*result* :free-ask-pane-p)
                (typep state 'eikonal.editor.base::ask-pane-state))
          (setf (getf cl-user::*result* :free-binding-kind)
                (and binding (eikonal.focus:binding-kind binding)))
          (setf (getf cl-user::*result* :free-port)
                (eikonal.clim:port-keyboard-input-focus port))
          (setf (getf cl-user::*result* :free-pane)
                (eikonal.editor.base::ask-pane-state-pane state))
          (eikonal.editor.base::ask-pane-finish state :cancel t)
          (setf (getf cl-user::*result* :free-closed)
                (null (eikonal.editor.base::ask-pane-state-focus state)))
          (setf (getf cl-user::*result* :free-cancelled)
                (eikonal.editor.chat::pending-question-cancelled-p pending)))
        (setf (getf cl-user::*result* :done) t))
    (error (condition)
      (setf cl-user::*error* condition))))
(cl:in-package #:cl-user)

(unwind-protect
     (progn
       (setf *process*
             (eikonal.clim.sys:make-process
              (lambda ()
                (setf *frame* (eikonal.editor.api:make-editor-frame))
                (eikonal.clim:run-frame-top-level *frame*))
              :name "question-focus probe"))
       (check "离屏 editor frame 起来"
              (and (wait-until (lambda () (and *frame*
                                               (eikonal.editor.api:editor-window *frame*))))
                   (wait-until (lambda () (eikonal.clim:frame-process *frame*)))
                   (wait-until (lambda () (eikonal.editor.chat:chat-surface-pane *frame*)))))
       (eikonal.clim:execute-frame-command
        *frame* '(eikonal.editor.base::com-probe-question-focus))
       (wait-until (lambda () (or *error* (and *result* (getf *result* :done)))))
       (if *error*
           (check "问题 binding 没报错" nil (princ-to-string *error*))
           (let ((result *result*))
             (check "打开后 current-binding 是 :question"
                    (eq :question (getf result :binding-kind)))
             (check "binding 的 cursor 是传入的 list cursor"
                    (getf result :binding-cursor-ok))
             (check "port focus == 转录像格"
                    (eq (getf result :pane) (getf result :port-focus)))
             (check "只有一层 binding"
                    (= 1 (getf result :depth)))
             (check "picker 有 3 行"
                    (= 3 (getf result :picker-rows)))
             (check "cursor 初始在第 0 行"
                    (= 0 (getf result :cursor-before)))
             (check "cursor-move 后到第 2 行（wrap 走 3 行）"
                    (= 2 (getf result :cursor-after-move)))
             (check "重复激活不 push 第二层"
                    (= 1 (getf result :depth-after-activate)))
             (check "重复激活后 port focus 仍是转录像格"
                    (eq (getf result :pane) (getf result :port-after-activate)))
             (check "关闭后 frame-question-focus 为 NIL"
                    (null (getf result :focus-after-close)))
             (check "关闭后 port focus 恢复到打开前"
                    (eq (getf result :before) (getf result :port-after-close))
                    (format nil "before=~s after=~s"
                            (getf result :before)
                            (getf result :port-after-close)))
             (check "overlay 打开后 binding 是 :question"
                    (getf result :overlay-binding))
             (check "editor state :overlays 里有 :question modal"
                    (let ((entry (find :question (getf result :overlay-stack)
                                      :key (lambda (item) (getf item :kind)))))
                      (and entry (getf entry :modal)))
                    (format nil "stack=~s" (getf result :overlay-stack)))
             (check "问题框关闭后 overlay 栈里没有 :question"
                    (null (find :question (getf result :overlay-stack-after)
                                :key (lambda (item) (getf item :kind)))))
             (check "editor state :focus :binding-stack 只有一层"
                    (= 1 (length (getf result :state-stack)))
                    (format nil "stack=~s" (getf result :state-stack)))
             (check "editor state :focus :binding 报 :question"
                    (eq :question (getf (getf result :state-binding) :kind))
                    (format nil "binding=~s" (getf result :state-binding)))
             (check "overlay 打开后 port focus == 转录像格"
                    (eq (getf result :pane) (getf result :overlay-port)))
             (check "问题框打开时 cursor 事务 active"
                    (getf result :question-txn-during))
             (check "问题框取消后 cursor 事务关闭"
                    (not (getf result :question-txn-after)))
             (check "问题框打开时隐藏底层 caret"
                    (null (getf result :caret-during-question)))
             (check "问题框打开后底层窗格没有 :caret 记录"
                    (= 0 (or (getf result :caret-records-during) 0))
                    (format nil "~s" (getf result :caret-records-during)))
             (check "问题框关闭后底层 caret 恢复"
                    (getf result :caret-after-question))
             (check "问题框关闭后底层窗格重新有 :caret 记录"
                    (plusp (or (getf result :caret-records-after) 0))
                    (format nil "~s" (getf result :caret-records-after)))
             (check "overlay ↑/↓ 走 cursor：移到第 1 行"
                    (= 1 (getf result :overlay-index)))
             (check "overlay 移动只重画行（paint-trace :repaint-rect/:partial）"
                    (getf result :partial-paint))
             (check "overlay 取消后 binding 关闭"
                    (getf result :overlay-closed))
             (check "overlay 取消后 pending 标记 cancelled"
                    (getf result :overlay-cancelled))
             (check "overlay 取消后 port focus 恢复"
                    (eq (getf result :before) (getf result :overlay-port-after)))
             (check "多选 overlay 打开"
                    (getf result :multi-open))
             (check "多选 overlay 标记 multi-select"
                    (getf result :multi-select-p))
             (check "多选行数 = 3 选项（提交/取消在页脚按钮）"
                    (= 3 (getf result :multi-rows)))
             (check "多选推荐项 B 预勾"
                    (equal '(1) (getf result :multi-initial-marks)))
             (check "多选勾上 A 后 marks = (0 1)"
                    (equal '(0 1) (getf result :multi-after-toggle)))
             (check "多选确认答案按行序 = A, B"
                    (equalp (coerce '("A" "B (recommended)") 'vector)
                            (getf result :multi-answer))
                    (format nil "answer=~s" (getf result :multi-answer)))
             (check "多选确认后 binding 关闭"
                    (getf result :multi-closed))
             (check "点卡片行被消费"
                    (getf result :click-consumed))
             (check "鼠标滑过第二行不改变高亮（悬停只换指针）"
                    (and (= 0 (getf result :hover-index-before))
                         (= 0 (getf result :hover-index-after)))
                    (format nil "before=~s after=~s"
                            (getf result :hover-index-before)
                            (getf result :hover-index-after)))
             (check "点第二行只移动高亮"
                    (= 1 (getf result :click-index)))
             (check "指针在卡片上时是手指"
                    (eq :hand (getf result :click-cursor))
                    (format nil "cursor=~s" (getf result :click-cursor)))
             (check "点第二行后、回车前仍未作答"
                    (and (null (getf result :click-answer-before-enter))
                         (getf result :click-open-before-enter)))
             (check "点第二行后回车选中 B"
                    (equalp (coerce '("B") 'vector)
                            (getf result :click-answer))
                    (format nil "answer=~s" (getf result :click-answer)))
             (check "点击选中后回车确认，binding 关闭"
                    (getf result :click-closed))
             (check "提问卡页脚有「提交」按钮"
                    (getf result :submit-button-p))
             (check "鼠标点「提交」即可作答"
                    (and (getf result :submit-button-consumed)
                         (equalp (coerce '("A") 'vector)
                                 (getf result :submit-button-answer)))
                    (format nil "answer=~s" (getf result :submit-button-answer)))
             (check "点「提交」作答后 binding 关闭"
                    (getf result :submit-button-closed))
             (check "提问卡页脚有「取消」按钮"
                    (getf result :cancel-button-p))
             (check "鼠标点「取消」即取消这一问"
                    (and (getf result :cancel-button-consumed)
                         (getf result :cancel-button-cancelled)))
             (check "点「取消」后 binding 关闭"
                    (getf result :cancel-button-closed))
             (check "自由文本走 ASK-PANE"
                    (getf result :free-ask-pane-p))
             (check "自由文本 ASK-PANE 的 binding 是 :question"
                    (eq :question (getf result :free-binding-kind))
                    (format nil "kind=~s" (getf result :free-binding-kind)))
             (check "自由文本打开时 port focus 在 ASK-PANE"
                    (eq (getf result :free-pane) (getf result :free-port)))
             (check "自由文本取消后 binding 关闭"
                    (getf result :free-closed))
             (check "自由文本取消后 pending 标记 cancelled"
                    (getf result :free-cancelled)))))
  (ignore-errors (eikonal.clim:frame-exit *frame*))
  (sleep 0.2)
  (ignore-errors (eikonal.clim.sys:destroy-process *process*)))

(format t "~&@@@ QUESTION-FOCUS：检查数 = ~d，失败数 = ~d~%" *checks* *failures*)
(if (zerop *failures*)
    (progn (format t "~&@@@ QUESTION-FOCUS-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ QUESTION-FOCUS-FAILED~%") (uiop:quit 1)))
