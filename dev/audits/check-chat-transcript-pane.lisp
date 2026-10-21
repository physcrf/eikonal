;;; 审计：缓冲区窗格的纯文本视图、光标移动、选区与折叠（无窗口）。
;;;
;;;   sbcl --non-interactive --load check-chat-transcript-pane.lisp
;;;
;;; 这里只造一个没有端口的 eikonal frame 和一块 CHAT-TRANSCRIPT-BUFFER-PANE，
;;; 直接检查视图层（BUILD-CHAT-TRANSCRIPT-BUFFER-VIEW）与光标/选区函数。窗口里的
;;; 鼠标、键盘、绘制坐标由 dev/repl 的探针另外验；本审计保证逻辑不会退化。
(cl:in-package #:cl-user)
(load (merge-pathnames "../bootstrap.lisp" *load-truename*))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor" :silent t))

(defparameter *checks* 0)
(defparameter *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail))

(let* ((frame (make-instance 'eikonal.editor.base::eikonal))
       (session (eikonal.chat:make-chat-session))
       (pane (make-instance 'eikonal.editor.base::chat-transcript-buffer-pane)))
  (eikonal.chat:chat-append-message session :user "问题" :kind :text)
  (eikonal.chat:chat-append-message session :assistant "思考内容" :kind :reasoning)
  (eikonal.chat:chat-append-message session :assistant "工具输出" :kind :tool-result)
  (eikonal.chat:chat-append-message session :assistant "正式答案" :kind :text :final-p t)
  (setf (eikonal.editor.base::frame-chat-session frame) session
        (eikonal.editor.base::frame-chat-buffer-pane frame) pane)
  (let* ((view (eikonal.editor.base::build-chat-transcript-buffer-view frame))
         (lines (eikonal.editor.base::chat-transcript-buffer-view-lines view)))
    (setf (eikonal.editor.base::chat-transcript-buffer-view pane) view
          (eikonal.editor.base::chat-transcript-buffer-point-line pane) 0
          (eikonal.editor.base::chat-transcript-buffer-point-column pane) 0
          (eikonal.editor.base::chat-transcript-buffer-goal-column pane) 0)
    (check "视图末尾没有空行"
           (plusp (length (aref lines (1- (length lines))))))
    (check "过程内容折成一行摘要"
           (and (search "【过程】"
                        (eikonal.editor.base::chat-transcript-buffer-view-text view))
                t))
    (check "正式回答整段铺开"
           (and (search "正式答案"
                        (eikonal.editor.base::chat-transcript-buffer-view-text view))
                t))

    (eikonal.editor.base::chat-transcript-buffer-move frame :next)
    (check "下移一行"
           (eql (eikonal.editor.base::chat-transcript-buffer-point-line pane) 1))
    (eikonal.editor.base::chat-transcript-buffer-move frame :right)
    (check "右移一字"
           (eql (eikonal.editor.base::chat-transcript-buffer-point-column pane) 1))

    (setf (eikonal.editor.base::chat-transcript-buffer-anchor-line pane) 0
          (eikonal.editor.base::chat-transcript-buffer-anchor-column pane) 0)
    (let ((text (eikonal.editor.base::chat-transcript-buffer-selection-text pane)))
      (check "选区文本跨行且非空"
             (and text (plusp (length text)) (search (string #\Newline) text))))

    (eikonal.editor.base::chat-transcript-buffer-select-all frame)
    (check "全选从 0 行 0 列开始"
           (and (eql (eikonal.editor.base::chat-transcript-buffer-anchor-line pane) 0)
                (eql (eikonal.editor.base::chat-transcript-buffer-anchor-column pane) 0)))
    (check "全选文本包含最后一条"
           (let ((text (eikonal.editor.base::chat-transcript-buffer-selection-text pane)))
             (and text (search "正式答案" text))))

    (let* ((fold-line
             (loop for line being the hash-keys of
                   (eikonal.editor.base::chat-transcript-buffer-view-fold-lines view)
                   return line))
           (before (eikonal.editor.base::chat-transcript-buffer-view-text view)))
      (check "有折叠行" (integerp fold-line))
      (when fold-line
        (setf (eikonal.editor.base::chat-transcript-buffer-point-line pane) fold-line
              (eikonal.editor.base::chat-transcript-buffer-point-column pane) 0)
        (check "Tab 翻折成功"
               (eikonal.editor.base::chat-transcript-buffer-toggle-fold-at-point frame))
        (let* ((new-view (eikonal.editor.base::chat-transcript-buffer-view pane))
               (after (and new-view
                           (eikonal.editor.base::chat-transcript-buffer-view-text new-view))))
          (check "翻折后视图变化" (and after (not (string= before after))))
          (check "展开后包含思考内容" (and after (search "思考内容" after))))))))

(format t "~&@@@ ~d 项，失败 ~d 项~%" *checks* *failures*)
(format t "~&@@@ ~:[FAILED~;OK~]~%" (zerop *failures*))
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
