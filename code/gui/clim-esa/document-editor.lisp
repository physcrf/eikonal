;;; 可编辑的 document 窗口：按节点布局、放光标、直接改文本。
;;;
;;; 这是 document 节点布局的第一个编辑 surface：窗口里的源可以是缓冲区（缓冲区
;;; 实现 document 协议，编辑会写回 Cluffer）或 simple-document。文本 run 是节点，
;;; 一次按键替换整个 run 节点（document 的写路径只接受节点边界），光标仍是 run
;;; 内偏移。行内对象暂时是原子；块按一个框处理。
;;;
;;; 窗口自己跑一个 frame/命令循环，键位在 DOCUMENT-EDITOR 命令表里；行内对象
;;; 的编辑仍回到主编辑区/公式结构编辑器。
(cl:in-package #:eikonal.editor.base)

(defparameter +document-editor-inset+ 12
  "Editable document window's left/top margin in pixels.")

;;; ---------------------------------------------------------------------------
;;; Pane
;;; ---------------------------------------------------------------------------

(defclass document-editor-pane (eikonal.clim:application-pane)
  ((scroll :initform 0 :accessor document-editor-pane-scroll)
   (layout :initform nil :accessor document-editor-pane-layout)
   (caret-node :initform 0 :accessor document-editor-pane-caret-node)
   (caret-offset :initform 0 :accessor document-editor-pane-caret-offset)
   (content-height :initform 0 :accessor document-editor-pane-content-height))
  (:default-initargs
   :display-time t
   :background eikonal.clim:+white+
   :width 900
   :height 700))

(defun document-editor-current-source (frame)
  (document-editor-source frame))

(defun document-editor-pane (frame)
  (document-editor-editor-pane frame))

(defun document-editor-wrap-width (pane)
  (let ((width (ignore-errors
                 (round (eikonal.clim:bounding-rectangle-width pane)))))
    (and width
         (> width (* 2 +document-editor-inset+))
         (- width (* 2 +document-editor-inset+)))))

(defun document-editor-display (frame pane)
  "Draw the source by node layout and put the caret at its measured position."
  (let* ((source (document-editor-current-source frame))
         (scroll (document-editor-pane-scroll pane))
         (wrap-width (document-editor-wrap-width pane)))
    (when source
      (let ((layout (layout-document
                     source pane
                     :x +document-editor-inset+
                     :y (- +document-editor-inset+ scroll)
                     :width wrap-width)))
        (setf (document-editor-pane-layout pane) layout)
        (multiple-value-bind (width height)
            (draw-document source pane
                           :x +document-editor-inset+
                           :y (- +document-editor-inset+ scroll)
                           :width wrap-width)
          (declare (ignore width))
          (setf (document-editor-pane-content-height pane) height)))
      (document-editor-draw-caret frame pane))))

(defun document-editor-caret-clamped (pane)
  "The pane's caret as (values node offset), clamped to the current source."
  (let* ((frame (eikonal.clim:pane-frame pane))
         (source (document-editor-current-source frame))
         (count (if source (eikonal.document:document-node-count source) 0))
         (index (min (max 0 (document-editor-pane-caret-node pane))
                     (max 0 (1- count))))
         (node (and source (plusp count)
                    (eikonal.document:document-node-at source index)))
         (offset (document-editor-pane-caret-offset pane)))
    (if (and node (eq (eikonal.document:node-kind node) :text))
        (values index (min (max 0 offset)
                           (length (eikonal.document:node-text node))))
        (values index 0))))

(defun document-editor-draw-caret (frame pane)
  "Draw a thin caret box at the current (clamped) position."
  (let ((layout (document-editor-pane-layout pane)))
    (when layout
      (multiple-value-bind (index offset) (document-editor-caret-clamped pane)
        (multiple-value-bind (x y ascent descent)
            (document-layout-position-pixels layout index offset pane)
          (when (and x y)
            (eikonal.clim:draw-rectangle*
             pane x y (+ x 2) (+ y ascent descent)
             :filled t
             :ink (or (ignore-errors
                        (theme-face-ink :cursor :foreground nil))
                      eikonal.clim:+black+))))))))

(defun document-editor-set-caret (pane index offset)
  (setf (document-editor-pane-caret-node pane) index
        (document-editor-pane-caret-offset pane) offset))

(defun document-editor-refresh (frame)
  (let ((pane (document-editor-pane frame)))
    (when pane
      (eikonal.clim:redisplay-frame-pane frame pane :force-p t))))

;;; ---------------------------------------------------------------------------
;;; Editing primitives (buffer or simple-document)
;;; ---------------------------------------------------------------------------

(defun %document-editor-position (index offset)
  (eikonal.document:make-document-position index offset))

(defun %document-editor-range (start-index end-index)
  (eikonal.document:make-document-range
   (%document-editor-position start-index 0)
   (%document-editor-position end-index 0)))

(defun %document-editor-replace-node-text (source index text)
  "Replace the text-run node at INDEX with TEXT (empty TEXT deletes the node)."
  (eikonal.document:document-replace
   source
   (%document-editor-range index (1+ index))
   (if (zerop (length text))
       '()
       (list (eikonal.document:make-text-run text)))))

(defun document-editor-insert-character (source index offset character)
  "Insert CHARACTER at (INDEX, OFFSET); answer the new (values index offset).

The edit runs as one document transaction, so a buffer source gets a node-level
undo step (not only Cluffer's primitive edits).  At a line-break/object boundary
the character joins the previous text run when there is one; otherwise a new
text-run node is inserted.
"
  (eikonal.document:with-document-edit (source)
    (let* ((nodes (eikonal.document:document-nodes source))
           (node (nth index nodes))
           (previous (and (plusp index) (nth (1- index) nodes))))
      (cond
        ((and node (eq (eikonal.document:node-kind node) :text))
         (let* ((text (eikonal.document:node-text node))
                (offset (min (max 0 offset) (length text)))
                (new (concatenate 'string
                                  (subseq text 0 offset)
                                  (string character)
                                  (subseq text offset))))
           (%document-editor-replace-node-text source index new)
           (values index (1+ offset))))
        ((and previous (eq (eikonal.document:node-kind previous) :text))
         (let* ((text (eikonal.document:node-text previous))
                (new (concatenate 'string text (string character))))
           (%document-editor-replace-node-text source (1- index) new)
           (values (1- index) (1+ (length text)))))
        (t
         (eikonal.document:document-insert
          source (%document-editor-position index 0)
          (list (eikonal.document:make-text-run (string character))))
         (values index 1))))))

(defun document-editor-backspace (source index offset)
  "Delete the character before (INDEX, OFFSET); answer the new position."
  (eikonal.document:with-document-edit (source)
    (let* ((nodes (eikonal.document:document-nodes source))
           (node (nth index nodes)))
    (cond
      ((and node (eq (eikonal.document:node-kind node) :text) (plusp offset))
       (let* ((text (eikonal.document:node-text node))
              (offset (min offset (length text)))
              (new (concatenate 'string
                                (subseq text 0 (1- offset))
                                (subseq text offset))))
         (%document-editor-replace-node-text source index new)
         (values index (1- offset))))
      ((and (plusp index) (zerop offset))
       (let* ((previous-index (1- index))
              (previous (nth previous-index nodes)))
         (if (and previous
                  (eq (eikonal.document:node-kind previous) :text))
             (let* ((previous-text (eikonal.document:node-text previous))
                    (current-text (if (and node
                                          (eq (eikonal.document:node-kind node)
                                              :text))
                                      (eikonal.document:node-text node)
                                      ""))
                    (previous-length (length previous-text))
                    (merged (concatenate
                             'string
                             (subseq previous-text 0 (max 0 (1- previous-length)))
                             current-text)))
               (eikonal.document:document-replace
                source (%document-editor-range previous-index (1+ index))
                (if (zerop (length merged))
                    '()
                    (list (eikonal.document:make-text-run merged))))
               (values previous-index (max 0 (1- previous-length))))
             (let ((before (and (plusp previous-index)
                                (nth (1- previous-index) nodes))))
               (eikonal.document:document-replace
                source (%document-editor-range previous-index index) '())
               ;; 删掉行首的 line-break 会合并两行；光标落在上一行文本末尾。
               (if (and (eq (eikonal.document:node-kind previous) :line-break)
                        before
                        (eq (eikonal.document:node-kind before) :text))
                   (values (1- previous-index)
                           (length (eikonal.document:node-text before)))
                   (values previous-index 0))))))
      (t (values index offset))))))

(defun document-editor-delete (source index offset)
  "Delete the character after (INDEX, OFFSET); answer the new position."
  (eikonal.document:with-document-edit (source)
    (let* ((nodes (eikonal.document:document-nodes source))
           (node (nth index nodes)))
    (cond
      ((and node (eq (eikonal.document:node-kind node) :text)
            (< offset (length (eikonal.document:node-text node))))
       (let* ((text (eikonal.document:node-text node))
              (offset (max 0 offset))
              (new (concatenate 'string
                                (subseq text 0 offset)
                                (subseq text (1+ offset)))))
         (%document-editor-replace-node-text source index new)
         (values index offset)))
      ((< (1+ index) (length nodes))
       (let* ((next-index (1+ index))
              (next (nth next-index nodes)))
         (if (and next (eq (eikonal.document:node-kind next) :text))
             (let* ((current-text (if (and node
                                          (eq (eikonal.document:node-kind node)
                                              :text))
                                      (eikonal.document:node-text node)
                                      ""))
                    (merged (concatenate 'string current-text
                                         (eikonal.document:node-text next))))
               (eikonal.document:document-replace
                source (%document-editor-range index (1+ next-index))
                (if (zerop (length merged))
                    '()
                    (list (eikonal.document:make-text-run merged))))
               (values index offset))
             (progn
               (eikonal.document:document-replace
                source (%document-editor-range next-index (1+ next-index)) '())
               (values index offset)))))
      (t (values index offset))))))

(defun document-editor-move-left (source index offset)
  (let* ((nodes (eikonal.document:document-nodes source))
         (node (nth index nodes)))
    (cond
      ((and node (eq (eikonal.document:node-kind node) :text) (plusp offset))
       (values index (1- offset)))
      ((plusp index)
       (let ((previous (nth (1- index) nodes)))
         (values (1- index)
                 (if (and previous
                          (eq (eikonal.document:node-kind previous) :text))
                     (length (eikonal.document:node-text previous))
                     0))))
      (t (values index offset)))))

(defun document-editor-move-right (source index offset)
  (let* ((nodes (eikonal.document:document-nodes source))
         (node (nth index nodes)))
    (cond
      ((and node (eq (eikonal.document:node-kind node) :text)
            (< offset (length (eikonal.document:node-text node))))
       (values index (1+ offset)))
      ((< (1+ index) (length nodes))
       (values (1+ index) 0))
      (t (values index offset)))))

;;; ---------------------------------------------------------------------------
;;; Frame
;;; ---------------------------------------------------------------------------

(eikonal.clim:define-application-frame document-editor
    (eikonal.clim:standard-application-frame)
  ((source :initarg :source :initform nil :accessor document-editor-source)
   (editor-pane :initform nil :accessor document-editor-editor-pane))
  (:panes
   (editor
    (let ((pane (eikonal.clim:make-pane
                 'document-editor-pane
                 :display-function 'document-editor-display)))
      (setf (document-editor-editor-pane eikonal.clim:*application-frame*) pane)
      pane)))
  (:layouts
   (default editor)))

(defun document-editor-current ()
  eikonal.clim:*application-frame*)

(defun document-editor-source-of-current ()
  (document-editor-current-source (document-editor-current)))

(define-internal-command (com-document-editor-quit :name "Quit document editor"
                                                   :command-table document-editor)
    ()
  (eikonal.clim:frame-exit (document-editor-current)))

(define-internal-command (com-document-editor-insert :name "Insert character in document"
                                                     :command-table document-editor)
    ((character 'character))
  (let* ((frame (document-editor-current))
         (pane (document-editor-pane frame))
         (source (document-editor-current-source frame)))
    (multiple-value-bind (index offset) (document-editor-caret-clamped pane)
      (multiple-value-bind (new-index new-offset)
          (document-editor-insert-character source index offset character)
        (document-editor-set-caret pane new-index new-offset)
        (document-editor-refresh frame)))))

(define-internal-command (com-document-editor-backspace :name "Backspace in document"
                                                        :command-table document-editor)
    ()
  (let* ((frame (document-editor-current))
         (pane (document-editor-pane frame))
         (source (document-editor-current-source frame)))
    (multiple-value-bind (index offset) (document-editor-caret-clamped pane)
      (multiple-value-bind (new-index new-offset)
          (document-editor-backspace source index offset)
        (document-editor-set-caret pane new-index new-offset)
        (document-editor-refresh frame)))))

(define-internal-command (com-document-editor-delete :name "Delete in document"
                                                     :command-table document-editor)
    ()
  (let* ((frame (document-editor-current))
         (pane (document-editor-pane frame))
         (source (document-editor-current-source frame)))
    (multiple-value-bind (index offset) (document-editor-caret-clamped pane)
      (multiple-value-bind (new-index new-offset)
          (document-editor-delete source index offset)
        (document-editor-set-caret pane new-index new-offset)
        (document-editor-refresh frame)))))

(define-internal-command (com-document-editor-left :name "Document caret left"
                                                   :command-table document-editor)
    ()
  (let* ((frame (document-editor-current))
         (pane (document-editor-pane frame))
         (source (document-editor-current-source frame)))
    (multiple-value-bind (index offset) (document-editor-caret-clamped pane)
      (multiple-value-bind (new-index new-offset)
          (document-editor-move-left source index offset)
        (document-editor-set-caret pane new-index new-offset)
        (document-editor-refresh frame)))))

(define-internal-command (com-document-editor-right :name "Document caret right"
                                                    :command-table document-editor)
    ()
  (let* ((frame (document-editor-current))
         (pane (document-editor-pane frame))
         (source (document-editor-current-source frame)))
    (multiple-value-bind (index offset) (document-editor-caret-clamped pane)
      (multiple-value-bind (new-index new-offset)
          (document-editor-move-right source index offset)
        (document-editor-set-caret pane new-index new-offset)
        (document-editor-refresh frame)))))

(define-internal-command (com-document-editor-undo :name "Undo document edit"
                                                   :command-table document-editor)
    ()
  (let* ((frame (document-editor-current))
         (source (document-editor-current-source frame))
         (pane (document-editor-pane frame)))
    (when (eikonal.document:document-undo source)
      (multiple-value-bind (index offset) (document-editor-caret-clamped pane)
        (document-editor-set-caret pane index offset))
      (document-editor-refresh frame))))

(define-internal-command (com-document-editor-redo :name "Redo document edit"
                                                   :command-table document-editor)
    ()
  (let* ((frame (document-editor-current))
         (source (document-editor-current-source frame))
         (pane (document-editor-pane frame)))
    (when (eikonal.document:document-redo source)
      (document-editor-refresh frame))))

(defmethod eikonal.clim:handle-event
    ((pane document-editor-pane)
     (event eikonal.clim:pointer-button-press-event))
  "Click: put the caret at the document position under the pointer."
  (let* ((layout (document-editor-pane-layout pane))
         (x (eikonal.clim:pointer-event-x event))
         (y (eikonal.clim:pointer-event-y event)))
    (when layout
      (multiple-value-bind (index offset)
          (document-layout-position-at-pixel layout x y pane)
        (when index
          (document-editor-set-caret pane index offset)
          (document-editor-refresh (eikonal.clim:pane-frame pane))
          t)))))

;;; Keys: printable characters insert, arrows move, Backspace/Delete edit,
;;; C-_/C-? undo/redo, Escape quits.  The table belongs to this frame only, so
;;; typing `q' inserts a q instead of scrolling.
(loop for i from 32 to 126
      for character = (code-char i)
      do (bind-key 'document-editor `(,character)
                   'com-document-editor-insert character))
(bind-key 'document-editor '(#\Backspace) 'com-document-editor-backspace)
(bind-key 'document-editor '(:delete) 'com-document-editor-delete)
(bind-key 'document-editor '(:left) 'com-document-editor-left)
(bind-key 'document-editor '(:right) 'com-document-editor-right)
(bind-key 'document-editor '(#\_ :control) 'com-document-editor-undo)
(bind-key 'document-editor '(#\? :control) 'com-document-editor-redo)
(bind-key 'document-editor '(:escape) 'com-document-editor-quit)

(defun open-document-editor (source &key title)
  "Open SOURCE (a buffer or document) in an editable document window."
  (let* ((title (or title
                    (and (typep source 'utils:name-mixin)
                         (utils:name source))
                    "Document editor"))
         (frame (eikonal.clim:make-application-frame 'document-editor
                                                      :source source)))
    (setf (eikonal.clim:frame-pretty-name frame) title)
    (eikonal.clim.sys:make-process
     (lambda ()
       (eikonal.clim:run-frame-top-level frame))
     :name "eikonal document editor")
    frame))

(define-internal-command (com-show-document-editor :name "Show document editor"
                                                   :command-table global-table)
    ()
  "Open the current buffer in an editable document window."
  (let ((buffer (current-buffer)))
    (if buffer
        (progn
          (open-document-editor buffer)
          (mini:display-message "Document editor 已打开：~a" (utils:name buffer)))
        (mini:display-message "当前没有缓冲区"))))

(define-user-command (show-document-editor :name "Show document editor"
                                           :command-table global-table)
    ()
  "用户入口：把当前缓冲区按可编辑 document 视图打开。"
  (com-show-document-editor))
