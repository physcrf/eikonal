;;;; rich-text.lisp — rich text is a Lisp object
(cl:in-package #:eikonal.rich-text)

(defclass rich-text (api:rich-text-object)
  ((%text :initarg :text :reader rich-text-text
          :documentation "The characters, as one string.")
   (%attributes :initarg :attributes :initform '() :accessor rich-text-attributes
                :documentation "A property list: :text-style, :ink,
:background-ink, and anything else an extension wants to carry."))
  (:documentation
   "A run of text with attributes, as an object.  The buffer representation of
one is the characters plus a decoration over them; this is the object a document
is written with and the object a command points at."))

(defmethod api:document-object-plain-text ((object rich-text))
  "富文本的文本投影就是它自己的字符；`:TEXT` 与富文本在 document 形状里因此同形。"
  (rich-text-text object))

(defmethod print-object ((object rich-text) stream)
  (print-unreadable-object (object stream :type t)
    (format stream "~s~@[ ~s~]"
            (rich-text-text object) (rich-text-attributes object))))

(eikonal.page:define-page-function (make-rich-text :provider :core
                                                  :documentation "造一段富文本。")
    (text &rest attributes)
  "TEXT with ATTRIBUTES.  The attributes are whatever the view understands
(:text-style, :ink, :background-ink) and whatever else the caller wants carried
along; they go into the decoration unchanged."
  (check-type text string)
  (make-instance 'rich-text :text text :attributes attributes))

;;; ---------------------------------------------------------------------------
;;; Into a buffer
;;; ---------------------------------------------------------------------------

(defmethod api:insert-document-object (buffer cursor (object rich-text))
  "The characters into the buffer, a decoration over exactly them.  The
decoration carries the attributes plus the object itself under :PRESENTATION,
which is what makes the run a presentation on screen.

The characters go through CLIM-BASE:INSERT-CHARACTERS, so a run that contains a
line break splits lines and moves the decorations already on those lines; a
multi-line run then gets one decoration per line (a decoration is a single-line
span by construction).  The same :PRESENTATION object is put on every segment,
so saving writes the run back as several adjacent runs instead of losing it."
  (let ((start-line (api:cursor-line-number cursor))
        (start-column (api:cursor-column cursor))
        (text (rich-text-text object)))
    (api:insert-characters buffer cursor text)
    (let ((end-line (api:cursor-line-number cursor))
          (end-column (api:cursor-column cursor)))
      (flet ((decorate (line start end)
               (when (< start end)
                 (api:add-decoration buffer line start line end
                                      (list* :presentation object
                                             (rich-text-attributes object))))))
        (cond
          ((= start-line end-line)
           (decorate start-line start-column end-column))
          (t
           (decorate start-line start-column
                     (api:buffer-line-width buffer start-line))
           (loop for line from (1+ start-line) below end-line
                 do (decorate line 0
                              (api:buffer-line-width buffer line)))
           (decorate end-line 0 end-column)))))
    :object))

(defun insert-rich-text (buffer text &rest attributes)
  "Put one run of rich text at the start of BUFFER."
  (api:insert-document buffer
                             (list (apply #'make-rich-text text attributes))
                             :cursor (api:point buffer)))

;;; ---------------------------------------------------------------------------
;;; A run in an .eikon file: MAKE-LOAD-FORM
;;; ---------------------------------------------------------------------------
;;;
;;; The text and the attributes, each attribute value through the value codec so
;;; that a :TEXT-STYLE or an :INK (a CLIM object, not plain data) is written as
;;; the form that builds it back -- CLIM has MAKE-LOAD-FORM methods for both
;;; already -- while keywords and strings are written as they are.  Reading one
;;; back makes the run again; the decoration over it is put there by
;;; INSERT-DOCUMENT-OBJECT as always.

(defmethod make-load-form ((object rich-text) &optional environment)
  (declare (ignore environment))
  `(make-rich-text ,(rich-text-text object)
                   ,@(loop for (key value) on (rich-text-attributes object) by #'cddr
                           ;; :PRESENTATION is the buffer wiring, never a document
                           ;; attribute; writing it would recurse through the old
                           ;; object.
                           unless (eq key :presentation)
                             ;; The keys go through the same codec as the values:
                             ;; a keyword is self-evaluating, a plain symbol is not.
                             collect (api:document-value-form key)
                             collect (api:document-value-form value))))

;;; ---------------------------------------------------------------------------
;;; Back into a document (see EIKONAL.BASE's DOCUMENT-DECORATION-OBJECT)
;;; ---------------------------------------------------------------------------
;;;
;;; In the buffer a run is characters plus a decoration.  Saving must not write
;;; the old RICH-TEXT object verbatim: the user may have typed inside the run or
;;; deleted part of it since, so the object's own TEXT is stale.  The base layer
;;; hands us the decoration's :PRESENTATION object and the characters it covers
;;; now; answer a fresh run with those characters and the same attributes.

(defmethod api:document-decoration-presentation-p ((object rich-text))
  (declare (ignore object))
  t)

(defmethod api:document-decoration-object ((object rich-text) text)
  "TEXT (the current characters under the decoration) with OBJECT's attributes."
  (apply #'make-rich-text
         text
         (loop for (key value) on (rich-text-attributes object) by #'cddr
               unless (eq key :presentation)
                 append (list key value))))

;;; ---------------------------------------------------------------------------
;;; Presenting one
;;; ---------------------------------------------------------------------------

;;; The presentation type is RICH-TEXT-RUN, not RICH-TEXT: a presentation type
;;; and a class of the same name collide in CLIM (the math extension's formula
;;; and MATH-FORMULA do not).
;; EVAL-WHEN so that the type is registered while this file is
;; *compiled*: a presentation method specialises on it, and the
;; compiler otherwise warns that it cannot find the type.
(eval-when (:compile-toplevel :load-toplevel :execute)
  (eikonal.clim:define-presentation-type rich-text-run ()
  :inherit-from t))

(defmethod api:inline-object-presentation-type ((object rich-text))
  'rich-text-run)

(eikonal.clim:define-presentation-method eikonal.clim:present
    ((object rich-text) (type rich-text-run) stream view &key)
  "PRESENT a run of rich text: the text, in its attributes, at the stream's
cursor, and step over it.  VIEW is unused; DECLARE is not allowed here."
  (let ((style (getf (rich-text-attributes object) :text-style))
        (ink (getf (rich-text-attributes object) :ink)))
    (eikonal.clim:with-drawing-options (stream
                                :text-style (or style (eikonal.clim:medium-text-style stream))
                                :ink (or ink eikonal.clim:+black+))
      (write-string (rich-text-text object) stream))))

;;; A run can also sit in a line as an inline object of its own: then it is one
;;; item, measured and drawn by these methods.

(defmethod api:inline-object-p ((object rich-text)) t)

(defmethod api:inline-object-metrics ((object rich-text) stream)
  (let ((style (or (getf (rich-text-attributes object) :text-style)
                   (eikonal.clim:medium-text-style stream))))
    ;; The width is the width of the whole run, not one character: TEXT-STYLE-WIDTH
    ;; is the style's canonical character width (an "M"), so measuring a run laid
    ;; out as an inline item with it made every run one character wide however long
    ;; it was drawn - the run overlapped what followed it and hit testing was off.
    (values (eikonal.clim:stream-string-width stream (rich-text-text object)
                                              :text-style style)
            (eikonal.clim:text-style-ascent style stream)
            (eikonal.clim:text-style-descent style stream))))

(defmethod api:draw-inline-object ((object rich-text) stream x y ascent)
  (declare (ignore ascent))
  (let ((style (getf (rich-text-attributes object) :text-style))
        (ink (getf (rich-text-attributes object) :ink)))
    (eikonal.clim:with-drawing-options (stream
                                :text-style (or style (eikonal.clim:medium-text-style stream))
                                :ink (or ink eikonal.clim:+black+))
      (eikonal.clim:draw-text* stream (rich-text-text object) x y))))

;;; See the end of MATH-OBJECTS.LISP: loading this file directly also registers
;;; it; the declaration in EIKONAL.PACKAGE.RUNTIME makes an unloaded system
;;; enumerable.
(defun refresh-rich-text-decorations (buffer object)
  "Rebuild every decoration in BUFFER that points at OBJECT with its new attributes.

A rich-text run is stored as characters plus one decoration per line; the
decoration carries :PRESENTATION OBJECT plus the attributes captured at insert
time.  Changing the object's attribute list alone would leave the view reading
the stale copy.
"
  (let ((changed nil)
        (decorations (api:buffer-decorations buffer)))
    (dolist (decoration decorations)
      (when (eq (getf (api:decoration-attributes decoration) :presentation) object)
        (setf changed t)))
    (when changed
      (api:replace-decorations
       buffer
       (mapcar (lambda (decoration)
                 (if (eq (getf (api:decoration-attributes decoration) :presentation)
                         object)
                     (api:make-decoration
                      (api:decoration-start-line decoration)
                      (api:decoration-start-column decoration)
                      (api:decoration-end-line decoration)
                      (api:decoration-end-column decoration)
                      (list* :presentation object (rich-text-attributes object)))
                     decoration))
               decorations)))
    buffer))

(defun refresh-rich-text-in-frame (frame object)
  "Refresh OBJECT's decorations in every buffer of FRAME."
  (dolist (buffer (eikonal.clim.esa.frame:buffers frame))
    (refresh-rich-text-decorations buffer object))
  object)

(api:define-internal-command (com-edit-rich-text-attributes
                                :name "Edit a rich-text run's attributes"
                                :command-table api:global-table)
    ((object 'rich-text-run :prompt "rich text"))
  "读一个 plist 作为新的属性表；改对象并刷新所有引用它的 decoration。"
  (let* ((frame eikonal.clim:*application-frame*)
         (default (format nil "~s" (rich-text-attributes object)))
         (text (eikonal.editor.base:read-minibuffer-line
                (eikonal.clim:frame-standard-input frame)
                "Attributes (plist): "
                :default default)))
    (when text
      (let ((attributes (let ((*read-eval* nil)
                              (*package* (find-package '#:cl-user)))
                          (read-from-string text))))
        (unless (and (listp attributes) (evenp (length attributes)))
          (error "属性表必须是偶数长度的 plist：~s" attributes))
        (setf (rich-text-attributes object) attributes)
        (refresh-rich-text-in-frame eikonal.clim:*application-frame* object)
        (api:refresh-current-pane eikonal.clim:*application-frame*)
        attributes))))

(defun rich-text-at-point (&optional (buffer (api:current-buffer)))
  "The rich-text run covering BUFFER's point, or NIL.

A run is characters plus a decoration whose :PRESENTATION is the object; a
multi-line run has one decoration per line, so the line-local decoration list is
enough.
"
  (when buffer
    (let* ((point (api:point buffer))
           (line (api:cursor-line-number point))
           (column (api:cursor-column point)))
      (loop for decoration in (api:line-decoration-list buffer line)
            for object = (getf (api:decoration-attributes decoration) :presentation)
            when (and (typep object 'rich-text)
                      (or (api:decoration-covers-p decoration line column)
                          ;; Cursor immediately after the run on its last line:
                          ;; the span is half-open, but "the run at point" should
                          ;; still find it from that side.
                          (and (= line (api:decoration-end-line decoration))
                               (= column (api:decoration-end-column decoration)))))
              return object))))

(api:define-internal-command (com-edit-rich-text-at-point
                            :name "Edit the rich-text run at point"
                            :command-table api:global-table) ()
  "改光标处富文本 run 的属性；不需要 presentation 选择。"
  (let ((object (rich-text-at-point)))
    (if (null object)
        (eikonal.clim.esa.minibuffer:display-message "光标处没有富文本。")
        (let* ((default (format nil "~s" (rich-text-attributes object)))
               (text (eikonal.editor.base:read-minibuffer-line
                      (eikonal.clim:frame-standard-input
                       eikonal.clim:*application-frame*)
                      "Attributes (plist): "
                      :default default)))
          (when text
            (let ((attributes (let ((*read-eval* nil)
                                    (*package* (find-package '#:cl-user)))
                                (read-from-string text))))
              (unless (and (listp attributes) (evenp (length attributes)))
                (error "属性表必须是偶数长度的 plist：~s" attributes))
              (setf (rich-text-attributes object) attributes)
              (refresh-rich-text-in-frame eikonal.clim:*application-frame* object)
              (api:refresh-current-pane eikonal.clim:*application-frame*)
              attributes))))))

(eikonal.clim.esa.command-table-manipulation:set-key
 'edit-rich-text-at-point 'api:global-table
 '((#\c :control) (#\r :control)))


;;; User entry points: rich-text commands.
(api:define-user-command (edit-rich-text-attributes
                          :name "Edit a rich-text run's attributes"
                          :command-table api:global-table)
    ((object 'rich-text-run :prompt "rich text"))
  "用户入口：编辑一个富文本 run 的属性。"
  (com-edit-rich-text-attributes object))

(api:define-user-command (edit-rich-text-at-point :from com-edit-rich-text-at-point
                          :name "Edit the rich-text run at point"
                          :command-table api:global-table) ()
  "用户入口：编辑光标处富文本 run 的属性。")

;;; ---------------------------------------------------------------------------
;;; Content styles: the document renderer asks these two generics; attributes are interpreted here.
;;; ---------------------------------------------------------------------------

(defmethod eikonal.editor.base:content-text-style
    ((node eikonal.document:text-run) context stream)
  "Translate a text-run's attributes into a CLIM text style.

The rules live in EIKONAL.EDITOR.BASE:TEXT-ATTRIBUTES-TEXT-STYLE because the
typeset path (style-context) needs the same rules while measuring."
  (eikonal.editor.base:text-attributes-text-style
   (eikonal.document:node-attributes node) context stream))

(defmethod eikonal.editor.base:content-ink
    ((node eikonal.document:text-run) context)
  "A text-run's :INK wins, then the context; a :LINK run without explicit ink
uses link blue."
  (eikonal.editor.base:text-attributes-ink
   (eikonal.document:node-attributes node) context))

;;; ---------------------------------------------------------------------------
;;; UI content styles: one resolver for help / chat / package list / warnings
;;;
;;; These helpers are the only place a consumer turns a face name into an ink or
;;; a text style.  They keep using the theme's face table (see THEME/FACES.LISP),
;;; so there is no second content :face/:ink/:text-style table in the UI code.
;;; ---------------------------------------------------------------------------

(defun content-face-ink (face &optional fallback attribute)
  "FACE 的 ink（ATTRIBUTE 默认 :foreground）；没有就 FALLBACK。"
  ; swallow-ok: rich-text face 的 ink/text-style/underline 回落；文本内容不受影响
  (or (ignore-errors
        (eikonal.theme:face-ink face (or attribute :foreground) nil))
      fallback))

(defun content-face-background (face &optional fallback)
  "FACE 的背景色；没有就 FALLBACK。"
  (content-face-ink face fallback :background))

(defun content-face-text-style (face &optional base)
  "FACE 的 CLIM text style；BASE 是主题没指定的部分的回落。"
  ; swallow-ok: rich-text face 的 ink/text-style/underline 回落；文本内容不受影响
  (or (ignore-errors (eikonal.theme:face-text-style face base))
      base))

(defun content-face-underline-p (face)
  "FACE 是否声明了下划线。"
  ; swallow-ok: rich-text face 的 ink/text-style/underline 回落；文本内容不受影响
  (and (ignore-errors (eikonal.theme:face-attribute face :underline))
       t))
