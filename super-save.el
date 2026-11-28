;;; super-save.el --- Auto-save buffers, based on your activity. -*- lexical-binding: t -*-

;; Copyright © 2015-2026 Bozhidar Batsov <bozhidar@batsov.com>

;; Author: Bozhidar Batsov <bozhidar@batsov.com>
;; URL: https://github.com/bbatsov/super-save
;; Keywords: convenience
;; Version: 0.5.1
;; Package-Requires: ((emacs "27.1"))

;; This file is NOT part of GNU Emacs.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation; either version 3, or (at your option)
;; any later version.
;;
;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.
;;
;; You should have received a copy of the GNU General Public License
;; along with GNU Emacs; see the file COPYING.  If not, write to the
;; Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
;; Boston, MA 02110-1301, USA.

;;; Commentary:
;;
;; super-save auto-saves your buffers when certain events happen - e.g. you
;; switch between buffers, an Emacs frame loses focus, etc. You can think of it
;; as both something that augments and replaces the standard auto-save-mode.
;;
;;; Code:

(require 'seq)

(declare-function org-edit-src-save "org-src" ())
(declare-function edit-indirect--commit "edit-indirect" ())

(defvar super-save-in-progress nil
  "Non-nil when a super-save operation is in progress.
Save hook functions can check this variable to skip expensive
processing during automatic saves.  For example:

  (add-hook \\='before-save-hook
            (lambda ()
              (unless super-save-in-progress
                (my-expensive-formatting-function))))")

(defgroup super-save nil
  "Smart-saving of buffers."
  :group 'tools
  :group 'convenience)

(defcustom super-save-triggers nil
  "A list of commands which would trigger `super-save-command'.
With `super-save-when-buffer-switched' enabled (the default), the
window-system hooks already catch all buffer switches, so this list
defaults to nil.  You can still add commands here for triggers that
don't involve a buffer switch (e.g. `ace-window')."
  :group 'super-save
  :type '(repeat symbol)
  :package-version '(super-save . "0.1.0"))

(defcustom super-save-hook-triggers nil
  "A list of hooks which would trigger `super-save-command'.
With `super-save-when-buffer-switched' and `super-save-when-focus-lost'
enabled (the defaults), this list defaults to nil as those options cover
the common triggers."
  :group 'super-save
  :type '(repeat symbol)
  :package-version '(super-save . "0.3.0"))

(defcustom super-save-when-focus-lost t
  "Save buffers when an Emacs frame loses focus.
Uses `after-focus-change-function' to detect focus changes."
  :group 'super-save
  :type 'boolean
  :package-version '(super-save . "0.5.0"))

(defcustom super-save-when-buffer-switched t
  "Save the buffer you were in when you switch to another buffer.
That is, when the selected window shows another buffer, or another
window or frame gets selected.  Selecting the minibuffer doesn't
count, but the window you end up in after leaving it does.
Uses `window-buffer-change-functions' and
`window-selection-change-functions' to detect buffer switches.
This catches all buffer switches regardless of how they happen,
unlike `super-save-triggers' which only catches specific commands."
  :group 'super-save
  :type 'boolean
  :package-version '(super-save . "0.5.0"))

(defcustom super-save-auto-save-when-idle nil
  "Save automatically when Emacs is idle."
  :group 'super-save
  :type 'boolean
  :package-version '(super-save . "0.2.0"))

(defcustom super-save-all-buffers nil
  "Auto-save all buffers, not just the current one.

Setting this to t can be interesting when you make indirect buffer edits, like
when editing `grep' results with `occur-mode' and `occur-edit-mode', or when
running a project-wide search and replace with `project-query-replace-regexp'
and so on.  In these cases, we can indirectly edit several buffers without
actually visiting or switching to these buffers.  Hence, this option
allows you to automatically save these buffers, even when they aren't
visible in any window."
  :group 'super-save
  :type 'boolean
  :package-version '(super-save . "0.4.0"))

(defcustom super-save-idle-duration 5
  "Delay in seconds for which Emacs has to be idle before auto-saving.
See `super-save-auto-save-when-idle'."
  :group 'super-save
  :type 'integer
  :package-version '(super-save . "0.2.0"))

(defcustom super-save-remote-files t
  "Save remote files when t, ignore them otherwise."
  :group 'super-save
  :type 'boolean
  :package-version '(super-save . "0.3.0"))

(defcustom super-save-silent nil
  "Save silently, don't display any message."
  :group 'super-save
  :type 'boolean
  :package-version '(super-save . "0.4.0"))

(defcustom super-save-delete-trailing-whitespace nil
  "Controls whether to delete the trailing whitespace before saving.
Set to `except-current-line' if you want to avoid the current line."
  :group 'super-save
  :type '(choice (boolean :tag "Enable/disable deleting trailing whitespace for the whole buffer.")
          (symbol :tag "Delete trailing whitespace except the current line." except-current-line))
  :package-version '(super-save . "0.4.0"))

(defcustom super-save-exclude nil
  "A list of regexps for `buffer-file-name' excluded from super-save.
When a `buffer-file-name' matches any of the regexps it is ignored."
  :group 'super-save
  :type '(repeat (choice regexp))
  :package-version '(super-save . "0.4.0"))

(defcustom super-save-max-buffer-size nil
  "Maximal size of buffer (in characters), for which super-save works.
Exists mostly because saving constantly huge buffers can be slow in some cases.
Set to 0 or nil to disable."
  :group 'super-save
  :type 'integer
  :package-version '(super-save . "0.4.0"))

(defcustom super-save-predicates
  '((lambda () buffer-file-name)
    (lambda () (buffer-modified-p (current-buffer)))
    (lambda () (file-writable-p buffer-file-name))
    (lambda () (if (and super-save-max-buffer-size (> super-save-max-buffer-size 0))
                   (< (buffer-size) super-save-max-buffer-size)
                 t))
    (lambda ()
      (if (file-remote-p buffer-file-name) super-save-remote-files t))
    (lambda () (super-save-include-p buffer-file-name))
    (lambda () (verify-visited-file-modtime (current-buffer)))
    (lambda () (file-directory-p (file-name-directory buffer-file-name))))
  "Predicates which return nil when the buffer doesn't need to be saved.
Predicate functions don't take any arguments.  If a predicate doesn't know
whether the buffer needs to be super-saved or not, it must return t."
  :group 'super-save
  :type '(repeat function)
  :package-version '(super-save . "0.4.0"))

(defun super-save-include-p (filename)
  "Return non-nil if FILENAME doesn't match any of the `super-save-exclude'."
  (not (seq-some (lambda (regexp) (string-match-p regexp filename)) super-save-exclude)))

(defun super-save-p ()
  "Return t when current buffer should be saved, otherwise return nil.

This function relies on the variable `super-save-predicates'."
  (seq-every-p (lambda (pred)
                 (condition-case err
                     (funcall pred)
                   (error
                    (message "super-save: predicate %S failed: %S" pred err)
                    nil)))
               super-save-predicates))

(defun super-save-delete-trailing-whitespace-maybe ()
  "Delete trailing whitespace, optionally avoiding the current line.

See `super-save-delete-trailing-whitespace'."
  (cond
   ((eq super-save-delete-trailing-whitespace 'except-current-line)
    (let ((start (line-beginning-position))
          (current (point)))
      (save-excursion
        (when (< (point-min) start)
          (save-restriction
            (narrow-to-region (point-min) (1- start))
            (delete-trailing-whitespace)))
        (when (> (point-max) current)
          (save-restriction
            (narrow-to-region current (point-max))
            (delete-trailing-whitespace))))))
   (super-save-delete-trailing-whitespace
    (delete-trailing-whitespace))))

(defcustom super-save-handle-org-src t
  "Save org-src edit buffers using `org-edit-src-save'."
  :group 'super-save
  :type 'boolean
  :package-version '(super-save . "0.5.0"))

(defcustom super-save-handle-edit-indirect t
  "Save edit-indirect buffers using `edit-indirect--commit'."
  :group 'super-save
  :type 'boolean
  :package-version '(super-save . "0.5.0"))

(defun super-save-org-src-buffer-p ()
  "Return non-nil if the current buffer is an org-src edit buffer."
  (and (bound-and-true-p org-src-mode)
       (fboundp 'org-edit-src-save)))

(defun super-save-edit-indirect-buffer-p ()
  "Return non-nil if the current buffer is an edit-indirect buffer."
  (and (bound-and-true-p edit-indirect--overlay)
       (fboundp 'edit-indirect--commit)))

(defun super-save-maybe-silently (fn)
  "Call FN, suppressing messages if `super-save-silent' is non-nil."
  (if super-save-silent
      (with-temp-message ""
        (let ((inhibit-message t)
              (inhibit-redisplay t)
              (message-log-max nil))
          (funcall fn)))
    (funcall fn)))

(defun super-save-buffer (buffer)
  "Save BUFFER if needed, super-save style."
  (with-current-buffer buffer
    (cond
     ;; org-src edit buffer
     ((and super-save-handle-org-src
           (super-save-org-src-buffer-p)
           (buffer-modified-p))
      (super-save-maybe-silently #'org-edit-src-save))
     ;; edit-indirect buffer
     ((and super-save-handle-edit-indirect
           (super-save-edit-indirect-buffer-p)
           (buffer-modified-p))
      (super-save-maybe-silently #'edit-indirect--commit))
     ;; regular file buffer
     ((super-save-p)
      (super-save-delete-trailing-whitespace-maybe)
      (super-save-maybe-silently #'basic-save-buffer)))))

(defun super-save-command ()
  "Save the relevant buffers if needed.

When `super-save-all-buffers' is non-nil, save all modified buffers, else, save
only the current buffer.

Binds `super-save-in-progress' to t so that save hook functions can
detect automatic saves and skip expensive processing."
  (let ((super-save-in-progress t))
    (mapc #'super-save-buffer (if super-save-all-buffers (buffer-list) (list (current-buffer))))))

(defun super-save-command-idle ()
  "Save buffers if needed, respecting per-buffer idle save settings.

Like `super-save-command', but skips buffers where the buffer-local
value of `super-save-auto-save-when-idle' is nil.  This is the
callback used by the idle timer.

Binds `super-save-in-progress' to t so that save hook functions can
detect automatic saves and skip expensive processing."
  (let ((super-save-in-progress t)
        (buffers (if super-save-all-buffers (buffer-list) (list (current-buffer)))))
    (dolist (buf buffers)
      (when (buffer-local-value 'super-save-auto-save-when-idle buf)
        (super-save-buffer buf)))))

(defvar super-save-idle-timer)

(defun super-save-command-advice (&rest _args)
  "A simple wrapper around `super-save-command' that's advice-friendly."
  (super-save-command))

(defun super-save-advise-trigger-commands ()
  "Apply super-save advice to the commands listed in `super-save-triggers'."
  (mapc
   (lambda (command)
     (advice-add command :before #'super-save-command-advice))
   super-save-triggers))

(defun super-save-remove-advice-from-trigger-commands ()
  "Remove super-save advice from the commands listed in `super-save-triggers'."
  (mapc
   (lambda (command)
     (advice-remove command #'super-save-command-advice))
   super-save-triggers))

(defun super-save-initialize-idle-timer ()
  "Initialize super-save idle timer if `super-save-auto-save-when-idle' is true."
  (setq super-save-idle-timer
        (when super-save-auto-save-when-idle
          (run-with-idle-timer super-save-idle-duration t #'super-save-command-idle))))

(defun super-save-stop-idle-timer ()
  "Stop super-save idle timer if `super-save-idle-timer' is set."
  (when super-save-idle-timer (cancel-timer super-save-idle-timer)))

(defun super-save-focus-change-handler ()
  "Save buffers when Emacs loses focus (no frame is focused)."
  (unless (seq-some #'frame-focus-state (frame-list))
    (super-save-command)))

(defvar super-save--selected-buffer nil
  "The selected window's buffer when the window change functions last ran.")

(defun super-save-window-change-handler (&optional _frame)
  "Save the buffer you were in when you switch to another buffer.
Intended for use with `window-buffer-change-functions' and
`window-selection-change-functions'.  The minibuffer doesn't count
as a buffer you switch to.  The save happens right after the
redisplay that runs the hooks, as saving can run arbitrary code."
  (let ((window (selected-window)))
    (unless (window-minibuffer-p window)
      (let ((buffer (window-buffer window))
            (left super-save--selected-buffer))
        (unless (eq buffer left)
          (setq super-save--selected-buffer buffer)
          (when left
            (run-at-time 0 nil #'super-save--save-left-buffer left)))))))

(defun super-save--save-left-buffer (buffer)
  "Save BUFFER, which you just switched away from.
When `super-save-all-buffers' is non-nil, save all modified buffers
as well.  If BUFFER is gone, save the buffer you're in instead:
leaving an org-src or edit-indirect buffer for good kills it, and its
edits are then in the buffer you're back in."
  (let ((super-save-in-progress t)
        (window (and (buffer-live-p buffer) (get-buffer-window buffer t))))
    (cond
     ((not (buffer-live-p buffer))
      (super-save-buffer (window-buffer (selected-window))))
     ;; A `before-save-hook' function that replaces the whole text
     ;; (e.g. `cider-format-buffer') can only put point back, which
     ;; keeps the cursor in place in the selected window alone.
     ;; Selecting another window also keeps the cursor of yours where
     ;; it is, whatever the save does to its buffer.
     (window
      (with-selected-window window
        (super-save-buffer buffer)))
     (t
      (super-save--save-hidden-buffer buffer)))
    (when super-save-all-buffers
      (mapc #'super-save-buffer (buffer-list)))))

(defun super-save--save-hidden-buffer (buffer)
  "Save BUFFER, which no window shows, without moving any cursor.
Saving can move point in the buffer you're in (`org-edit-src-save'
writes the edits back to the Org buffer and moves point there).  And
a save that replaces the whole text of BUFFER moves the positions
that windows remember for it (see `window-prev-buffers'), which
`switch-to-buffer' takes you back to, to its start."
  (let* ((window (selected-window))
         (point (copy-marker (window-point window)))
         (remembered nil))
    (dolist (other (window-list-1 nil 'nomini t))
      (dolist (marker (cdr (assq buffer (window-prev-buffers other))))
        (push (cons marker (marker-position marker)) remembered)))
    (unwind-protect
        (super-save-buffer buffer)
      (when (and (window-live-p window)
                 (eq (window-buffer window) (marker-buffer point)))
        (set-window-point window point))
      (set-marker point nil)
      (when (buffer-live-p buffer)
        (with-current-buffer buffer
          (pcase-dolist (`(,marker . ,position) remembered)
            (when (and position
                       (/= position (point-min))
                       (eql (marker-position marker) (point-min)))
              (set-marker marker (min position (point-max))))))))))

(defun super-save-initialize ()
  "Setup super-save's advice and hooks."
  (super-save-advise-trigger-commands)
  (super-save-initialize-idle-timer)
  (dolist (hook super-save-hook-triggers)
    (add-hook hook #'super-save-command))
  (when super-save-when-focus-lost
    (add-function :after after-focus-change-function
                  #'super-save-focus-change-handler))
  (when super-save-when-buffer-switched
    (setq super-save--selected-buffer (window-buffer (selected-window)))
    (add-hook 'window-buffer-change-functions #'super-save-window-change-handler)
    (add-hook 'window-selection-change-functions #'super-save-window-change-handler)))

(defun super-save-stop ()
  "Cleanup super-save's advice and hooks."
  (super-save-remove-advice-from-trigger-commands)
  (super-save-stop-idle-timer)
  (dolist (hook super-save-hook-triggers)
    (remove-hook hook #'super-save-command))
  (remove-function after-focus-change-function
                   #'super-save-focus-change-handler)
  (remove-hook 'window-buffer-change-functions #'super-save-window-change-handler)
  (remove-hook 'window-selection-change-functions #'super-save-window-change-handler))

;;;###autoload
(define-minor-mode super-save-mode
  "A minor mode that saves your Emacs buffers when they lose focus."
  :lighter " super-save"
  :group 'super-save
  :global t
  (cond
   (super-save-mode (super-save-initialize))
   (t (super-save-stop))))

(provide 'super-save)
;;; super-save.el ends here
