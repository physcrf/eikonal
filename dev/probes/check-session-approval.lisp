;;; check-session-approval.lisp --- generic tool approvals offer a session grant.
;;;
;;;   sbcl --non-interactive --load dev/probes/check-session-approval.lisp
;;;
;;; 2026-12-30: web_fetch / web_search asked on every call, even after the user
;;; had already allowed them.  The approval card must offer the same
;;; “本会话内允许” option as live-write tools; choosing it records a grant for
;;; (conversation agent, tool name), the pre-execute gate then allows later
;;; calls without reaching the harness safety table, and the answerer still
;;; honors the grant for approvals raised inside a tool's own execution.
(cl:in-package #:cl-user)

(load (merge-pathnames "../bootstrap.lisp" *load-truename*))

(handler-bind ((warning #'muffle-warning))
  (ql:quickload "eikonal.chat.harness" :silent t))

(defvar *probe-failures* 0)
(defvar *probe-checks* 0)

(defun probe-check (name ok &optional detail)
  (incf *probe-checks*)
  (format t "~&~:[FAIL~;ok  ~] ~a~@[ — ~a~]~%" ok name detail)
  (unless ok (incf *probe-failures*)))

(defun probe-exec (name args call-id agent)
  (eikonal.harness.native.tools:execution-from-plist
   (list :name name :call-id call-id :arguments args :agent agent)))

(defun probe-gate (exec)
  "Run the pre-execute policy path for a non-live tool.

The real chain also has %CAPABILITY-GATE before the session-grant listener.
For web_fetch that gate answers :next (it only auto-allows bash/write/edit),
so this models the same fall-through to the harness safety ask."
  (eikonal.chat.harness::%editor-command-gate
   exec
   (lambda ()
     (eikonal.chat.harness::%session-tool-grant-gate
      exec
      (lambda () (list :kind :ask :reason "safety table"))))))

(defun probe-question (request)
  (let* ((row (aref (getf (eikonal.chat.harness::approval-question request)
                          :questions)
                    0))
         (options (coerce (getf row :options) 'list)))
    (values (mapcar (lambda (option) (getf option :label)) options)
            (getf row :question))))

(defun probe-answer-grant (request)
  (let ((eikonal.chat:*user-question-answerer*
          (lambda (&rest ignore)
            (declare (ignore ignore))
            (list :answers
                  (vector (list :selected (list "本会话内允许")))))))
    (eikonal.chat.harness::answer-approval-request
     nil request (lambda (&rest ignore)
                   (declare (ignore ignore))
                   :unavailable))))

(setf eikonal.chat.harness::*action-space-global*
      (list :mode :runtime-dev
            :allowed (eikonal.chat.harness::action-space-allowed-tools :runtime-dev)
            :registered (eikonal.chat.harness::action-space-allowed-tools :runtime-dev)))

;;; 1. web_fetch: the card offers the session option, before any grant.
(let* ((agent (list :agent-web))
       (request (list :agent agent :tool-name "web_fetch"
                      :call-id "call_web_1"
                      :reason "web_fetch requires approval before it runs (network action)")))
  (multiple-value-bind (labels question) (probe-question request)
    (probe-check 'web-fetch-offers-session-grant
                 (member "本会话内允许" labels :test #'string=)
                 (format nil "labels=~s question=~s" labels question))
    (probe-check 'web-fetch-question-names-tool
                 (search "web_fetch" question)
                 question))
  (probe-check 'web-fetch-asks-before-grant
               (eq (getf (probe-gate (probe-exec "web_fetch" '("url" "https://example.com")
                                                 "call_web_1" agent))
                         :kind)
                   :ask))
  ;; Selecting the option records the grant and lets this call through.
  (probe-check 'web-fetch-grant-answers-allowed-once
               (eq (probe-answer-grant request) :allowed-once))
  (probe-check 'web-fetch-grant-recorded
               (eikonal.chat.harness::session-tool-granted-p agent "web_fetch"))
  ;; The next call is allowed before the harness safety table would ask.
  (let ((answer (probe-gate (probe-exec "web_fetch" '("url" "https://example.com")
                                        "call_web_2" agent))))
    (probe-check 'web-fetch-later-call-allowed
                 (and (eq (getf answer :kind) :allow)
                      (eq (getf answer :source) :session-grant))
                 (format nil "answer=~s" answer)))
  ;; A repeat approval raised inside the tool (escalation path) does not prompt.
  (let ((asked 0))
    (let ((eikonal.chat:*user-question-answerer*
            (lambda (&rest ignore)
              (declare (ignore ignore))
              (incf asked)
              nil)))
      (probe-check 'web-fetch-repeat-approval-no-prompt
                   (eq (eikonal.chat.harness::answer-approval-request
                        nil request (lambda (&rest ignore)
                                      (declare (ignore ignore))
                                      :unavailable))
                       :allowed-once)
                   (format nil "asked=~d" asked))
      (probe-check 'web-fetch-repeat-approval-asked-zero
                   (zerop asked)
                   (format nil "asked=~d" asked))))
  ;; The grant is scoped to the tool and the conversation.
  (probe-check 'web-search-still-asks-same-agent
               (eq (getf (probe-gate (probe-exec "web_search" '("queries" "x")
                                                 "call_search_1" agent))
                         :kind)
                   :ask))
  (probe-check 'web-fetch-still-asks-other-agent
               (eq (getf (probe-gate (probe-exec "web_fetch" '("url" "https://example.com")
                                                 "call_web_3" (list :agent-other)))
                         :kind)
                   :ask))
  ;; Revocation takes it back.
  (eikonal.chat.harness::revoke-session-tool-grants agent)
  (probe-check 'web-fetch-asks-after-revoke
               (eq (getf (probe-gate (probe-exec "web_fetch" '("url" "https://example.com")
                                                 "call_web_4" agent))
                         :kind)
                   :ask)))

;;; 2. Live-write grants still cover the whole live-write family.
(let* ((agent (list :agent-live))
       (request (list :agent agent :tool-name "lisp-load"
                      :call-id "call_live_1" :reason "live write")))
  (multiple-value-bind (labels question) (probe-question request)
    (declare (ignore question))
    (probe-check 'live-grant-question-offers-session-grant
                 (member "本会话内允许" labels :test #'string=)))
  (eikonal.chat.harness::grant-live-write agent)
  (probe-check 'live-grant-still-recorded
               (eikonal.chat.harness::live-write-granted-p agent))
  (probe-check 'live-grant-in-other-family-not-set
               (not (eikonal.chat.harness::session-tool-granted-p agent "web_fetch")))
  (eikonal.chat.harness::revoke-live-write agent))

;;; 2b. The global revoke command clears both kinds of session grant.
(let ((agent (list :agent-revoke-all)))
  (eikonal.chat.harness::grant-live-write agent)
  (eikonal.chat.harness::grant-session-tool agent "web_fetch")
  (eikonal.chat.harness::revoke-all-session-approvals)
  (probe-check 'revoke-all-clears-live-grant
               (not (eikonal.chat.harness::live-write-granted-p agent)))
  (probe-check 'revoke-all-clears-session-tool-grant
               (not (eikonal.chat.harness::session-tool-granted-p agent "web_fetch"))))

;;; 3. Guarded live writes keep their per-call prompt (no session option).
(let ((original (symbol-function 'eikonal.chat.harness::guarded-agent-trust-p)))
  (setf (symbol-function 'eikonal.chat.harness::guarded-agent-trust-p)
        (lambda () t))
  (unwind-protect
       (probe-check 'guarded-live-has-no-session-option
                    (not (member "本会话内允许"
                                 (probe-question
                                  (list :agent (list :agent-guarded)
                                        :tool-name "lisp-compile"
                                        :call-id "call_guarded"))
                                 :test #'string=)))
    (setf (symbol-function 'eikonal.chat.harness::guarded-agent-trust-p)
          original)))

(format t "~&@@@ SESSION-APPROVAL：检查数 = ~d，失败数 = ~d~%"
        *probe-checks* *probe-failures*)
(if (zerop *probe-failures*)
    (progn (format t "~&@@@ SESSION-APPROVAL-OK~%") (uiop:quit 0))
    (progn (format t "~&@@@ SESSION-APPROVAL-FAILED~%") (uiop:quit 1)))
