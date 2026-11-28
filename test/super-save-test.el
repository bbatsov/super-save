;;; super-save-test.el --- Tests for super-save -*- lexical-binding: t -*-

;;; Commentary:
;;
;; Buttercup test suite for super-save.
;;

;;; Code:

(require 'buttercup)
(require 'super-save)

;;; Helpers

(defmacro super-save-test-with-temp-file (&rest body)
  "Create a temp file, visit it, run BODY, then clean up."
  (declare (indent 0) (debug body))
  `(let ((temp-file (make-temp-file "super-save-test")))
     (unwind-protect
         (progn
           (find-file temp-file)
           ,@body)
       (when (get-file-buffer temp-file)
         (with-current-buffer (get-file-buffer temp-file)
           (set-buffer-modified-p nil)
           (kill-buffer)))
       (when (file-exists-p temp-file)
         (delete-file temp-file)))))

;; Batch Emacs never runs the window change functions, so the specs
;; call the handler after each change themselves.
(defmacro super-save-test-with-two-files (&rest body)
  "Visit two temp files as `buffer-a' and `buffer-b', run BODY, then clean up.
BODY starts in a single window showing `buffer-a', which the window
change handler knows as the selected buffer."
  (declare (indent 0) (debug body))
  `(let* ((file-a (make-temp-file "super-save-test-a"))
          (file-b (make-temp-file "super-save-test-b"))
          (buffer-a (find-file-noselect file-a))
          (buffer-b (find-file-noselect file-b)))
     (unwind-protect
         (save-window-excursion
           (delete-other-windows)
           (switch-to-buffer buffer-a)
           (setq super-save--selected-buffer buffer-a)
           ,@body)
       (dolist (buffer (list buffer-a buffer-b))
         (with-current-buffer buffer
           (set-buffer-modified-p nil)
           (kill-buffer)))
       (delete-file file-a)
       (delete-file file-b))))

(defun super-save-test-format ()
  "Replace the whole text and put point back, like `cider-format-buffer'."
  (let ((point (point))
        (text (buffer-string)))
    (erase-buffer)
    (insert text)
    (goto-char point)))

;;; Mode activation

(describe "super-save-mode"
  (after-each
    (super-save-mode -1))

  (it "can be enabled and disabled"
    (super-save-mode +1)
    (expect super-save-mode :to-be-truthy)
    (super-save-mode -1)
    (expect super-save-mode :not :to-be-truthy))

  (it "advises trigger commands when enabled"
    (let ((super-save-triggers '(switch-to-buffer)))
      (super-save-mode +1)
      (expect (advice-member-p #'super-save-command-advice 'switch-to-buffer)
              :to-be-truthy)))

  (it "removes advice from trigger commands when disabled"
    (let ((super-save-triggers '(switch-to-buffer)))
      (super-save-mode +1)
      (super-save-mode -1)
      (expect (advice-member-p #'super-save-command-advice 'switch-to-buffer)
              :not :to-be-truthy)))

  (it "registers window-change hooks when super-save-when-buffer-switched is t"
    (let ((super-save-when-buffer-switched t))
      (super-save-mode +1)
      (expect (memq #'super-save-window-change-handler
                    window-buffer-change-functions)
              :to-be-truthy)
      (expect (memq #'super-save-window-change-handler
                    window-selection-change-functions)
              :to-be-truthy)))

  (it "starts from the selected window's buffer when enabled"
    (let ((super-save-when-buffer-switched t)
          (super-save--selected-buffer nil))
      (with-temp-buffer
        (super-save-mode +1))
      (expect super-save--selected-buffer
              :to-be (window-buffer (selected-window)))))

  (it "does not register window-change hooks when super-save-when-buffer-switched is nil"
    (let ((super-save-when-buffer-switched nil))
      (super-save-mode +1)
      (expect (memq #'super-save-window-change-handler
                    window-buffer-change-functions)
              :not :to-be-truthy)
      (expect (memq #'super-save-window-change-handler
                    window-selection-change-functions)
              :not :to-be-truthy)))

  (it "cleans up window-change hooks when disabled"
    (let ((super-save-when-buffer-switched t))
      (super-save-mode +1))
    (super-save-mode -1)
    (expect (memq #'super-save-window-change-handler
                  window-buffer-change-functions)
            :not :to-be-truthy)
    (expect (memq #'super-save-window-change-handler
                  window-selection-change-functions)
            :not :to-be-truthy))

  (it "registers focus-change handler when super-save-when-focus-lost is t"
    (let ((super-save-when-focus-lost t))
      (super-save-mode +1)
      (expect (advice-function-member-p #'super-save-focus-change-handler
                                        after-focus-change-function)
              :to-be-truthy)))

  (it "does not register focus-change handler when super-save-when-focus-lost is nil"
    (let ((super-save-when-focus-lost nil))
      (super-save-mode +1)
      (expect (advice-function-member-p #'super-save-focus-change-handler
                                        after-focus-change-function)
              :not :to-be-truthy)))

  (it "cleans up focus-change handler when disabled"
    (let ((super-save-when-focus-lost t))
      (super-save-mode +1))
    (super-save-mode -1)
    (expect (advice-function-member-p #'super-save-focus-change-handler
                                      after-focus-change-function)
            :not :to-be-truthy))

  (it "initializes idle timer when super-save-auto-save-when-idle is t"
    (let ((super-save-auto-save-when-idle t)
          (super-save-idle-duration 10))
      (super-save-mode +1)
      (expect super-save-idle-timer :to-be-truthy)))

  (it "does not initialize idle timer when super-save-auto-save-when-idle is nil"
    (let ((super-save-auto-save-when-idle nil))
      (super-save-mode +1)
      (expect super-save-idle-timer :not :to-be-truthy)))

  (it "cancels idle timer when disabled"
    (let ((super-save-auto-save-when-idle t)
          (super-save-idle-duration 10))
      (super-save-mode +1)
      (let ((timer super-save-idle-timer))
        (super-save-mode -1)
        (expect (timer--triggered timer) :not :to-be-truthy)))))

;;; Predicates

(describe "super-save-p"
  (it "returns t for a modified file-visiting buffer"
    (super-save-test-with-temp-file
      (insert "modified")
      (expect (super-save-p) :to-be-truthy)))

  (it "returns nil for a non-file-visiting buffer"
    (with-temp-buffer
      (expect (super-save-p) :not :to-be-truthy)))

  (it "returns nil for an unmodified buffer"
    (super-save-test-with-temp-file
      (expect (super-save-p) :not :to-be-truthy)))

  (it "returns nil when buffer-file-name matches super-save-exclude"
    (super-save-test-with-temp-file
      (insert "modified")
      (let ((super-save-exclude (list (regexp-quote (file-name-nondirectory buffer-file-name)))))
        (expect (super-save-p) :not :to-be-truthy))))

  (it "returns nil when buffer exceeds super-save-max-buffer-size"
    (super-save-test-with-temp-file
      (insert "modified")
      (let ((super-save-max-buffer-size 1))
        (expect (super-save-p) :not :to-be-truthy))))

  (it "returns t when super-save-max-buffer-size is nil"
    (super-save-test-with-temp-file
      (insert "modified")
      (let ((super-save-max-buffer-size nil))
        (expect (super-save-p) :to-be-truthy))))

  (it "returns nil when file has been modified externally"
    (super-save-test-with-temp-file
      (insert "modified")
      ;; Simulate external modification by changing the file's modtime
      (let ((temp-file buffer-file-name))
        (write-region "external change" nil temp-file nil 'silent)
        (expect (super-save-p) :not :to-be-truthy))))

  (it "returns nil for a remote file when super-save-remote-files is nil"
    (super-save-test-with-temp-file
      (insert "modified")
      (let ((super-save-remote-files nil))
        (spy-on 'file-remote-p :and-return-value "/ssh:host:")
        (expect (super-save-p) :not :to-be-truthy))))

  (it "returns t for a remote file when super-save-remote-files is t"
    (super-save-test-with-temp-file
      (insert "modified")
      (let ((super-save-remote-files t))
        (spy-on 'file-remote-p :and-return-value "/ssh:host:")
        (expect (super-save-p) :to-be-truthy))))

  (it "returns nil when parent directory no longer exists"
    (let* ((temp-dir (make-temp-file "super-save-test-dir" t))
           (temp-file (expand-file-name "test.txt" temp-dir)))
      (unwind-protect
          (progn
            (write-region "content" nil temp-file)
            (find-file temp-file)
            (insert "modified")
            (delete-directory temp-dir t)
            (expect (super-save-p) :not :to-be-truthy))
        (when (get-file-buffer temp-file)
          (with-current-buffer (get-file-buffer temp-file)
            (set-buffer-modified-p nil)
            (kill-buffer)))
        (when (file-exists-p temp-dir)
          (delete-directory temp-dir t))))))

(describe "super-save-p error handling"
  (it "handles broken predicates gracefully"
    (super-save-test-with-temp-file
      (insert "modified")
      (let ((super-save-predicates
             (list (lambda () (error "Broken predicate")))))
        (expect (super-save-p) :not :to-be-truthy))))

  (it "logs a message when a predicate errors"
    (super-save-test-with-temp-file
      (insert "modified")
      (let ((super-save-predicates
             (list (lambda () (error "Broken predicate")))))
        (spy-on 'message)
        (super-save-p)
        (expect 'message :to-have-been-called)))))

;;; super-save-include-p

(describe "super-save-include-p"
  (it "returns t when no excludes are set"
    (let ((super-save-exclude nil))
      (expect (super-save-include-p "/some/file.el") :to-be-truthy)))

  (it "returns nil when filename matches an exclude pattern"
    (let ((super-save-exclude '("\\.gpg$")))
      (expect (super-save-include-p "/some/file.gpg") :not :to-be-truthy)))

  (it "returns t when filename does not match any exclude pattern"
    (let ((super-save-exclude '("\\.gpg$")))
      (expect (super-save-include-p "/some/file.el") :to-be-truthy))))

;;; Saving

(describe "super-save-command"
  (it "saves a modified file-visiting buffer"
    (super-save-test-with-temp-file
      (insert "new content")
      (super-save-command)
      (expect (buffer-modified-p) :not :to-be-truthy)))

  (it "does not save an unmodified buffer"
    (super-save-test-with-temp-file
      (spy-on 'basic-save-buffer)
      (super-save-command)
      (expect 'basic-save-buffer :not :to-have-been-called)))

  (it "saves silently when super-save-silent is t"
    (super-save-test-with-temp-file
      (insert "new content")
      (let ((super-save-silent t))
        (spy-on 'basic-save-buffer :and-call-through)
        (super-save-command)
        (expect 'basic-save-buffer :to-have-been-called)
        (expect (buffer-modified-p) :not :to-be-truthy)))))

(describe "super-save-in-progress"
  (it "is t during super-save-command"
    (super-save-test-with-temp-file
      (insert "new content")
      (let (observed-value)
        (add-hook 'before-save-hook
                  (lambda () (setq observed-value super-save-in-progress))
                  nil t)
        (super-save-command)
        (expect observed-value :to-be t))))

  (it "is nil during a normal save"
    (super-save-test-with-temp-file
      (insert "new content")
      (let (observed-value)
        (add-hook 'before-save-hook
                  (lambda () (setq observed-value super-save-in-progress))
                  nil t)
        (basic-save-buffer)
        (expect observed-value :not :to-be-truthy))))

  (it "is t during super-save-command-idle"
    (super-save-test-with-temp-file
      (insert "new content")
      (let ((super-save-auto-save-when-idle t)
            (super-save-all-buffers nil)
            observed-value)
        (add-hook 'before-save-hook
                  (lambda () (setq observed-value super-save-in-progress))
                  nil t)
        (super-save-command-idle)
        (expect observed-value :to-be t)))))

(describe "super-save-command with super-save-all-buffers"
  (it "saves all modified buffers when super-save-all-buffers is t"
    (let ((temp-file-1 (make-temp-file "super-save-test-1"))
          (temp-file-2 (make-temp-file "super-save-test-2"))
          (super-save-all-buffers t))
      (unwind-protect
          (progn
            (find-file temp-file-1)
            (insert "content 1")
            (find-file temp-file-2)
            (insert "content 2")
            (super-save-command)
            (expect (buffer-modified-p) :not :to-be-truthy)
            (with-current-buffer (get-file-buffer temp-file-1)
              (expect (buffer-modified-p) :not :to-be-truthy)))
        (dolist (f (list temp-file-1 temp-file-2))
          (when (get-file-buffer f)
            (with-current-buffer (get-file-buffer f)
              (set-buffer-modified-p nil)
              (kill-buffer)))
          (when (file-exists-p f)
            (delete-file f)))))))

(describe "super-save-command with super-save-all-buffers nil"
  (it "only saves the current buffer, not other modified buffers"
    (let ((temp-file-1 (make-temp-file "super-save-test-1"))
          (temp-file-2 (make-temp-file "super-save-test-2"))
          (super-save-all-buffers nil))
      (unwind-protect
          (progn
            (find-file temp-file-1)
            (insert "content 1")
            (find-file temp-file-2)
            (insert "content 2")
            ;; current buffer is temp-file-2
            (super-save-command)
            (expect (buffer-modified-p) :not :to-be-truthy)
            (with-current-buffer (get-file-buffer temp-file-1)
              (expect (buffer-modified-p) :to-be-truthy)))
        (dolist (f (list temp-file-1 temp-file-2))
          (when (get-file-buffer f)
            (with-current-buffer (get-file-buffer f)
              (set-buffer-modified-p nil)
              (kill-buffer)))
          (when (file-exists-p f)
            (delete-file f)))))))

;;; Idle saving

(describe "super-save-command-idle"
  (it "saves the current buffer when super-save-auto-save-when-idle is t"
    (super-save-test-with-temp-file
      (insert "new content")
      (let ((super-save-auto-save-when-idle t)
            (super-save-all-buffers nil))
        (super-save-command-idle)
        (expect (buffer-modified-p) :not :to-be-truthy))))

  (it "skips the current buffer when super-save-auto-save-when-idle is nil"
    (super-save-test-with-temp-file
      (insert "new content")
      (let ((super-save-auto-save-when-idle nil)
            (super-save-all-buffers nil))
        (super-save-command-idle)
        (expect (buffer-modified-p) :to-be-truthy))))

  (it "respects buffer-local super-save-auto-save-when-idle with super-save-all-buffers"
    (let ((temp-file-1 (make-temp-file "super-save-test-1"))
          (temp-file-2 (make-temp-file "super-save-test-2"))
          (super-save-auto-save-when-idle t)
          (super-save-all-buffers t))
      (unwind-protect
          (progn
            (find-file temp-file-1)
            (insert "content 1")
            ;; Disable idle saving for this buffer
            (setq-local super-save-auto-save-when-idle nil)
            (find-file temp-file-2)
            (insert "content 2")
            (super-save-command-idle)
            ;; temp-file-2 should be saved (idle saving enabled)
            (expect (buffer-modified-p) :not :to-be-truthy)
            ;; temp-file-1 should NOT be saved (idle saving disabled locally)
            (with-current-buffer (get-file-buffer temp-file-1)
              (expect (buffer-modified-p) :to-be-truthy)))
        (dolist (f (list temp-file-1 temp-file-2))
          (when (get-file-buffer f)
            (with-current-buffer (get-file-buffer f)
              (set-buffer-modified-p nil)
              (kill-buffer)))
          (when (file-exists-p f)
            (delete-file f)))))))

;;; Focus change handler

(describe "super-save-focus-change-handler"
  (it "saves when no frame has focus"
    (spy-on 'frame-list :and-return-value '(fake-frame))
    (spy-on 'frame-focus-state :and-return-value nil)
    (spy-on 'super-save-command)
    (super-save-focus-change-handler)
    (expect 'super-save-command :to-have-been-called))

  (it "does not save when a frame has focus"
    (spy-on 'frame-list :and-return-value '(fake-frame))
    (spy-on 'frame-focus-state :and-return-value t)
    (spy-on 'super-save-command)
    (super-save-focus-change-handler)
    (expect 'super-save-command :not :to-have-been-called)))

;;; Window change handler

(describe "super-save-window-change-handler"
  (before-each
    (spy-on 'run-at-time :and-call-fake
            (lambda (_time _repeat function &rest args)
              (apply function args))))

  (it "saves the buffer switched away from, not the one switched to"
    (super-save-test-with-two-files
      (with-current-buffer buffer-a (insert "a"))
      (with-current-buffer buffer-b (insert "b"))
      (switch-to-buffer buffer-b)
      (super-save-window-change-handler)
      (expect (buffer-modified-p buffer-a) :not :to-be-truthy)
      (expect (buffer-modified-p buffer-b) :to-be-truthy)))

  (it "saves the buffer of the window that lost the selection"
    (super-save-test-with-two-files
      (with-current-buffer buffer-a (insert "a"))
      (let ((window-b (split-window)))
        (set-window-buffer window-b buffer-b)
        (select-window window-b)
        (super-save-window-change-handler)
        (expect (buffer-modified-p buffer-a) :not :to-be-truthy))))

  (it "saves the buffer of a deleted window"
    (super-save-test-with-two-files
      (let ((window-b (split-window)))
        (set-window-buffer window-b buffer-b)
        (select-window window-b)
        (super-save-window-change-handler)
        (with-current-buffer buffer-b (insert "b"))
        (delete-window window-b)
        (super-save-window-change-handler)
        (expect (buffer-modified-p buffer-b) :not :to-be-truthy))))

  (it "does not save when another window shows the same buffer"
    (super-save-test-with-two-files
      (with-current-buffer buffer-a (insert "a"))
      (select-window (split-window))
      (super-save-window-change-handler)
      (expect 'run-at-time :not :to-have-been-called)
      (expect (buffer-modified-p buffer-a) :to-be-truthy)))

  (it "does not save when the minibuffer gets the selection"
    (super-save-test-with-two-files
      (with-current-buffer buffer-a (insert "a"))
      (select-window (minibuffer-window))
      (super-save-window-change-handler)
      (expect 'run-at-time :not :to-have-been-called)))

  (it "saves the buffer left through the minibuffer"
    (super-save-test-with-two-files
      (with-current-buffer buffer-a (insert "a"))
      (let ((window-b (split-window)))
        (set-window-buffer window-b buffer-b)
        (select-window (minibuffer-window))
        (super-save-window-change-handler)
        (expect (buffer-modified-p buffer-a) :to-be-truthy)
        (select-window window-b)
        (super-save-window-change-handler)
        (expect (buffer-modified-p buffer-a) :not :to-be-truthy))))

  (it "does not save when the minibuffer gives the selection back"
    (super-save-test-with-two-files
      (with-current-buffer buffer-a (insert "a"))
      (let ((window-a (selected-window)))
        (select-window (minibuffer-window))
        (super-save-window-change-handler)
        (select-window window-a)
        (super-save-window-change-handler)
        (expect (buffer-modified-p buffer-a) :to-be-truthy))))

  (it "saves once when both hooks run for a switch"
    (super-save-test-with-two-files
      (spy-on 'run-at-time)
      (switch-to-buffer buffer-b)
      (super-save-window-change-handler)
      (super-save-window-change-handler)
      (expect 'run-at-time :to-have-been-called-times 1)))

  (it "saves the buffer you're in when the buffer you left is gone"
    ;; like leaving an org-src buffer with C-c ', which writes the edits
    ;; back to the Org buffer and kills the org-src buffer
    (super-save-test-with-two-files
      (let ((edit-buffer (generate-new-buffer "super-save-test-edit")))
        (switch-to-buffer edit-buffer)
        (super-save-window-change-handler)
        (with-current-buffer buffer-b (insert "b"))
        (kill-buffer edit-buffer)
        (switch-to-buffer buffer-b)
        (super-save-window-change-handler)
        (expect (buffer-modified-p buffer-b) :not :to-be-truthy))))

  (it "keeps the cursor of the window you left when a formatter replaces the text"
    (super-save-test-with-two-files
      (insert "line1\nline2\n")
      (add-hook 'before-save-hook #'super-save-test-format nil t)
      (goto-char 8)
      (let ((window-a (selected-window))
            (window-b (split-window)))
        (set-window-buffer window-b buffer-b)
        (select-window window-b)
        (super-save-window-change-handler)
        (expect (buffer-modified-p buffer-a) :not :to-be-truthy)
        (expect (window-point window-a) :to-equal 8))))

  (it "keeps where C-x b takes you back to when a formatter replaces the text"
    (super-save-test-with-two-files
      (insert "line1\nline2\n")
      (add-hook 'before-save-hook #'super-save-test-format nil t)
      (goto-char 8)
      (switch-to-buffer buffer-b)
      (super-save-window-change-handler)
      (expect (buffer-modified-p buffer-a) :not :to-be-truthy)
      (switch-to-buffer buffer-a)
      (expect (point) :to-equal 8)))

  (it "does not move the cursor in the buffer you switched to"
    (super-save-test-with-two-files
      (insert "a")
      ;; like `org-edit-src-save', which moves point in the Org buffer
      (add-hook 'before-save-hook
                (lambda () (with-current-buffer buffer-b (goto-char (point-min))))
                nil t)
      (with-current-buffer buffer-b (insert "line1\nline2\n"))
      (switch-to-buffer buffer-b)
      (goto-char 8)
      (super-save-window-change-handler)
      (expect (buffer-modified-p buffer-a) :not :to-be-truthy)
      (expect (point) :to-equal 8)))

  (it "saves all modified buffers when super-save-all-buffers is t"
    (super-save-test-with-two-files
      (let ((super-save-all-buffers t))
        (with-current-buffer buffer-a (insert "a"))
        (with-current-buffer buffer-b (insert "b"))
        (switch-to-buffer buffer-b)
        (super-save-window-change-handler)
        (expect (buffer-modified-p buffer-a) :not :to-be-truthy)
        (expect (buffer-modified-p buffer-b) :not :to-be-truthy)))))

;; Batch Emacs runs the window change functions when it redisplays,
;; once `redisplay-skip-initial-frame' is off (Emacs 29 and newer).
(describe "super-save-mode with the window change functions"
  (before-each
    (spy-on 'run-at-time :and-call-fake
            (lambda (_time _repeat function &rest args)
              (apply function args))))

  (it "saves the buffer you switch away from, once"
    (assume (>= emacs-major-version 29) "Needs Emacs 29 or newer")
    (let ((redisplay-skip-initial-frame nil))
      (super-save-test-with-two-files
        (unwind-protect
            (progn
              (super-save-mode +1)
              (redisplay t)
              (insert "a")
              (spy-on 'super-save-buffer :and-call-through)
              (switch-to-buffer buffer-b)
              (redisplay t)
              (expect (buffer-modified-p buffer-a) :not :to-be-truthy)
              (expect 'super-save-buffer :to-have-been-called-times 1))
          (super-save-mode -1)))))

  (it "saves the buffer of the window you leave"
    (assume (>= emacs-major-version 29) "Needs Emacs 29 or newer")
    (let ((redisplay-skip-initial-frame nil))
      (super-save-test-with-two-files
        (unwind-protect
            (let ((window-b (split-window)))
              (set-window-buffer window-b buffer-b)
              (super-save-mode +1)
              (redisplay t)
              (insert "a")
              (select-window window-b)
              (redisplay t)
              (expect (buffer-modified-p buffer-a) :not :to-be-truthy))
          (super-save-mode -1))))))

;;; Trailing whitespace

(describe "super-save-delete-trailing-whitespace-maybe"
  (it "does nothing when super-save-delete-trailing-whitespace is nil"
    (super-save-test-with-temp-file
      (insert "hello   ")
      (let ((super-save-delete-trailing-whitespace nil))
        (super-save-delete-trailing-whitespace-maybe)
        (expect (buffer-string) :to-match "hello   "))))

  (it "deletes trailing whitespace when super-save-delete-trailing-whitespace is t"
    (super-save-test-with-temp-file
      (insert "hello   \n")
      (goto-char (point-min))
      (let ((super-save-delete-trailing-whitespace t))
        (super-save-delete-trailing-whitespace-maybe)
        (expect (buffer-string) :to-equal "hello\n"))))

  (it "preserves current line whitespace with except-current-line"
    (super-save-test-with-temp-file
      (insert "line1   \nline2   \nline3   ")
      (goto-char (point-min))
      (forward-line 1)
      (end-of-line)
      (let ((super-save-delete-trailing-whitespace 'except-current-line))
        (super-save-delete-trailing-whitespace-maybe)
        (expect (buffer-string) :to-equal "line1\nline2   \nline3")))))

;;; Special buffer detection

(describe "super-save-org-src-buffer-p"
  (it "returns nil in a regular buffer"
    (with-temp-buffer
      (expect (super-save-org-src-buffer-p) :not :to-be-truthy)))

  (it "returns t when org-src-mode is active and org-edit-src-save is available"
    (with-temp-buffer
      (setq-local org-src-mode t)
      (spy-on 'org-edit-src-save)
      (expect (super-save-org-src-buffer-p) :to-be-truthy))))

(describe "super-save-edit-indirect-buffer-p"
  (it "returns nil in a regular buffer"
    (with-temp-buffer
      (expect (super-save-edit-indirect-buffer-p) :not :to-be-truthy)))

  (it "returns t when edit-indirect--overlay is set and edit-indirect--commit is available"
    (with-temp-buffer
      (setq-local edit-indirect--overlay (make-overlay (point-min) (point-max)))
      (spy-on 'edit-indirect--commit)
      (expect (super-save-edit-indirect-buffer-p) :to-be-truthy))))

;;; super-save-test.el ends here
