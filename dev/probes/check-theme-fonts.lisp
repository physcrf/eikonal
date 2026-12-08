;;; TF1.0：字体接进主题的审计探针（离屏；改前应红，改后全绿）。
;;;
;;;   SDL_VIDEODRIVER=offscreen sbcl --non-interactive --load dev/probes/check-theme-fonts.lisp
;;;
;;; 覆盖：
;;;   1. 用户层 > 主题层（既有语义，不应回归）；
;;;   2. `DEFINE-FONT-PROFILE` 手工 profile 不被 `APPLY-APPEARANCE` 重置；
;;;   3. 主题设聊天族/metrics 后 `*CHAT-TEXT-STYLE*` 跟着换；
;;;   4. 只设 `:CHAT-CODE-FONT-FAMILY` 时，聊天转录（:PROSE profile）的代码 run
;;;      仍落到 :CHAT-CODE；
;;;   5. 没有斜体脸的 CJK 族：bold-italic 回退到 bold（不是 Regular）；
;;;   6. `EIKONAL_FONT_PROFILE=prose` 给 :CHAT profile 带 :PROPORTIONAL metrics；
;;;   7. 运行中启用主题：已开窗口的聊天输入/迷你缓冲/底栏/转录立即换族。
;;;
;;; 探针不是门禁；它先复现问题，再作为 TF1.1–TF1.3 的对照。
(cl:in-package #:cl-user)

(setf (uiop:getenv "SDL_VIDEODRIVER") "offscreen")
(setf (uiop:getenv "EIKONAL_AUTOSAVE") "0")
(setf (uiop:getenv "EIKONAL_FONT_PROFILE") "fix")

(defparameter *state-directory*
  (uiop:ensure-directory-pathname
   (format nil "/tmp/eikonal-theme-fonts-~a/" (random 1000000))))
(ensure-directories-exist *state-directory*)
(setf (uiop:getenv "EIKONAL_STATE_DIR") (namestring *state-directory*))

(load (merge-pathnames "../bootstrap.lisp"
                       (uiop:pathname-directory-pathname *load-truename*)))
(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.editor.api" :silent t))

(defvar *checks* 0)
(defvar *failures* 0)
(defun check (name ok &optional detail)
  (incf *checks*)
  (unless ok (incf *failures*))
  (format t "~&@@@ ~:[失败~;通过~] ~a~@[  ~a~]~%" ok name detail)
  (finish-output))

(defun wait-until (predicate &key (seconds 30))
  (loop repeat (round (* seconds 200))
        until (funcall predicate)
        do (sleep 0.005))
  (funcall predicate))

(defun face-source (key)
  "FreeType 映射里 KEY（如 (:fix :roman)）的 (路径 . index)；没装给 NIL。"
  (let ((entry (assoc key eikonal.clim.truetype:*freetype-families/faces*
                      :test #'equal)))
    (and entry
         (let ((plist (cdr entry)))
           (cons (getf plist :path) (getf plist :index))))))

(defun face-file (key)
  (let ((source (face-source key)))
    (and source (car source))))

(defun text-style-family-of-pane (pane)
  (and pane
       (ignore-errors
         (eikonal.clim:text-style-family
          (eikonal.clim:pane-text-style pane)))))

(defun noto-serif-available-p ()
  (ignore-errors
    (eikonal.clim.truetype:find-fontconfig-font "Noto Serif CJK SC")))

;;; ---------------------------------------------------------------------------
;;; 1. 用户层 > 主题层（既有语义）
;;; ---------------------------------------------------------------------------

(eikonal.appearance:set-theme-appearance '(:body-font-family "THEME-ONLY"))
(eikonal.appearance:set-setting :body-font-family "USER")
(check "用户层压过主题层（:body-font-family）"
       (equal "USER"
              (eikonal.appearance:app-value-resolved
               :body-font-family nil :phase :layout)))
(eikonal.appearance:set-setting :body-font-family nil)
(eikonal.appearance:set-theme-appearance nil)

;;; ---------------------------------------------------------------------------
;;; 2. 手工 profile 不被 APPLY-APPEARANCE 重置
;;; ---------------------------------------------------------------------------

(let ((serif #p"/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf"))
  (when (probe-file serif)
    (eikonal.editor.base:define-font-profile
        :fix :faces `((:roman . (,serif 0))) :metrics :proportional)
    (check "DEFINE-FONT-PROFILE 之后 :fix 的 roman 是手工 face"
           (equal (face-file '(:fix :roman)) serif))
    (eikonal.appearance:apply-appearance)
    (check "APPLY-APPEARANCE 不重置手工 profile 的 face"
           (equal (face-file '(:fix :roman)) serif)
           (list :face '(:fix :roman) :file (face-file '(:fix :roman))))
    (check "APPLY-APPEARANCE 不重置手工 profile 的 metrics"
           (eq :proportional
               (eikonal.editor.base:font-profile-metrics
                (eikonal.editor.base:font-profile :fix))))))

;;; ---------------------------------------------------------------------------
;;; 3. 主题设聊天族 → *CHAT-TEXT-STYLE* 跟着换
;;; ---------------------------------------------------------------------------

(eikonal.appearance:set-theme-appearance
 '(:chat-font-family "DejaVu Serif" :chat-font-metrics :proportional))
(sleep 0.1)
(check "主题设聊天族后装了 :CHAT face"
       (not (null (face-file '(:chat :roman)))))
(check "主题设聊天族后 *CHAT-TEXT-STYLE* 的族是 :CHAT"
       (eq :chat
           (eikonal.clim:text-style-family eikonal.editor.base:*chat-text-style*))
       (list :family (eikonal.clim:text-style-family
                      eikonal.editor.base:*chat-text-style*)))
(check "主题设 :chat-font-metrics :proportional 后 :CHAT profile 是比例档"
       (eq :proportional
           (eikonal.editor.base:font-profile-metrics
            (eikonal.editor.base:font-profile :chat))))

;;; ---------------------------------------------------------------------------
;;; 4. 只设 :CHAT-CODE-FONT-FAMILY 时，:PROSE 的代码 run 用 :CHAT-CODE
;;; ---------------------------------------------------------------------------

(eikonal.appearance:set-theme-appearance
 '(:chat-code-font-family "DejaVu Sans Mono"))
(sleep 0.1)
(check "主题设代码族后装了 :CHAT-CODE face"
       (not (null (face-file '(:chat-code :roman)))))
(let ((prose (eikonal.editor.base:font-profile :prose)))
  (check "只设代码族时 :PROSE profile 的 code-family 是 :CHAT-CODE"
         (eq :chat-code
             (and prose (eikonal.editor.base:font-profile-code-family prose)))
         (list :code-family
               (and prose (eikonal.editor.base:font-profile-code-family prose)))))

;;; ---------------------------------------------------------------------------
;;; 5. 没有斜体脸的 CJK：bold-italic 回退到 bold
;;; ---------------------------------------------------------------------------

(when (noto-serif-available-p)
  (eikonal.editor.base:define-font-profile
      :tf1-serif :match "Noto Serif CJK SC" :metrics :proportional)
  (let ((bold (face-file '(:tf1-serif :bold)))
        (bold-italic (face-file '(:tf1-serif :bold-italic))))
    (check "Noto Serif 的 bold-italic 用 bold 那份脸（不是 Regular）"
           (and bold bold-italic (equal bold bold-italic))
           (list :bold bold :bold-italic bold-italic))))

;;; ---------------------------------------------------------------------------
;;; 6. EIKONAL_FONT_PROFILE=prose 的聊天 metrics
;;; ---------------------------------------------------------------------------

(setf (uiop:getenv "EIKONAL_FONT_PROFILE") "prose")
(eikonal.editor.base::apply-font-profile-from-environment)
(setf (uiop:getenv "EIKONAL_FONT_PROFILE") "fix")
(check "EIKONAL_FONT_PROFILE=prose 时 :CHAT profile 是 :PROPORTIONAL"
       (eq :proportional
           (eikonal.editor.base:font-profile-metrics
            (eikonal.editor.base:font-profile :chat))))

;; EIKONAL_FONT_PROFILE=prose 的 setter 写进了 :user 层；测主题前先清掉，
;; 否则 user > theme，下面的主题字体永远压不过它。
(eikonal.appearance:set-setting :chat-font-family nil)
(eikonal.appearance:set-setting :chat-font-metrics nil)
(eikonal.appearance:set-setting :chat-code-font-family nil)
(eikonal.appearance:apply-appearance)
;;; 「主题在造 frame 之前启用」：六个位置由创建路径吃到同一条 apply-font-state。
(eikonal.appearance:set-theme-appearance
 '(:chat-font-family "DejaVu Serif"
   :chat-font-metrics :proportional
   :chat-code-font-family "DejaVu Sans Mono"))
(sleep 0.1)

;;; ---------------------------------------------------------------------------
;;; 7. 运行中启用主题：已开窗口的窗格立即换族
;;; ---------------------------------------------------------------------------

(defparameter *frame* nil)
(defparameter *process*
  (eikonal.clim.sys:make-process
   (lambda ()
     (setf *frame* (eikonal.editor.api:make-editor-frame))
     (eikonal.clim:run-frame-top-level *frame*))
   :name "eikonal theme fonts"))

(defun panes-of-type (type)
  (loop for pane in (eikonal.editor.base::theme-frame-panes *frame*)
        when (typep pane type) collect pane))

(unwind-protect
     (progn
       (check "离屏 frame 起来了"
              (and (wait-until
                    (lambda ()
                      (and *frame*
                           (eikonal.editor.api:editor-window *frame*))))
                   (wait-until
                    (lambda ()
                      (ignore-errors
                        (eikonal.clim:frame-standard-input *frame*))))))
       (sleep 0.5)
       ;; frame 前启用主题：创建出来的窗格就应该已经是 :CHAT / :CHAT-CODE。
       (let* ((input (ignore-errors (eikonal.editor.chat::frame-chat-input *frame*)))
              (minibuffer (eikonal.clim:frame-standard-input *frame*))
              (infos (panes-of-type 'eikonal.editor.base::info-pane))
              (transcript
                (ignore-errors
                  (eikonal.editor.chat::frame-chat-transcript-surface-pane *frame*)))
              (live (ignore-errors
                      (eikonal.editor.chat::frame-chat-live-pane *frame*)))
              (session (and transcript
                            (eikonal.editor.surface:document-surface-session
                             transcript))))
         (check "frame 前启用主题：聊天输入框是 :CHAT"
                (eq :chat (text-style-family-of-pane input)))
         (check "frame 前启用主题：聊天实时窗格是 :CHAT"
                (eq :chat (text-style-family-of-pane live)))
         (check "frame 前启用主题：迷你缓冲是 :CHAT-CODE"
                (eq :chat-code (text-style-family-of-pane minibuffer)))
         (check "frame 前启用主题：底栏是 :CHAT-CODE"
                (and infos
                     (every (lambda (pane)
                              (eq :chat-code (text-style-family-of-pane pane)))
                            infos)))
         (check "frame 前启用主题：聊天转录 view profile 是 :CHAT"
                (and session
                     (eq :chat
                         (eikonal.base:view-font-profile
                          (eikonal.base:session-view-state session))))))
       ;; 运行中切换主题（不同族/metrics），检查已开窗口即时更新。
       (eikonal.appearance:set-theme-appearance
        '(:chat-font-family "DejaVu Sans Mono"
          :chat-font-metrics :monospace
          :chat-code-font-family "DejaVu Sans"))
       (sleep 0.3)
       (let* ((input (ignore-errors (eikonal.editor.chat::frame-chat-input *frame*)))
              (minibuffer (eikonal.clim:frame-standard-input *frame*))
              (infos (panes-of-type 'eikonal.editor.base::info-pane))
              (transcript
                (ignore-errors
                  (eikonal.editor.chat::frame-chat-transcript-surface-pane *frame*)))
              (session (and transcript
                            (eikonal.editor.surface:document-surface-session
                             transcript))))
         (check "运行中启用主题：聊天输入框换到 :CHAT"
                (eq :chat (text-style-family-of-pane input))
                (list :family (text-style-family-of-pane input)))
         (check "运行中启用主题：迷你缓冲换到 :CHAT-CODE"
                (eq :chat-code (text-style-family-of-pane minibuffer))
                (list :family (text-style-family-of-pane minibuffer)))
         (check "运行中启用主题：底栏换到 :CHAT-CODE"
                (and infos
                     (every (lambda (pane)
                              (eq :chat-code (text-style-family-of-pane pane)))
                            infos))
                (list :families (mapcar #'text-style-family-of-pane infos)))
         (check "运行中启用主题：聊天转录 view profile 是 :CHAT"
                (and session
                     (eq :chat
                         (eikonal.base:view-font-profile
                          (eikonal.base:session-view-state session))))
                (list :profile (and session
                                    (eikonal.base:view-font-profile
                                     (eikonal.base:session-view-state session)))))
         ;; 旧 :CHAT 映射先卸再装：窗格不能停在旧 face 上，也不能报映射错误。
         (check "运行中切换到等宽族后：聊天输入框仍是 :CHAT 且不报映射错误"
                (eq :chat (text-style-family-of-pane input))
                (list :family (text-style-family-of-pane input)))
         (check "运行中切换字体：:CHAT profile 的 metrics 是 :MONOSPACE"
                (eq :monospace
                    (eikonal.editor.base:font-profile-metrics
                     (eikonal.editor.base::font-profile :chat))))
         ;; 关主题：窗格回退到默认族，不能留着 :CHAT 却已卸掉映射。
         (eikonal.appearance:set-theme-appearance nil)
         (sleep 0.3)
         (check "停用主题后聊天输入框回退到默认族"
                (eq (eikonal.clim:text-style-family
                     eikonal.editor.base:*chat-text-style*)
                    (text-style-family-of-pane input))
                (list :family (text-style-family-of-pane input)))
         (check "停用主题后聊天转录 view profile 回 :PROSE"
                (and session
                     (eq :prose
                         (eikonal.base:view-font-profile
                          (eikonal.base:session-view-state session)))))
         ;; TF1 #11：C-c C-d 的只读 document 窗口，刷新时也要保留 view font profile
         ;; （以前只复制 caret/selection/scroll，手动 M-x set-font-profile 0.5s 后丢）。
         (let* ((buffer (eikonal.base:make-text-buffer-from-string "font profile"))
                (doc-frame
                  (eikonal.editor.surface:open-read-only-document-session
                   buffer :title "*TF1 Document*"))
                (doc-session
                  (eikonal.editor.surface::document-editor-session doc-frame))
                (doc-state (and doc-session
                                (eikonal.base:session-view-state doc-session))))
           (when doc-state
             (setf (eikonal.base:view-font-profile doc-state) :chat))
           (eikonal.editor.surface:refresh-read-only-document-session
            doc-frame buffer)
           (let* ((new-session
                    (eikonal.editor.surface::document-editor-session doc-frame))
                  (new-state (and new-session
                                  (eikonal.base:session-view-state new-session))))
             (check "只读 document 刷新保留 view font profile（C-c C-d）"
                    (eq :chat (and new-state
                                   (eikonal.base:view-font-profile new-state)))
                    (list :profile
                          (and new-state
                               (eikonal.base:view-font-profile new-state)))))
           (ignore-errors (eikonal.clim:frame-exit doc-frame)))))
  (ignore-errors (eikonal.clim.sys:destroy-process *process*))
  (ignore-errors (uiop:delete-directory-tree *state-directory* :validate t)))

(format t "~&@@@ 检查 ~d 项，失败数 = ~d~%" *checks* *failures*)
(finish-output)
(uiop:quit (if (zerop *failures*) 0 1))
