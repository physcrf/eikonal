;;; C-k：kill 一**折**（软换行之后的视觉行），不是一整条源码行。
;;;
;;; 从 document-editor.lisp 拆出（LF1 文件大小 ratchet）：C-k 现在要问排版层「这一折
;;; 到哪结束」，比原来的源码行版本多一段几何判断，把 document-editor 顶过了 allowlist。
;;; 命令依赖 DOCUMENT-EDITOR 里的 %DOCUMENT-EDITOR-KILL-RANGE，所以加载顺序放在它之后。
(cl:in-package #:eikonal.editor.base)

(defun document-editor-source-line-range (pane session)
  "光标所在的**源码行**范围（连同行尾换行）；最后一行没有换行就只到行尾。

`Shift-C-Backspace` / `Shift-M-Backspace` 用它删整行。这里不按视觉折行算：折行是排版层
的事，删掉一折只会在软断点处接上一截，不是「删掉这一行」。
"
  (let* ((document (base:session-document session))
         (caret (document-surface-caret pane))
         (text (eikonal.document:document-plain-text document))
         (flat (min (document-surface-flat-position document caret)
                    (length text)))
         (start (document-surface-line-start-offset text flat))
         (line-end (document-surface-line-end-offset text flat))
         (end (if (< line-end (length text)) (1+ line-end) line-end)))
    (when (< start end)
      (eikonal.document:make-document-range
       (document-surface-position-from-flat document start)
       (document-surface-position-from-flat document end)))))

(define-internal-command (com-document-editor-kill-whole-line
                          :name "Kill whole source line"
                          :command-table document-editor)
    ()
  "Shift-C-Backspace / Shift-M-Backspace：杀掉光标所在的整条源码行（含行尾换行）。"
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (let ((range (document-editor-source-line-range pane session)))
        (when range (%document-editor-kill-range pane session range))))))

(define-internal-command (com-document-editor-kill-line
                          :name "Kill document line"
                          :command-table document-editor)
    ()
  (multiple-value-bind (frame pane session)
      (%document-editor-session-and-pane)
    (declare (ignore frame))
    (when (and pane session (document-surface-editable-p pane))
      (labels
          ;; 源码行语义（没有版面时的回落；也是「光标在行首 line-break 上」那条：
          ;; Emacs 的 C-k 连换行一起杀）。
          ((kill-source-line ()
             (let* ((document (base:session-document session))
                    (caret (document-surface-caret pane))
                    (index (eikonal.document:document-position-index caret))
                    (offset (eikonal.document:document-position-offset caret))
                    (count (eikonal.document:document-node-count document))
                    (node (and (< index count)
                               (eikonal.document:document-node-at document index)))
                    (next (and (< (1+ index) count)
                               (eikonal.document:document-node-at document (1+ index))))
                    ;; 光标落在行首的 line-break 上时，杀的是下一行文本。
                    (line-index (cond ((and node
                                            (eq (eikonal.document:node-kind node)
                                                :text))
                                       index)
                                      ((and node
                                            (eq (eikonal.document:node-kind node)
                                                :line-break)
                                            next
                                            (eq (eikonal.document:node-kind next)
                                                :text))
                                       (1+ index))
                                      (t nil)))
                    (line-node (and line-index
                                    (eikonal.document:document-node-at
                                     document line-index))))
               (cond
                 ;; 整行文本：从光标杀到文本节点之后的 gap（不是节点内 len，那个位置
                 ;; 在 fragment 协议里不是合法 boundary）。
                 ((and line-node
                       (eq (eikonal.document:node-kind line-node) :text)
                       (or (/= line-index index)
                           (< offset (length (eikonal.document:node-text line-node)))))
                  (%document-editor-kill-range
                   pane session
                   (eikonal.document:make-document-range
                    (if (= line-index index)
                        caret
                        ;; 光标在行首 line-break 上：连换行一起杀，Emacs 的 C-k 行为。
                        (eikonal.document:make-document-position index 0))
                    (eikonal.document:make-document-position (1+ line-index) 0))))
                 ;; 空行：杀掉那个 line-break。
                 ((and node
                       (eq (eikonal.document:node-kind node) :line-break))
                  (%document-editor-kill-range
                   pane session
                   (eikonal.document:make-document-range
                    (eikonal.document:make-document-position index 0)
                    (eikonal.document:make-document-position (1+ index) 0))))))))
        (let* ((document (base:session-document session))
               (caret (document-surface-caret pane))
               (layout (with-noted-errors () (document-surface-layout pane)))
               (index (eikonal.document:document-position-index caret))
               (node (and (< index (eikonal.document:document-node-count document))
                          (eikonal.document:document-node-at document index)))
               ;; 光标在 LINE-BREAK 上：源码行的老语义（杀掉下一行）已经是基准，
               ;; 视觉行分支只处理文本里的光标。
               (hard-line-p (and node
                                 (eq (eikonal.document:node-kind node) :line-break))))
          (multiple-value-bind (end-index end-offset)
              (when (and layout (not hard-line-p))
                (eikonal.typesetting:layout-line-edge-at layout caret :end))
            (let ((visual-end (and end-index
                                   (eikonal.document:make-document-position
                                    end-index end-offset))))
              (cond
                ;; 光标在这一折中间：杀掉这一折剩下的部分（软换行处就停）。
                ((and visual-end
                      (eikonal.document:position< caret visual-end))
                 (%document-editor-kill-range
                  pane session
                  (eikonal.document:make-document-range caret visual-end)))
                ;; 光标正好在这一折行尾：删掉软换行空白，把下一折接上来；
                ;; 没有下一折（最后一行）才回到源码行语义去杀换行。
                ((and visual-end layout)
                 (multiple-value-bind (next-index next-offset)
                     (eikonal.typesetting:layout-line-next-row-start layout caret)
                   (let ((next (and next-index
                                    (eikonal.document:make-document-position
                                     next-index next-offset))))
                     (cond
                       ;; 中间还隔着软换行空白：删掉它，把下一折接上来。
                       ((and next (eikonal.document:position< caret next))
                        (%document-editor-kill-range
                         pane session
                         (eikonal.document:make-document-range caret next)))
                       ;; CJK 断行两侧共用一个位置、中间没有空白：这一折已经没有可杀的，
                       ;; 不做「整段吞掉」那种惊悚操作。
                       (next nil)
                       ;; 最后一折：回到源码行语义，连换行一起杀。
                       (t (kill-source-line))))))
                (t (kill-source-line))))))))))

