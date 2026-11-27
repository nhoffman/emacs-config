;;; init.el --- Personal Emacs configuration -*- lexical-binding: t; -*-

;;* dependencies
;; provides string-trim
(eval-when-compile (require 'subr-x))

;;* file and path utilities
(defvar nh/icloud
  (expand-file-name "~/Library/Mobile Documents/com~apple~CloudDocs/Documents/sync")
  "Base directory for files stored in icloud")

(defvar nh/onedrive
  (expand-file-name "~/Library/CloudStorage/OneDrive-UW/emacs-sync")
  "Base directory for files stored in OneDrive")

(defun nh/path-join (&rest x)
  "Join elements of x with a path separator and apply `expand-file-name'"
  (expand-file-name
   (concat
    (mapconcat 'file-name-as-directory (seq-take x (- (length x) 1)) "")
    (elt x (- (length x) 1)))))

(defun nh/emacs-dir-path (name)
  "Return absolute path to a file in the same directory as `user-init-file'"
  (expand-file-name name user-emacs-directory))

(defun nh/safename (str)
  "Remove non-alphanum characters and downcase"
  (let ((exprs '(("^\\W+" "") ("\\W+$" "") ("\\W+" "-"))))
    (dolist (e exprs)
      (setq str (replace-regexp-in-string (nth 0 e) (nth 1 e) str)))
    (downcase str)))

(defun nh/iterm2-open-project-dir ()
  "Open the current project root in a new tab in iTerm2"
  (interactive)
  (let* ((interpreter (getenv "IT2PY"))
         (home (getenv "HOME"))
         (script
          (nh/path-join home "dotfiles" "mac" "bin" "iterm2_create_tab.py"))
         (thisdir (or (projectile-project-root) home)))
    (unless (and interpreter (file-executable-p interpreter))
      (user-error "IT2PY does not name an executable Python interpreter"))
    (unless (file-readable-p script)
      (user-error "iTerm2 helper script not found: %s" script))
    (start-process "nh-iterm2" nil interpreter script thisdir)))

;;* Package management
;; Emacs activates packages before loading init.el.  `use-package' and
;; `package-vc' are built in; :ensure installs archive packages and :vc installs
;; packages directly from their upstream repositories.
(require 'package)
(setq package-archives
      '(("ELPA" . "https://tromey.com/elpa/")
        ("gnu" . "https://elpa.gnu.org/packages/")
        ("melpa" . "https://melpa.org/packages/")
        ("melpa-stable" . "https://stable.melpa.org/packages/")))

(setq package-archive-priorities
      '(("melpa-stable" . 20)
        ("gnu" . 10)
        ("melpa" . 5)))

(setq package-native-compile t)
(setq package-menu-hide-low-priority t)

;; save customizations here instead of init.el
(setq custom-file (nh/emacs-dir-path "custom.el"))
(unless (file-exists-p custom-file)
  (write-region "" nil custom-file))
(load custom-file)

;;* startup and shutdown
(defun nh/set-default-font-verbosely (font-name)
  (interactive)
  (message (format "** setting default font to %s" font-name))
  (condition-case nil
      ;; (set-default-font font-name)
      (set-face-attribute 'default nil :font font-name)
    (error (message (format "** Error: could not set to font %s" font-name)))))

(defun nh/fix-frame (&optional frame)
  "Apply platform-specific settings."
  (interactive)
  (with-selected-frame (or frame (selected-frame))
    (set-cursor-color "red")
    (cond ((string= "ns" window-system) ;; cocoa
           (progn
             (message (format "** running %s windowing system" window-system))
             (setq mac-option-modifier 'meta)
             (setq mac-command-key-is-meta nil)
             (nh/set-default-font-verbosely "Menlo-15")
             (toggle-frame-maximized)))
          ((string= "x" window-system)
           (progn
             (message (format "** running %s windowing system" window-system))
             (set-default-font-verbosely "Liberation Mono-10")
             ;; M-w or C-w copies to system clipboard
             ;; see http://www.gnu.org/software/emacs/elisp/html_node/Window-System-Selections.html
             (setq select-enable-clipboard t)))
          (t
           (message "** running in terminal mode")))))

;; A daemon has no graphical frame while the init file is loaded.  Configure
;; each client frame when it is created instead.
(if (daemonp)
    (add-hook 'after-make-frame-functions #'nh/fix-frame)
  (nh/fix-frame))

(setq inhibit-splash-screen t)
(setq initial-scratch-message nil)
(setq require-final-newline t)
(setq delete-trailing-lines nil)
(add-hook 'before-save-hook 'delete-trailing-whitespace)
;; buffers opened from command line don't create new frame
(setq ns-pop-up-frames nil)

;; require prompt before exit on C-x C-c
(defun nh/ask-before-exit ()
  (interactive)
  (cond ((y-or-n-p "Quit? (save-buffers-kill-terminal) ")
	 (save-buffers-kill-terminal))))
(global-set-key (kbd "C-x C-c") 'nh/ask-before-exit)

;; kill buffer without asking which one by default
(global-set-key (kbd "C-x k") 'kill-current-buffer)

;;* desktop
(defvar eww-desktop-remove-duplicates)
(defvar eww-history-position)

(defun nh/eww-desktop-misc-data (save-function directory)
  "Save EWW history with a valid position and without dropping duplicates."
  ;; EWW's duplicate removal can drop the entry it then locates with `eq',
  ;; saving a nil history position.  Restoring it breaks later desktop saves.
  ;; fixes error Error running timer ‘desktop-auto-save’: (wrong-type-argument integerp nil)
  (let ((eww-desktop-remove-duplicates nil)
        (eww-history-position (or eww-history-position 0)))
    (funcall save-function directory)))

(with-eval-after-load 'eww
  (advice-add 'eww-desktop-misc-data :around #'nh/eww-desktop-misc-data))

(defun nh/desktop-save-no-p ()
  "Save desktop without prompting (replaces `desktop-save-in-desktop-dir')"
  (interactive)
  (desktop-save desktop-dirname))

(if (member "--no-desktop" command-line-args)
    (message "** desktop auto-save is disabled")
  (progn
    (message "** desktop auto-save is enabled")
    (require 'desktop)
    (desktop-save-mode 1)
    (add-hook 'auto-save-hook 'nh/desktop-save-no-p)))

;;* bookmarks
(defun nh/set-bookmark-for-function ()
  (interactive)
  (let* ((tag (read-string "project tag: "))
	 (funcname (which-function))
	 (name (format "%s %s" tag funcname)))
    (if (y-or-n-p (format "set bookmark '%s'? " name))
	(bookmark-set name))))

;;* appearance and GUI
(blink-cursor-mode 1)

(menu-bar-mode -1)   ;; hide menu bar
(tool-bar-mode -1)   ;; hide tool bar

(setq column-number-mode t)
(setq ediff-split-window-function 'split-window-horizontally)
;; prevent windows from being split vertically
(setq split-height-threshold nil)

;; File path in title bar.
(setq frame-title-format
      (list (format "%s %%S: %%j " (system-name))
            '(buffer-file-name "%f" (dired-directory dired-directory "%b"))))

;; show matching parens
(show-paren-mode 1)

(use-package rainbow-delimiters
  :ensure t
  :hook (prog-mode . rainbow-delimiters-mode))

;; use list-faces-display to show preview of all faces for the current theme
;; use M-x customize-group to modify theme elements in specific modes

(use-package ef-themes
  :ensure t)

(defvar nh/theme-dark 'ef-duo-dark)
(defvar nh/theme-light 'ef-light)

(defun nh/load-theme (theme)
  "Load THEME after disabling the other preferred theme."
  (dolist (enabled-theme (list nh/theme-light nh/theme-dark))
    (when (custom-theme-enabled-p enabled-theme)
      (disable-theme enabled-theme)))
  (load-theme theme t))

(defun nh/toggle-theme ()
  "Toggle theme between preferred light and dark themes"
  (interactive)
  (nh/load-theme
   (if (custom-theme-enabled-p nh/theme-dark)
       nh/theme-light
     nh/theme-dark)))

(nh/load-theme nh/theme-light)

(add-to-list 'display-buffer-alist
             '("\\*Warnings\\*\\'"
               (display-buffer-reuse-window display-buffer-use-some-window)))

(defun nh/close-warnings ()
  "Close *Warnings* window"
  (interactive)
  (when-let* ((warnings-window (get-buffer-window "*Warnings*")))
    (delete-window warnings-window)))

;;* execution environment
(defun nh/ssh-refresh ()
  "Reset the environment variable SSH_AUTH_SOCK"
  (interactive)
  (let
      ((ssh-auth-sock-old (getenv "SSH_AUTH_SOCK"))
       (mac-cmd "ls -t $(find /tmp/* -user $USER -name Listeners 2> /dev/null)")
       (linux-cmd "ls -t $(find /tmp/ssh-* -user $USER -name 'agent.*' 2> /dev/null)"))
    (setenv "SSH_AUTH_SOCK"
            (car (split-string
                  (shell-command-to-string
                   (if (eq system-type 'darwin) mac-cmd linux-cmd)))))
    (message
     (format "SSH_AUTH_SOCK %s --> %s"
             ssh-auth-sock-old (getenv "SSH_AUTH_SOCK")))))

(defun nh/prepend-path (path)
  "Add `path' to the beginning of $PATH unless already present."
  (interactive)
  (unless (string-match path (getenv "PATH"))
    (setenv "PATH" (concat path ":" (getenv "PATH")))))

(nh/prepend-path (nh/emacs-dir-path "bin"))
(add-to-list 'exec-path (nh/emacs-dir-path "bin"))

;;* system utility functions

(defun nh/install-dotfiles ()
  "Execute ~/dotfiles/install_dotfiles.zsh with ~/dotfiles as cwd."
  (interactive)
  (let ((default-directory (expand-file-name "~/dotfiles/")))
    (call-process (expand-file-name "install_dotfiles.zsh" default-directory)
                  nil
                  "*nh/install-dotfiles*"
                  t)))

;;* dired
(let ((ls-program (or (executable-find "gls")
                      (executable-find "ls"))))
  (setq insert-directory-program ls-program
        dired-use-ls-dired
        (and ls-program
             (eq 0 (call-process ls-program nil nil nil
                                 "--dired" "-d" ".")))))
;; dired performs file renaming using underlying version control system
(setq dired-vc-rename-file t)

;;* other settings
(put 'downcase-region 'disabled nil)
(put 'upcase-region 'disabled nil)
(put 'narrow-to-region 'disabled nil)
;; case-insensitive sort, eg in sort-lines
(setq sort-fold-case t)

;; Default 'untabify converts a tab to equivalent number of spaces
;; before deleting a single character.
(setq backward-delete-char-untabify-method "all")
(setq-default indent-tabs-mode nil)

;; Let a period followed by a single space be treated as end of sentence
(setq sentence-end-double-space nil)
;; (setq-default fill-column 80)

(setq suggest-key-bindings 4)

(setq mouse-wheel-scroll-amount '(3 ((shift) . 3))) ;; number of lines at a time
(setq mouse-wheel-progressive-speed nil) ;; don't accelerate scrolling
(setq mouse-wheel-follow-mouse 't) ;; scroll window under mouse
(setq scroll-step 1) ;; keyboard scroll one line at a time
(setq scroll-conservatively 1) ;; scroll by one line to follow cursor off screen
(setq scroll-margin 2) ;; Start scrolling when 2 lines from top/bottom

(global-set-key (kbd "<f5>") 'call-last-kbd-macro)

;;* general utilities

(defun nh/back-window ()
  "switch windows with C- and arrow keys"
  (interactive)
  (other-window -1))
(global-set-key (kbd "C-<right>") 'other-window)
(global-set-key (kbd "C-<left>") 'nh/back-window)

(defun nh/insert-date ()
  "insert today's timestamp in format '<%Y-%m-%d %a>'"
  (interactive)
  (insert (format-time-string "<%Y-%m-%d %a>")))

(defun nh/copy-buffer-file-name ()
  "Add `buffer-file-name' to `kill-ring' and echo the value to
the minibuffer"
  (interactive)
  (if buffer-file-name
      (progn
	(kill-new buffer-file-name t)
	(message buffer-file-name))
    (message "no file associated with this buffer")))

(defun nh/move-line-up ()
  (interactive)
  (transpose-lines 1)
  (previous-line 2))
(global-set-key (kbd "M-<up>") 'nh/move-line-up)

(defun nh/move-line-down ()
  (interactive)
  (next-line 1)
  (transpose-lines 1)
  (previous-line 1))
(global-set-key (kbd "M-<down>") 'nh/move-line-down)

(defun nh/transpose-buffers (arg)
  "Transpose the buffers shown in two windows."
  (interactive "p")
  (let ((selector (if (>= arg 0) 'next-window 'previous-window)))
    (while (/= arg 0)
      (let ((this-win (window-buffer))
            (next-win (window-buffer (funcall selector))))
        (set-window-buffer (selected-window) next-win)
        (set-window-buffer (funcall selector) this-win)
        (select-window (funcall selector)))
      ;; (setq arg (if (plusp arg) (1- arg) (1+ arg)))
      (setq arg (if (>= arg 0) (1- arg) (1+ arg)))
      )))
(global-set-key (kbd "C-x 4") 'nh/transpose-buffers)

(defun nh/switch-buffers-between-frames ()
  "switch-buffers-between-frames switches the buffers between the two last frames"
  (interactive)
  (let ((this-frame-buffer nil)
	(other-frame-buffer nil))
    (setq this-frame-buffer (car (frame-parameter nil 'buffer-list)))
    (other-frame 1)
    (setq other-frame-buffer (car (frame-parameter nil 'buffer-list)))
    (switch-to-buffer this-frame-buffer)
    (other-frame 1)
    (switch-to-buffer other-frame-buffer)))
(global-set-key (kbd "C-x 5") 'nh/switch-buffers-between-frames)

(defun nh/toggle-frame-split ()
  "If the frame is split vertically, split it horizontally or vice versa.
Assumes that the frame is only split into two."
  (interactive)
  (unless (= (length (window-list)) 2) (error "Can only toggle a frame split in two"))
  (let ((split-vertically-p (window-combined-p)))
    (delete-window) ; closes current window
    (if split-vertically-p
        (split-window-horizontally)
      (split-window-vertically)) ; gives us a split with the other window twice
    (switch-to-buffer nil))) ; restore the original window in this part of the frame
(global-set-key (kbd "C-x 6") 'nh/toggle-frame-split)

(defun nh/unfill-paragraph ()
  (interactive)
  (let ((fill-column (point-max)))
    (fill-paragraph nil)))
(global-set-key (kbd "M-C-q") 'nh/unfill-paragraph)

(defun nh/copy-region-or-line-other-window ()
  "Copy selected text or current line to other window"
  (interactive)
  (progn (save-excursion
           (if (region-active-p)
               (copy-region-as-kill
                (region-beginning) (region-end))
             (copy-region-as-kill
              (line-beginning-position) (+ (line-end-position) 1)))
           (other-window 1)
           (yank))
         (other-window -1)))

;; copied from https://emacs.stackexchange.com/questions/54659/how-to-delete-surrounding-brackets/54679#54679
(defun nh/delete-surround-at-point--find-brackets (pos)
  "Return a pair of buffer positions for the opening & closing bracket positions.
Or nil when nothing is found."
  (save-excursion
    (goto-char pos)
    (when
        (or
         ;; Check if we're on the opening brace.
         (when
             ;; Note that the following check for opening brace
             ;; can be skipped, however it can cause the entire buffer
             ;; to be scanned for an opening brace causing noticeable lag.
             (and
              ;; Opening brace.
              (eq (syntax-class (syntax-after pos)) 4)
              ;; Not escaped.
              (= (logand (skip-syntax-backward "/\\") 1) 0))
           (forward-char 1)
           (if (and (ignore-errors (backward-up-list 1) t) (eq (point) pos))
               t
             ;; Restore location and fall through to the next check.
             (goto-char pos)
             nil))
         ;; Check if we're on the closing or final brace.
         (ignore-errors (backward-up-list 1) t))

      ;; Upon success, return the pair as a list.
      (list (point)
            (progn
              (forward-list)
              (1- (point)))))))

(defun nh/delete-surround-at-point ()
  (interactive)
  (let ((range (nh/delete-surround-at-point--find-brackets (point))))
    (unless range
      (user-error "No surrounding brackets"))
    (pcase-let ((`(,beg ,end) range))
      ;; For user message.
      (let ((lines (count-lines beg end))
            (beg-char (char-after beg))
            (end-char (char-after end)))

        (save-excursion
          (goto-char end)
          (delete-char 1)
          (goto-char beg)
          (delete-char 1))
        (message
         "Delete surrounding \"%c%c\"%s" beg-char end-char
         (if (> lines 1)
             (format " across %d lines" lines)
           ""))))))

(defun nh/listify-region (beg end)
  "Replace words in the region with a comma-delimited list.
Whitespace separators include spaces, tabs, and newlines. Extra
whitespace is removed."
  (interactive
   (if (use-region-p)
       (list (region-beginning) (region-end))
     (user-error "No active region")))
  (let* ((text (buffer-substring-no-properties beg end))
         (words (split-string text "[ \t\n\r]+" t))
         (result (mapconcat
                  (lambda (word) (concat "'" word "'")) words ", ")))
    (delete-region beg end)
    (insert result)))

;;* spelling
(defun nh/enable-flyspell-mode ()
  "Enable `flyspell-mode' without toggling it."
  (flyspell-mode 1))

(if (executable-find "aspell")
    (use-package flyspell
      :ensure nil
      :custom
      (ispell-dictionary "en")
      (flyspell-issue-welcome-flag nil)
      :hook ((text-mode markdown-ts-mode org-mode)
             . nh/enable-flyspell-mode))
  (display-warning
   'nh/spelling
   "Aspell is not installed; Flyspell will not be enabled. Install it with
`brew install aspell`."
   :warning))

;;* init file utilities
;; TODO: refer to
(defun nh/init-file-edit ()
  "Edit `user-init-file'"
  (interactive)
  (find-file user-init-file))

(defun nh/init-file-header-occur ()
  (interactive)
  (find-file user-init-file)
  (occur "^;;\\* "))

(defun nh/init-file-use-package-occur ()
  (interactive)
  (find-file user-init-file)
  (occur "^(use-package"))

(defun nh/init-file-header-insert ()
  "insert ';;*' header"
  (interactive)
  (insert ";;*"))

(defun nh/init-file-load ()
  "Reload init file"
  (interactive)
  (load user-init-file))

;;* saving
(setq make-backup-files nil)
(global-auto-revert-mode t)
(unless (< emacs-major-version 27)
  (setq auto-revert-avoid-polling t))

;; save buffers automatically
(use-package super-save
  :ensure t
  :config
  (super-save-mode +1))

(setq undo-limit 800000)
(setq undo-strong-limit 12000000)
(setq undo-outer-limit 120000000)

;;* search and navigation (vertico, consult)

(use-package vertico
  :ensure t
  :init
  (vertico-mode)
  ;; Different scroll margin
  ;; (setq vertico-scroll-margin 0)

  ;; Show more candidates
  (setq vertico-count 20)

  ;; Grow and shrink the Vertico minibuffer
  (setq vertico-resize t)

  ;; Optionally enable cycling for `vertico-next' and `vertico-previous'.
  ;; (setq vertico-cycle t)
  )

(use-package orderless
  :ensure t
  :init
  ;; Configure a custom style dispatcher (see the Consult wiki)
  ;; (setq orderless-style-dispatchers '(+orderless-dispatch)
  ;;       orderless-component-separator #'orderless-escapable-split-on-space)
  (setq completion-styles '(orderless basic)
        completion-category-defaults nil
        completion-category-overrides '((file (styles partial-completion))))
  )

(use-package consult
  :ensure t
  ;; Replace bindings. Lazily loaded due by `use-package'.
  :bind (("C-x b" . consult-buffer)
         ("M-g M-g" . consult-goto-line)
         ("M-g g" . consult-goto-line)
         ("M-y" . consult-yank-pop))

  ;; Enable automatic preview at point in the *Completions* buffer. This is
  ;; relevant when you use the default completion UI.
  ;; :hook (completion-list-mode . consult-preview-at-point-mode)

  ;; The :init configuration is always executed (Not lazy)
  :init

  ;; Optionally configure the register formatting. This improves the register
  ;; preview for `consult-register', `consult-register-load',
  ;; `consult-register-store' and the Emacs built-ins.

  ;; (setq register-preview-delay 0.5
  ;;       register-preview-function #'consult-register-format)

  ;; Optionally tweak the register preview window.
  ;; This adds thin lines, sorting and hides the mode line of the window.
  ;; (advice-add #'register-preview :override #'consult-register-window)

  ;; Use Consult to select xref locations with preview
  (setq xref-show-xrefs-function #'consult-xref
        xref-show-definitions-function #'consult-xref)

  :config
  (consult-customize
   consult-theme :preview-key '(:debounce 0.2 any)
   consult-ripgrep consult-git-grep consult-grep
   consult-bookmark consult-recent-file consult-xref
   consult-source-bookmark consult-source-file-register
   consult-source-recent-file consult-source-project-recent-file
   ;; :preview-key (kbd "M-.")
   :preview-key '(:debounce 0.4 any))

  ;; Optionally configure the narrowing key.
  ;; Both < and C-+ work reasonably well.
  (setq consult-narrow-key "<") ;; (kbd "C-+")
  )

(use-package marginalia
  :ensure t
  ;; Either bind `marginalia-cycle' globally or only in the minibuffer
  :bind (("M-A" . marginalia-cycle)
         :map minibuffer-local-map
         ("M-A" . marginalia-cycle))
  :init (marginalia-mode))

;;* search and navigation (swiper, projectile)
(use-package swiper
  :ensure t
  :bind (("C-s" . swiper)))

(use-package projectile
  :ensure t
  :init
  ;; (setq projectile-completion-system 'ivy)
  ;; Include files excluded by .gitignore while still omitting .git itself.
  (setq projectile-git-command "git ls-files -zco")
  (setq projectile-git-fd-args
        "-H -I -0 -E .git -tf --strip-cwd-prefix -c never")
  :config
  (define-key projectile-mode-map (kbd "C-c p") 'projectile-command-map)
  (add-to-list 'projectile-globally-ignored-modes "fundamental-mode")
  (projectile-mode +1))

(use-package avy
  :ensure t
  :bind (("M-'" . avy-goto-word-1)
	 ("C-M-SPC" . avy-goto-char-timer)))

(use-package rg
  :ensure t
  :config
  (rg-enable-menu))

(when (boundp 'grep-find-ignored-directories)
  (add-to-list 'grep-find-ignored-directories ".eggs")
  (add-to-list 'grep-find-ignored-directories "src"))

;;* eglot
(defun nh/python-disable-inlay-hints ()
  "Disable Eglot inlay hints by default in Python buffers."
  (when (derived-mode-p 'python-base-mode)
    (eglot-inlay-hints-mode -1)))

(use-package eglot
  :ensure nil
  :hook
  (python-base-mode . eglot-ensure)
  (eglot-managed-mode . nh/python-disable-inlay-hints)
  :config
  (setq eldoc-echo-area-use-multiline-p nil)
  ;; Keep Basedpyright for language features; let Ruff own diagnostics.
  (add-to-list 'eglot-stay-out-of 'flymake)
  (setq-default
   eglot-workspace-configuration
   '(:basedpyright (:analysis (:typeCheckingMode "off"))))
  (add-to-list 'eglot-server-programs
               '((python-mode python-ts-mode)
                 "basedpyright-langserver" "--stdio")))

(defun nh/occur-word-or-region-at-point ()
  "Run `occur' for the active region or the word at point.
Show the results in another window."
  (interactive)
  (let ((regexp
         (if (use-region-p)
             (regexp-quote
              (buffer-substring-no-properties
               (region-beginning) (region-end)))
           (when-let* ((word (thing-at-point 'word t)))
             (concat "\\_<" (regexp-quote word) "\\_>")))))
    (unless regexp
      (user-error "No active region or word at point"))
    (occur regexp)
    (switch-to-buffer-other-window "*Occur*")))

;;* elisp
(use-package paredit
  :ensure t
  :bind
  (:map paredit-mode-map
        ("C-<left>" . nh/back-window)
        ("C-<right>" . other-window)))

;;* debugging emacs
;; (use-package explain-pause-mode
;;   :vc (:url "https://github.com/lastquestion/explain-pause-mode"
;;        :rev :newest)
;;   :config
;;   (explain-pause-mode))

;;* python

(defun nh/uv-tool-install (package)
  "Install or update PACKAGE using `uv tool install'."
  (interactive "sPackage name: ")
  (let ((buffer (generate-new-buffer (format "*uv tool install %s*" package))))
    (if (= 0 (call-process "uv" nil buffer t "tool" "install" "-U" package))
        (message "Installation complete; see %s" (buffer-name buffer))
      (switch-to-buffer buffer))))

(defun nh/python-imenu-container (node)
  "Return the syntax-tree container of Python definition NODE."
  (let ((parent (treesit-node-parent node)))
    (treesit-node-parent
     (if (and parent
              (equal (treesit-node-type parent) "decorated_definition"))
         parent
       node))))

(defun nh/python-imenu-visible-p (node)
  "Include NODE if it is a module definition or a class method."
  (let ((container (nh/python-imenu-container node)))
    (or (equal (and container (treesit-node-type container)) "module")
        (and (equal (treesit-node-type node) "function_definition")
             (equal (and container (treesit-node-type container)) "block")
             (let ((class (treesit-node-parent container)))
               (and (equal (and class (treesit-node-type class))
                           "class_definition")
                    (equal (treesit-node-type
                            (nh/python-imenu-container class))
                           "module")))))))

(defun nh/python-imenu-name (node)
  "Return the name of Python definition NODE."
  (when-let* ((name (treesit-node-child-by-field-name node "name")))
    (treesit-node-text name t)))

(defun nh/python-imenu-create-index ()
  "Index module definitions and their class methods with tree-sitter."
  (let ((treesit-primary-parser (treesit-parser-create 'python)))
    (treesit-simple-imenu)))

(defun nh/python-mode-setup ()
  "Set buffer-local defaults for Python buffers."
  (require 'eglot)
  ;; Eglot's document symbols include local variables.  Use tree-sitter's
  ;; Imenu facility with a scope predicate to exclude function-body symbols.
  (setq-local eglot-stay-out-of (cons 'imenu eglot-stay-out-of))
  (when (treesit-language-available-p 'python)
    (setq-local treesit-simple-imenu-settings
                '((nil "\\`\\(?:class\\|function\\)_definition\\'"
                       nh/python-imenu-visible-p nh/python-imenu-name))
                imenu-create-index-function #'nh/python-imenu-create-index))
  (setq-local tab-width 4
              python-indent-offset 4
              display-fill-column-indicator-column 80))

;; Run before `eglot-ensure' so Eglot leaves Python's Imenu index in place.
(add-hook 'python-base-mode-hook #'nh/python-mode-setup -20)

(use-package ruff-format
  :ensure t
  :commands (ruff-format-buffer
             ruff-format-region
             ruff-format-on-save-mode))

(use-package flymake-ruff
  :ensure t
  :hook (python-base-mode . flymake-ruff-load))

(use-package pet
  :ensure t
  :custom
  ;; Avoid slow, repeated recursive searches for optional config files;
  ;; uv projects keep pyproject.toml and .venv at or above the buffer directory.
  (pet-find-file-functions
   '(pet-find-file-from-project-root
     pet-locate-dominating-file))
  :config
  ;; Configure project-local Python executables before Eglot and Ruff start.
  (add-hook 'python-base-mode-hook #'pet-mode -10))

(use-package python
  :ensure nil
  :mode
  ("\\.wsgi\\'" . python-mode)
  ("\\.cgi\\'" . python-mode)
  ("SConstruct\\'" . python-mode)
  ("SConscript\\'" . python-mode)
  :custom
  (python-shell-interpreter "python3")
  (python-shell-interpreter-args "-i -q")
  (python-indent-guess-indent-offset t)
  (python-indent-guess-indent-offset-verbose nil)
  :hook
  (python-base-mode . flymake-mode))

(defun nh/isort-region-or-buffer ()
  "Apply PET's project-local isort to the region or buffer."
  (interactive)
  (let ((beg (if (use-region-p) (region-beginning) (point-min)))
        (end (if (use-region-p) (region-end) (point-max)))
        (isort (or (and (bound-and-true-p pet-mode)
                        (pet-executable-find "isort"))
                   (executable-find "isort"))))
    (unless isort
      (user-error "Could not find isort in the project or exec-path"))
    (shell-command-on-region
     beg end
     (format "%s -" (shell-quote-argument isort))
     (current-buffer) t "*isort errors*" t)))

;;* javascript/json
(use-package json-ts-mode
  :ensure nil
  :mode ("\\.json\\'" . json-ts-mode)
  :custom
  (json-ts-mode-indent-offset 2))

(add-hook 'js-mode-hook
          (lambda ()
            (make-local-variable 'js-indent-level)
            (setq js-indent-level 2)))

;;* ESS (R language support)

(defun nh/set-inferior-ess-r-program-name ()
  "Set `inferior-ess-r-program-name' as the absolute path to the R
interpreter. On systems using 'modules'
(http://modules.sourceforge.net/), load the R module before defining
the path."
  (interactive)
  (setq inferior-ess-r-program-name
	(string-trim
	 (shell-command-to-string
	  "which ml > /dev/null && (ml R; which R) || which R"))))

(use-package ess
  :ensure t
  :pin melpa
  :defer t
  :config
  (setq ess-S-assign "_")
  (add-hook 'ess-mode-hook
            (lambda()
              (message "** Loading ess-mode hooks")
              (ess-set-style 'GNU 'quiet)
	      (nh/set-inferior-ess-r-program-name))))

;; (use-package poly-R
;;   :ensure t)

(use-package markdown-ts-mode
  :ensure nil
  :mode ("\\.md\\'" "\\.mdx\\'" "\\.markdown\\'")
  :preface
  (defface nh/markdown-preview-code-block
    '((((background light)) (:background "gray95" :extend t))
      (((background dark)) (:background "gray20" :extend t)))
    "Face for code blocks in Markdown source and live previews.")

  (defcustom nh/markdown-live-preview-idle-delay 0.5
    "Seconds of idle time before refreshing a Markdown live preview."
    :type 'number
    :group 'markdown)

  (defvar-local nh/markdown-live-preview-timer nil)

  (defun nh/markdown-preview-render-pre (dom)
    "Render a preformatted DOM node with a shaded background."
    (let ((start (point)))
      (shr-tag-pre dom)
      (add-face-text-property
       start (point) 'nh/markdown-preview-code-block t)))

  (defun nh/markdown-live-preview-window-eww (file)
    "Preview Markdown FILE in EWW with custom code-block styling."
    (require 'shr)
    (let ((shr-external-rendering-functions
           (cons '(pre . nh/markdown-preview-render-pre)
                 shr-external-rendering-functions)))
      (markdown-live-preview-window-eww file)))

  (defun nh/markdown-display-buffer-other-window (buffer)
    "Display BUFFER in an existing other window, or split to the right."
    (display-buffer
     buffer
     '((display-buffer-reuse-window
        display-buffer-use-some-window
        display-buffer-in-direction)
       (inhibit-same-window . t)
       (direction . right))))

  (defun nh/markdown-live-preview-refresh (buffer)
    "Refresh the live preview for Markdown BUFFER."
    (when (buffer-live-p buffer)
      (with-current-buffer buffer
        (setq nh/markdown-live-preview-timer nil)
        (when (bound-and-true-p markdown-live-preview-mode)
          (markdown-live-preview-if-markdown)))))

  (defun nh/markdown-live-preview-schedule (&rest _)
    "Schedule a live preview refresh after Markdown buffer changes."
    (when (bound-and-true-p markdown-live-preview-mode)
      (when (timerp nh/markdown-live-preview-timer)
        (cancel-timer nh/markdown-live-preview-timer))
      (setq nh/markdown-live-preview-timer
            (run-with-idle-timer
             nh/markdown-live-preview-idle-delay nil
             #'nh/markdown-live-preview-refresh (current-buffer)))))

  (defun nh/markdown-live-preview-cancel-timer ()
    "Cancel the current buffer's pending live preview refresh."
    (when (timerp nh/markdown-live-preview-timer)
      (cancel-timer nh/markdown-live-preview-timer)
      (setq nh/markdown-live-preview-timer nil)))

  (defun nh/markdown-live-preview-setup ()
    "Refresh Markdown live preview after edits in the current buffer."
    (add-hook 'after-change-functions
              #'nh/markdown-live-preview-schedule nil t)
    (add-hook 'kill-buffer-hook
              #'nh/markdown-live-preview-cancel-timer nil t))
  :bind (:map markdown-ts-mode-map
              ("C-c l" . markdown-live-preview-mode)
              ;; don't redefine =M-<left>= and =M-<right>= in this mode
              ("M-<right>" . nil)
              ("M-<left>" . nil))
  :hook (markdown-ts-mode . nh/markdown-live-preview-setup)
  :custom
  (markdown-ts-default-converter '(html . pandoc))
  ;; Live preview uses markdown-mode's renderer, not the tree-sitter converter.
  (markdown-command "pandoc")
  (markdown-command-needs-filename nil)
  (markdown-live-preview-window-function
   #'nh/markdown-live-preview-window-eww)
  :config
  (require 'markdown-ts-mode-x)
  (custom-set-faces
   '(markdown-ts-code-block
     ((((background light))
       (:inherit fixed-pitch :background "gray95" :extend t))
      (((background dark))
       (:inherit fixed-pitch :background "gray20" :extend t)))))
  (with-eval-after-load 'markdown-mode
    (add-hook 'markdown-mode-hook #'nh/markdown-live-preview-setup)
    (unless (advice-member-p #'nh/markdown-display-buffer-other-window
                             'markdown-display-buffer-other-window)
      (advice-add 'markdown-display-buffer-other-window :override
                  #'nh/markdown-display-buffer-other-window))))

;; https://plantarum.ca/2021/10/03/emacs-tutorial-rmarkdown/
(use-package poly-markdown
  :ensure t
  :init (setq markdown-code-block-braces t)
  :mode (("\\.Rmd" . poly-gfm+r-mode)))

;;* org-mode
(use-package org
  :preface
  (defvar nh/org-index
    (if (file-directory-p nh/onedrive)
        (concat (file-name-as-directory nh/onedrive) "notes/index.org")
      (concat (file-name-as-directory nh/icloud) "notes/index.org"))
    "Path to primary org-mode notes file")

  ;; https://zzamboni.org/post/how-to-insert-screenshots-in-org-documents-on-macos/
  ;; requires pngpaste (install with homebrew)
  (defvar nh/org-download-image-dir "images"
    "Directory name for storing images downloaded by `org-download'")

  (defun nh/org-show-todos-move-down ()
    "Show TODOs in main notes file"
    (interactive)
    (find-file nh/org-index)
    (org-show-todo-tree nil)
    (end-of-buffer))

  (defun nh/org-download-add-caption (link)
    "Annotate link with caption, enter RET for no output"
    (interactive)
    (let ((caption (read-string "Caption: ")))
      (if (> (length caption) 0) (format "#+CAPTION: %s" caption))))

  (defun nh/org-open-org-download-dir ()
    (interactive)
    (let* ((buffer-file-dir (file-name-directory buffer-file-name))
           (image-dir (concat buffer-file-dir nh/org-download-image-dir)))
      (if (file-directory-p image-dir)
          (browse-url-of-file image-dir)
        (warn (format "Directory %s does not exist" image-dir)))))

  ;; https://emacs.stackexchange.com/questions/3981/how-to-copy-links-out-of-org-mode
  (defun nh/org-link-at-point ()
    "Return absolute path of link at point"
    (let* ((link (org-element-lineage (org-element-context) '(link) t))
           (type (org-element-property :type link))
           (url (org-element-property :path link)))
      (if (equal type "file")
          (file-truename url)
        (error (format "%s is not a regular file" link)))))

  (defun nh/org-link-file-delete ()
    "Remove link and delete the associated file"
    (interactive)
    (let ((link (nh/org-link-at-point)))
      (if (y-or-n-p (format "Delete %s?" link))
          (progn
            (delete-file link)
            (if (org-in-regexp org-link-bracket-re 1)
                (save-excursion
                  (apply 'delete-region (list (match-beginning 0) (match-end 0)))
                  ))))))

  (defun nh/org-babel-tangle-block()
    "Tangle only the block at point"
    (interactive)
    (let ((current-prefix-arg '(4)))
      (call-interactively 'org-babel-tangle)))

  (defun nh/org-add-entry (&optional filename time-format)
    "Add an entry to an org-file with today's timestamp."
    (interactive)
    (find-file (or filename buffer-file-name))
    (end-of-buffer)
    (delete-blank-lines)
    (insert (format-time-string (or time-format "\n* <%Y-%m-%d %a> "))))

  (defun nh/org-add-entry-to-index ()
    (interactive)
    (nh/org-add-entry nh/org-index))

  (defun nh/org-find-index ()
    (interactive)
    (find-file nh/org-index))

  (defun nh/org-add-journal-entry-to-index ()
    (interactive)
    (nh/org-find-index)
    (end-of-buffer)
    (delete-blank-lines)
    (yas-expand-snippet (yas-lookup-snippet "journal-entry")))

  (defun nh/org-table-copy-cell ()
    "Copy org-table cell at point to the kill-ring."
    (interactive)
    (kill-new (string-trim (org-table-get-field)) t))

  (defun nh/org-get-current-heading ()
    "Return the text of the current heading"
    (let ((el (org-element-at-point)))
      (when (eq (car el) 'headline)
        (org-element-property :raw-value el))))

  (defun nh/org-get-current-section ()
    "Return the contents of the current Org section as a string."
    (let ((el (org-element-at-point)))
      (when (eq (car el) 'headline)
        (buffer-substring-no-properties
         (org-element-property :begin el)
         (org-element-property :end el)))))

  (defun nh/org-element-as-docx ()
    "Export the contents of the element at point to a file and
convert to .docx with pandoc"
    (interactive)
    (unless (executable-find "pandoc")
      (user-error "pandoc is not installed or not on exec-path"))
    (let* ((title (nh/org-get-current-heading))
           (body (nh/org-get-current-section))
           (fname (nh/safename title))
           (basedir
            (expand-file-name
	     (read-directory-name
	      "Output directory: " "~/Downloads")))
           (orgfile (make-temp-file fname nil ".org"))
           (docx (concat (nh/path-join basedir fname) ".docx"))
           (output-buffer (get-buffer-create "*nh-pandoc*"))
           succeeded)
      (unwind-protect
          (progn
            (write-region body nil orgfile)
            (with-current-buffer output-buffer
              (erase-buffer))
            (let ((status (call-process "pandoc" nil output-buffer nil
                                        orgfile "-o" docx)))
              (unless (and (integerp status) (zerop status))
                (display-buffer output-buffer)
                (user-error "pandoc failed with status %s; see %s"
                            status (buffer-name output-buffer))))
            (setq succeeded t)
            (when (y-or-n-p "open file?")
              (browse-url-of-file docx))
            (message "wrote %s" docx))
        (when (file-exists-p orgfile)
          (delete-file orgfile))
        (when (and succeeded (buffer-live-p output-buffer))
          (kill-buffer output-buffer)))))

  (defun nh/org-mode-hooks ()
    (visual-line-mode)
    (yas-minor-mode t))

  (defun nh/org-mode-add-tag ()
    "Add a tag to the current headline"
    (interactive)
    (end-of-line)
    (delete-horizontal-space)
    (insert
     (format " :%s:" (completing-read "Tag: " (nh/org-mode-list-tags)))))

  (defun nh/org-mode-list-tags ()
    (let ((all-tags '()))
      (org-map-entries
       (lambda ()
         (let ((tag-string (car (last (org-heading-components)))))
           (when tag-string
             (setq all-tags
                   (append all-tags (split-string tag-string ":" t))))))
       t nil)
      (delq nil (delete-dups all-tags))))

  (defun nh/org-get-matching-sections (keyword &optional file)
    "Search for KEYWORD in org FILE and return top-level sections containing matches. If FILE is nil, search current buffer."
    (interactive "sKeyword: ")
    (let ((sections '())
          (case-fold-search t))
      (save-excursion
        (when file
          (find-file file))
        (goto-char (point-min))
        ;; Find each top-level heading
        (while (re-search-forward "^\\* " nil t)
          (let* ((section-start (line-beginning-position))
                 (section-end (save-excursion
                                (if (re-search-forward "^\\* " nil t)
                                    (line-beginning-position)
                                  (point-max))))
                 (section-text (buffer-substring-no-properties
                                section-start section-end))
                 (heading (save-excursion
                            (goto-char section-start)
                            (buffer-substring-no-properties
                             (point) (line-end-position)))))
            ;; Check if keyword exists in this section
            (when (string-match-p (regexp-quote keyword) section-text)
              (push (cons heading section-text) sections)))))
      (reverse sections)))

  (defun nh/org-search-notes (keyword)
    "Search for KEYWORD in nh/org-index file and insert results at end of buffer."
    (interactive "sSearch notes for: ")
    (let ((results (nh/org-get-matching-sections keyword nh/org-index)))
      (save-excursion
        (goto-char (point-max))
        (if results
            (dolist (result results)
              (insert (format "\n%s\n" (cdr result))))
          (insert (format "\n\n;; No results found for '%s'\n" keyword))))))

  (defun nh/org-todo-list-move-to-end (&rest _args)
    "Move to the bottom of the page after entering `org-todo-list'."
    (end-of-buffer)
    (recenter-top-bottom))

  (unless (advice-member-p #'nh/org-todo-list-move-to-end 'org-todo-list)
    (advice-add 'org-todo-list :after #'nh/org-todo-list-move-to-end))

  (defun nh/org-download-before-screenshot (&rest _args)
    "Prepare point for a screenshot and ensure pngpaste is available."
    (if (executable-find "pngpaste")
        (progn
          (delete-blank-lines)
          (org-delete-backward-char 1))
      (user-error "pngpaste is not installed")))

  (unless (advice-member-p #'nh/org-download-before-screenshot
                           'org-download-screenshot)
    (advice-add 'org-download-screenshot :before
                #'nh/org-download-before-screenshot))

  :mode
  ("\\.org\\'" . org-mode)
  ("\\.org\\.txt\\'" . org-mode)
  :bind
  (:map org-mode-map
        ("M-<right>" . forward-word)
        ("M-<left>" . backward-word)
        ("M-S-<right>" . org-do-demote)
        ("M-S-<left>" . org-do-promote)
        ("C-c C-v" . verb-command-map))
  :config
  (setq org-agenda-files `(,nh/org-index))
  (setq org-src-fontify-natively t)
  (setq org-edit-src-content-indentation 0)
  (setq org-adapt-indentation nil)  ;; headlines are flush left
  (setq org-babel-python-command "python3")
  (setq org-not-done-regexp "TODO|WAITING")
  (setq org-image-actual-width nil)
  (org-babel-do-load-languages
   'org-babel-load-languages
   '((R . t)
     (latex . t)
     (python . t)
     (sql . t)
     (sqlite . t)
     (emacs-lisp . t)
     (dot . t)
     (verb . t)
     (shell . t)
     (mermaid . t)))
  ;; org-open-at-point uses system app for png
  (add-to-list 'org-file-apps '("\\.png\\'" . system))
  ;; (ad-activate 'org-todo-list)
  ;; (ad-activate 'org-download-screenshot)
  :hook
  (org-mode . nh/org-mode-hooks))

;;* org-mode helper packages
(use-package ox-minutes
  :ensure t
  :after (org))

(use-package org-re-reveal
  :ensure t
  :after (org))

(use-package verb
  :ensure t
  :pin melpa
  :after (org))

(use-package org-download
  :ensure t
  :after org
  :defer nil
  :custom
  (org-download-method 'directory)
  (org-download-image-dir nh/org-download-image-dir)
  (org-download-heading-lvl nil)
  (org-download-timestamp "%Y-%m-%d-%H%M%S_")
  (org-image-actual-width 600)
  (org-download-screenshot-method (format "%s %%s" (executable-find "pngpaste")))
  ;; (org-download-annotate-function 'nh/org-download-add-caption)
  (org-download-annotate-function (lambda (link) ""))
  :config
  (require 'org-download))

(use-package ob-mermaid
  :preface
  ;; ensure that images are displayed
  (defun nh/org-babel-display-inline-images (&rest _args)
    "Redisplay inline images after executing an Org source block."
    (org-display-inline-images nil t (point) (point-max)))

  (unless (advice-member-p #'nh/org-babel-display-inline-images
                           'org-babel-execute-src-block)
    (advice-add 'org-babel-execute-src-block :after
                #'nh/org-babel-display-inline-images))
  :ensure t
  :after org)

;;* quarto-mode

(use-package quarto-mode
  :ensure t
  :mode (("\\.Rmd" . poly-quarto-mode))
  :config
  ;; Quarto's default hook uses `setq'; keep its renderer buffer-local so
  ;; opening a Quarto file cannot redirect ordinary Markdown previews.
  (make-variable-buffer-local 'markdown-command)
  (make-variable-buffer-local 'markdown-command-needs-filename))

;;* sh-mode

(add-to-list 'auto-mode-alist '("\\.zsh\\'" . sh-mode))
(add-to-list 'auto-mode-alist '("\\.bash\\'" . sh-mode))

(use-package flymake-shellcheck
  :ensure t
  :commands flymake-shellcheck-load
  :hook (sh-mode . flymake-shellcheck-load))

;;* rst-mode
(add-hook 'rst-mode-hook
          (lambda ()
            (message "Loading rst-mode hooks")
            (define-key rst-mode-map (kbd "C-c C-a") 'rst-adjust)))

;;* mermaid-mode

;; https://github.com/abrochard/mermaid-mode
;; available tags for dockerized mermaid cli:
;; https://github.com/mermaid-js/mermaid-cli/pkgs/container/mermaid-cli%2Fmermaid-cli/versions?filters%5Bversion_type%5D=tagged

(use-package mermaid-mode
  :ensure t
  :mode (("\\.mmd" . mermaid-mode)
         ("\\.mermaid" . mermaid-mode))
  :config
  (setq mermaid-mmdc-location "/opt/homebrew/bin/mmdc")
  (setq mermaid-flags "")
  ;; (setq mermaid-mmdc-location "docker")
  ;; (setq mermaid-flags
  ;;       (concat (format "run -u %s " (user-real-uid))
  ;;               "-v /tmp:/tmp "
  ;;               "ghcr.io/mermaid-js/mermaid-cli/mermaid-cli:latest"))
  )

;;* sql-mode

(use-package sql-indent
  :ensure t
  :hook (sql-mode . sqlind-minor-mode)
  :after sql
  :config
  (setq sql-indent-offset 2))

;;* csv-mode
(use-package csv-mode
  :ensure t
  :mode (("\\.[Cc][Ss][Vv]\\'" . csv-mode)
         ("\\.tsv\\'" . tsv-mode)))

;;* tramp
(use-package tramp-theme
  :ensure t
  :defer t)

;;* misc packages
(use-package yasnippet
  :ensure t
  :init
  (add-hook 'after-save-hook
            (lambda ()
              (when (eql major-mode 'snippet-mode)
                (yas-reload-all))))
  :config (yas-global-mode t)
  :mode ("\\.yasnippet" . snippet-mode))

(use-package magit
  :ensure t
  :commands magit-status
  :custom
  (magit-display-buffer-function
   #'magit-display-buffer-same-window-except-diff-v1)
  :bind
  (:map magit-diff-section-map
        ("RET" . magit-diff-visit-file-other-window)))

(use-package difftastic
  :ensure t
  :after magit
  :custom
  ;; always use the full window width
  (difftastic-requested-window-width-function
   #'difftastic-rerun-requested-window-width)
  ;; M-d replaces the Magit window instead of creating a split
  (difftastic-display-buffer-function
   (lambda (buffer _requested-width)
     (pop-to-buffer-same-window buffer)))
  :bind
  (:map difftastic-mode-map
        ("M-RET" . difftastic-diff-visit-file-other-window)))

(use-package difftastic-bindings
  :ensure difftastic
  :config
  (difftastic-bindings-mode 1))

(use-package git-timemachine
  :ensure t
  :commands (git-timemachine
             git-timemachine-toggle
             git-timemachine-switch-branch))

(use-package smart-mode-line
  :ensure t
  :config
  (setq sml/no-confirm-load-theme t)
  (setq sml/theme nil)
  (setq sml/name-width 30)
  (setq sml/time-format "%H:%M")
  (sml/setup))

(use-package tex-mode
  :ensure auctex
  :defer t)

(use-package groovy-mode
  :ensure t
  :pin melpa
  :mode ("\\.nf" . groovy-mode))

(use-package discover
  :ensure t
  :config
  (global-discover-mode 1))

;; shows list of options following prefix command
(use-package which-key
  :ensure t
  :config (which-key-mode))

(use-package yaml-ts-mode
  :ensure nil
  :mode ("\\.\\(e?ya?\\|ra\\)ml\\'" . yaml-ts-mode))

(use-package jinja2-mode
  :ensure t
  :mode "\\.jinja2\\'")

(use-package dockerfile-ts-mode
  :ensure nil
  :mode ("Dockerfile" . dockerfile-ts-mode))

(use-package yagist
  :ensure t
  :commands (yagist-region-or-buffer
             yagist-region-or-buffer-private
             yagist-list))

(use-package expand-region
  :ensure t
  :bind (("C-=" . er/expand-region)
	 ("C--" . er/contract-region)
	 ("C-M-." . hydra-expand-region/body)))

;; https://github.com/anki-editor/anki-editor
(use-package anki-editor
  :preface
  (defun nh/anki-qa-to-note (start end)
    (interactive "r")
    (shell-command-on-region start end "~/.emacs.d/bin/anki-qa-to-note.py" t t))
  :defer t
  :vc (:url "https://github.com/anki-editor/anki-editor"
            :rev :newest))

;;* OpenAI tools

(defun nh/get-auth-password (host)
  "Return the first password registered for HOST in `auth-sources'."
  (require 'auth-source)
  (auth-source-pick-first-password :host host))

(defvar nh/gptel-chats
  (nh/path-join nh/onedrive "gptel-chats"))

(defvar nh/gptel-buffer-name "gptel")

(use-package gptel
  :vc (:url "https://github.com/karthink/gptel"
            :rev :newest)
  :bind (("C-c C-g" . gptel-menu)
         ("C-c C-r" . gptel-rewrite))
  :preface
  (defun nh/gptel-new-chat (title)
    (interactive "sTitle: ")
    (let* ((date (format-time-string "%Y-%m-%d"))
           (fname (format "%s-%s.org" date (nh/safename title)))
           (path (nh/path-join nh/gptel-chats fname)))
      (make-directory nh/gptel-chats t)
      (find-file path)
      (gptel-mode)
      (yas-expand-snippet (yas-lookup-snippet "gptel-preamble"))))

  (defun nh/gptel-save-chat (title)
    "Save an in-progress chat buffer to `nh/gptel-chats'"
    (interactive "sTitle: ")
    (let* ((date (format-time-string "%Y-%m-%d"))
           (fname (format "%s-%s.org" date (nh/safename title)))
           (path (nh/path-join nh/gptel-chats fname)))
      (write-region (point-min) (point-max) path)
      (kill-buffer (current-buffer))
      (find-file path)
      (gptel-mode)
      ))

  ;; TODO: figure out how to force completing-read to respect the sort
  ;; order
  (defun nh/gptel-open-chat ()
    (interactive)
    (let ((chat (completing-read
                 "select a chat: "
                 (cl-sort
                  (directory-files nh/gptel-chats nil ".org$" nil)
                  'string-greaterp :key 'downcase))))
      (find-file (nh/path-join nh/gptel-chats chat))
      (gptel-mode)))

  (defun nh/gptel-kill-all-gptel-buffers ()
    (interactive)
    (if (y-or-n-p "Kill all ChatGPT buffers")
        (kill-matching-buffers
         (format "^\\*%s" nh/gptel-buffer-name) nil t)))

  :config
  (setq-default gptel-default-mode 'org-mode)
  (setq-default gptel-api-key
                (lambda () (nh/get-auth-password "api.openai.com")))
  (setq-default gptel-track-media t)
  ;; replace default programming directive in gptel-rewrite
  (setf (alist-get 'programming gptel-directives)
        "You are a careful programmer. Provide code only with no markdown or code fences.")

  (gptel-make-anthropic "Claude"
    :stream t
    :key (lambda () (nh/get-auth-password "api.anthropic.com"))
    :models '("claude-3-5-sonnet-20241022"
              "claude-3-7-sonnet-20250219"))

  (gptel-make-ollama "Ollama"
    :host "localhost:11434"
    :stream t
    :models '("llama3:latest"
              "mistral:latest"
              "llama3:8b-instruct-q8_0"
              "llama3:70b-instruct-q8_0"))

  (gptel-make-openai "Groq"
    :host "api.groq.com"
    :endpoint "/openai/v1/chat/completions"
    :stream t
    :key (lambda () (nh/get-auth-password "api.groq.com"))
    :models '("llama3-70b-8192" "llama3-8b-8192" "mixtral-8x7b-32768"))

  (gptel-make-openai "litellm"
    :host "litellm.dlmp.uw.edu"
    :stream t
    :key (lambda () (nh/get-auth-password "litellm.dlmp.uw.edu"))
    :models '(
              "gpt-6-luna"
              "gpt-6.1-terra"
              "gpt-6.1-sol"
              "gpt-6-astra"
              "claude-haiku-5-5"
              "claude-sonnet-5-5"
              "claude-opus-5-5"
              ))

  (gptel-make-openai "litellm-dev"
    :host "litellm.dlmp-dev.uw.edu"
    :stream t
    :key (lambda () (nh/get-auth-password "litellm.dlmp-dev.uw.edu"))
    :models '(
              "claude-opus-4-5-20251101-v1"
              "claude-sonnet-4-5-20250929-v1"
              "claude-haiku-4-5-20251001-v1"
              ))
  ;; set default model and backend
  (setq gptel-backend (cdr (assoc "litellm" gptel--known-backends)))
  (setq gptel-model 'gpt-6.1-terra))

;;* transient

;; required for copilot
(use-package transient
  :ensure t
  :bind (("C-\\" . nh/transient-launcher))
  :config
  (transient-define-prefix nh/transient-launcher ()
    "Open the main command launcher."
    [["Notes & Org"
      ("a" "Anki editor" hydra-anki-editor/body)
      ("b" "Bookmarks" hydra-bookmarks/body)
      ("d" "Insert date" nh/insert-date)
      ("J" "Add journal entry to index" nh/org-add-journal-entry-to-index)
      ("l" "Org links" hydra-org-links/body)
      ("n" "Find index" nh/org-find-index)
      ("N" "Add entry to index" nh/org-add-entry-to-index)
      ("o" "Org navigation" hydra-org-navigation/body)
      ("t" "Show TODOs" nh/org-show-todos-move-down)]
     ["Development & AI"
      ("e" "Eglot" hydra-eglot/body)
      ("g" "GPTel" hydra-gptel/body)
      ("p" "Python" hydra-python/body)
      ("y" "Yasnippet" hydra-yasnippet/body)
      ("(" "Paredit" hydra-paredit/body)
      ("." "Flymake" hydra-flymake/body)]
     ["Search and Editing"
      ("B" "Copy buffer file name" nh/copy-buffer-file-name)
      ("j" "Imenu" consult-imenu)
      ("C-o" "Copy to other window" nh/copy-region-or-line-other-window)
      ("O" "Occur word or region" nh/occur-word-or-region-at-point)
      ("r" "Replace string" replace-string)
      ("R" "Ripgrep menu" rg-menu)
      ("u" "Untabify" untabify)]
     ["Projects & Tools"
      ("D" "Open project in iTerm2" nh/iterm2-open-project-dir)
      ("i" "Init file" hydra-init-file/body)
      ("m" "Magit status" magit-status)
      ("P" "List packages" package-list-packages)
      ("s" "Refresh SSH" nh/ssh-refresh)]
     ["Display & Session"
      ("c" "Toggle theme" nh/toggle-theme)
      ("f" "Fix frame" nh/fix-frame)
      ("k" "Save and quit Emacs" save-buffers-kill-emacs)
      ("M" "Toggle mode" hydra-toggle-mode/body)
      ("|" "Fill column indicator" display-fill-column-indicator-mode)
      ("T" "Transpose buffers" nh/transpose-buffers)
      ("w" "Close warnings" nh/close-warnings)
      ("RET" "Quit" transient-quit-one)]]))

;;* GitHub copilot

;; https://github.com/copilot-emacs/copilot.el
(use-package copilot
  :preface
  (transient-define-prefix nh/copilot-menu ()
    "copilot Menu"
    [["Completions"
      ("TAB" "accept completion" copilot-accept-completion)
      ("c" "complete at point" copilot-complete :transient t)
      ("<right>" "next completion" copilot-next-completion :transient t)
      ("<left>" "previous completion" copilot-previous-completion :transient t)
      ("w" "accept word" copilot-accept-completion-by-word :transient t)
      ("l" "accept line" copilot-accept-completion-by-line :transient t)
      ("x" "clear overlay" copilot-clear-overlay)
      ]
     ["Mode actions"
      ("m" "copilot mode" copilot-mode)
      ("L" "log in" copilot-login)
      ("X" "log out" copilot-logout)
      ]])
  (defun nh/copilot-tab ()
    "Complete with copilot if a completion is
available. Otherwise will try normal tab-indent."
    (interactive)
    (or (copilot-accept-completion)
        (indent-for-tab-command)))
  :vc (:url "https://github.com/zerolfx/copilot.el"
       :rev :newest)
  :config (add-to-list 'copilot-indentation-alist
                       '(sql-mode sql-indent-offset))
  :hook (python-mode
         elisp-mode
         css-mode
         mhtml-mode
         html-mode
         dockerfile-ts-mode
         sql-mode)
  :bind (("M-`" . (lambda () (interactive) (copilot-complete) (nh/copilot-menu)))
         :map copilot-mode-map
         ("M-TAB" . #'nh/copilot-tab))
  :after transient)

;;* ielm
;; ielm is an elisp REPL. Open a new repl with "M-x ielm"

;; adapted from https://www.n16f.net/blog/making-ielm-more-comfortable/
(use-package ielm
  :preface
  (defun nh/ielm-init-history ()
    (let ((path (expand-file-name "ielm/history" user-emacs-directory)))
      (make-directory (file-name-directory path) t)
      (setq-local comint-input-ring-file-name path))
    (setq-local comint-input-ring-size 10000)
    (setq-local comint-input-ignoredups t)
    (comint-read-input-ring))

  (defun nh/ielm-write-history (&rest _args)
    (with-file-modes #o600
      (comint-write-input-ring)))
  :config
  (unless (advice-member-p #'nh/ielm-write-history 'ielm-send-input)
    (advice-add 'ielm-send-input :after #'nh/ielm-write-history))
  :hook
  (ielm-mode . eldoc-mode)
  (ielm-mode . nh/ielm-init-history)
  :bind (("C-r" . consult-history)))

;;* hydra
(use-package hydra
  :ensure t
  :config

  (defhydra hydra-init-file (:color blue :columns 4 :post (redraw-display))
    "hydra-init-file"
    ("RET" redraw-display "<quit>")
    ("C-g" redraw-display "<quit>")
    ("i" nh/init-file-edit "edit init file")
    ("l" nh/init-file-load "reload init file")
    ("h" nh/init-file-header-occur "occur headers")
    ("H" nh/init-file-header-insert "insert header")
    ("u" nh/init-file-use-package-occur "occur use-package declarations"))

  ;; https://www.gnu.org/software/emacs/manual/html_node/emacs/Bookmarks.html
  (defhydra hydra-bookmarks (:color blue :columns 4 :post (redraw-display))
    "hydra-bookmarks"
    ("RET" redraw-display "<quit>")
    ("C-g" redraw-display "<quit>")
    ("l" list-bookmarks "list bookmarks")
    ("j" bookmark-jump "jump to bookmark")
    ("s" bookmark-set "set bookmark")
    ("d" bookmark-delete "delete bookmark")
    ("f" nh/set-bookmark-for-function "bookmark this function"))

  (defhydra hydra-toggle-mode (:color blue :columns 4 :post (redraw-display))
    "hydra-toggle-mode"
    ("RET" redraw-display "<quit>")
    ("c" csv-mode "csv-mode")
    ("e" emacs-lisp-mode "emacs-lisp-mode")
    ("h" html-mode "html-mode")
    ("g" groovy-mode "groovy-mode")
    ("j" jinja2-mode "jinja2-mode")
    ("k" markdown-ts-mode "markdown-ts-mode")
    ("l" display-line-numbers-mode "display-line-numbers-mode")
    ("m" moinmoin-mode "moinmoin-mode")
    ("o" org-mode "org-mode")
    ("O" outline-minor-mode "outline-minor-mode")
    ("p" python-ts-mode "python-ts-mode")
    ("P" paredit-mode "paredit-mode")
    ("r" R-mode "R-mode")
    ("s" sql-mode "sql-mode")
    ("S" bash-ts-mode "bash-ts-mode")
    ("t" text-mode "text-mode")
    ("v" visual-line-mode "visual-line-mode")
    ("w" web-mode "web-mode")
    ("y" yaml-ts-mode "yaml-ts-mode"))

  (defhydra hydra-org-navigation
    (:exit nil :foreign-keys warn :columns 4 :post (redraw-display))
    "hydra-org-navigation"
    ("RET" nil "<quit>")
    ("a" nh/org-mode-add-tag "nh/org-mode-add-tag" :color blue)
    ("b" nh/org-babel-tangle-block "nh/org-babel-tangle-block" :color blue)
    ("c" nh/org-table-copy-cell "nh/org-table-copy-cell" :color blue)
    ("e" (org-insert-structure-template "example")
     "add example block" :color blue)
    ("i" org-previous-item "org-previous-item")
    ("k" org-next-item "org-next-item")
    ("l" org-tags-view "org-tags-view" :color blue)
    ("<right>" org-next-block "org-next-block")
    ("<left>" org-previous-block "org-previous-block")
    ("<down>" outline-next-visible-heading "outline-next-visible-heading")
    ("<up>" outline-previous-visible-heading "outline-previous-visible-heading")
    ("o" consult-outline "consult-outline" :color blue)
    ("t" nh/org-show-todos-move-down "show todos" :color blue)
    ("S-<down>" org-forward-paragraph "org-forward-paragraph")
    ("S-<up>" org-backward-paragraph "org-backward-paragraph")
    ("s" (org-insert-structure-template "src") "add src block" :color blue)
    ("w" nh/org-element-as-docx "nh/org-element-as-docx" :color blue)
    ("q" nil "<quit>"))

  (defhydra hydra-org-links
    (:exit t :foreign-keys warn :columns 4 :post (redraw-display))
    "hydra-org-links"
    ("RET" nil "<quit>")
    ("d" nh/org-open-org-download-dir "nh/org-open-org-download-dir")
    ("i" org-download-screenshot "insert screenshot from clipboard")
    ("t" org-toggle-inline-images "org-toggle-inline-images")
    ("n" nh/org-add-entry "nh/org-add-entry")
    ("o" org-open-at-point "org-open-at-point (also C-l C-o)")
    ("x" nh/org-link-file-delete "delete linked file"))

  (defhydra hydra-python (:color blue :columns 4 :post (redraw-display))
    "Python"
    ("RET" redraw-display "<quit>")
    ("a" eglot-code-actions "code actions")
    ("b" xref-go-back "go back")
    ("d" xref-find-definitions "definition")
    ("e" eglot "start Eglot")
    ("f" xref-find-references "references")
    ("h" eglot-inlay-hints-mode "toggle type hints")
    ("i" nh/isort-region-or-buffer "sort imports")
    ("I" nh/uv-tool-install "install uv tool")
    ("j" consult-imenu "symbols in file")
    ("n" eglot-rename "rename")
    ("r" ruff-format-region "format region")
    ("R" ruff-format-buffer "format buffer")
    ("s" xref-find-apropos "symbols in project")
    ("v" pet-verify-setup "verify environment")
    ("V" pet-mode "toggle PET"))

  (defhydra hydra-yasnippet (:color blue :columns 4 :post (redraw-display))
    "hydra-yasnippet"
    ("RET" redraw-display "<quit>")
    ("i" yas-insert-snippet "yas-insert-snippet"))

  (defhydra hydra-expand-region (:color red :columns 1)
    "hydra-expand-region"
    ("." er/expand-region "er/expand-region")
    ("," er/contract-region "er/contract-region"))

  (defhydra hydra-paredit
    (:exit nil :foreign-keys warn :columns 4 :post (redraw-display))
    "hydra-paredit"
    ("RET" nil "<quit>")
    ("<right>" right-char "right-char")
    ("<left>" left-char "left-char")
    ("<down>" next-line "next-line")
    ("<up>" previous-line "previous-line")
    ("." paredit-forward-slurp-sexp "paredit-forward-slurp-sexp")
    ("," paredit-backward-slurp-sexp "paredit-backward-slurp-sexp")
    (">" paredit-forward-barf-sexp "paredit-forward-barf-sexp")
    ("<" paredit-backward-barf-sexp "paredit-backward-barf-sexp")
    ("C-/" undo "undo")
    ("q" nil "<quit>"))

  (defhydra hydra-gptel (:color blue :columns 4 :post (redraw-display))
    "hydra-gptel"
    ("RET" redraw-display "<quit>")
    ("a" gptel-add "gptel-add")
    ("c" nh/gptel-new-chat "nh/gptel-new-chat")
    ("g"
     (lambda ()
       (interactive)
       (switch-to-buffer
        (gptel
         (generate-new-buffer-name (format "*%s*" nh/gptel-buffer-name)))))
     "new gptel buffer")
    ("k" nh/gptel-kill-all-gptel-buffers "kill all gptel buffers")
    ("m" gptel-menu "gptel-menu")
    ("n" (lambda () (interactive) (find-file "~/.netrc")) "open ~/.netrc")
    ("o" nh/gptel-open-chat "nh/gptel-open-chat")
    ("r" gptel-rewrite "gptel-rewrite")
    ("s" nh/gptel-save-chat "nh/gptel-save-chat")
    ("x" gptel-send "gptel-send"))

  (defhydra hydra-anki-editor
    (:exit nil :foreign-keys warn :columns 4 :post (redraw-display) :color blue)
    "hydra-anki-editor"
    ("RET" nil "<quit>")
    ("P" anki-editor-push-notes "push notes")
    ("b" anki-editor-gui-browse "open note in Anki")
    ("c" anki-editor-cloze-dwim "cloze DWIM")
    ("m" nh/anki-qa-to-note "QA to note")
    ("n" anki-editor-push-note-at-point "push note at point")
    ("p" anki-editor-push-new-notes "push new notes")
    ("t" anki-editor-mode "toggle anki-editor-mode")
    ("q" nil "<quit>"))

  (defhydra hydra-flymake
    (:exit nil :foreign-keys warn :columns 4 :post (redraw-display))
    "hydra-flymake"
    ("RET" nil "<quit>")
    ("." (lambda () (interactive) (flymake-mode t)) "flymake-mode on" :color blue)
    ("b" flymake-show-buffer-diagnostics "show errors" :color blue)
    ("l" (lambda ()
           (interactive)
           (setq flymake-show-diagnostics-at-end-of-line
                 (not flymake-show-diagnostics-at-end-of-line))
           (flymake-mode t)
           ) "show errors at end of line" :color blue)
    ("n" flymake-goto-next-error "next error")
    ("p" flymake-goto-prev-error "previous error")
    ("t" flymake-mode "toggle flymake-mode" :color blue)
    ("q" nil "<quit>"))

  (defhydra hydra-eglot (:color blue :columns 4 :post (redraw-display))
    "hydra-eglot"
    ("RET" redraw-display "<quit>")
    ("e" eglot "activate eglot")
    ("r" eglot-rename "eglot-rename")
    ("x" eglot-shutdown "eglot-shutdown"))

  ) ;; end hydra config
