;;; ascii-insert-table 命令表：把可打印字符绑到 com-insert-item（插入后调整装饰），
;;; 另有 com-open-line 和 com-insert-file。
(cl:in-package #:eikonal.clim.base)

(eikonal.clim:define-command-table ascii-insert-table)

(eikonal.clim:define-command (com-insert-item :name          t
                                      :command-table ascii-insert-table)
    ((item 'character))
  (let* ((buffer (current-buffer))
         (cursor (edit:point buffer))
         (line-number (eikonal.cluffer:line-number cursor))
         (column-number (eikonal.cluffer:cursor-position cursor)))
    (edit:perform buffer 'edit::insert-item item)
    ;; Typing inside a decorated span joins it: the layout draws whatever the
    ;; decorations say, so they have to move with the text (DECORATIONS.LISP).
    ;; A newline splits the line instead, and moves everything that reached past
    ;; the cursor down with the tail.
    (if (member item '(#\Newline #\Return))
        (base:adjust-decorations-for-line-split buffer line-number column-number)
        (base:adjust-decorations-for-insertion buffer line-number column-number 1))
    ; (setf (buf:needs-saving buffer) t) ; TODO too annoying for testing
    ))

(loop for i from 32 to 126
      for char = (code-char i)
      do (bind-key 'ascii-insert-table `(,char) 'com-insert-item char))
(bind-key 'ascii-insert-table '(#\Return)     'com-insert-item #\Newline)
(bind-key 'ascii-insert-table '(#\j :control) 'com-insert-item #\Newline)

(define-buffer-command (com-open-line ascii-insert-table) ()
  (let* ((cursor (edit:point buffer))
         (line-number (eikonal.cluffer:line-number cursor))
         (column-number (eikonal.cluffer:cursor-position cursor)))
    (edit:perform buffer 'edit::insert-item #\Newline)
    (base:adjust-decorations-for-line-split buffer line-number column-number)
    (edit:perform buffer 'edit:move edit:item :backward)))
(bind-key 'ascii-insert-table '(#\o :control) 'com-open-line)

(eikonal.clim:define-command
    (com-insert-file :name t :command-table ascii-insert-table)
    ((filepath 'pathname
               :prompt "Insert File: "
               :prompt-mode :raw
               :default (io::directory-of-current-buffer)
               :default-type 'eikonal.clim:pathname
               :insert-default t))
  (with-current-cursor (cursor)
    (with-open-file (stream filepath :direction :input)
      (base:fill-buffer-from-stream cursor stream))))

(tbl:set-key `(com-insert-file ,eikonal.clim:*unsupplied-argument-marker*)
             'ascii-insert-table '((#\x :control) (#\i)))
