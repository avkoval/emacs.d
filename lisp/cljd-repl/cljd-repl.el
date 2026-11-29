;;; cljd-repl.el --- Connect to the ClojureDart REPL of `clj -M:cljd flutter'  -*- lexical-binding: t; -*-

;; ClojureDart's flutter watcher (`clj -M:cljd flutter') opens a *socket* REPL (not nREPL, so not CIDER) on a random
;; port and evaluates forms in the running Flutter app through hot reload.  It writes "<port> <pid>" to REPL.lock in
;; the project root.  This package, for any ClojureDart project:
;;
;;   - `M-x cljd-repl' finds REPL.lock above `default-directory', checks the watcher is alive and connects
;;     inf-clojure to that port (REPL type `cljd': no doc/eldoc/completion lookups, clojure.repl is not ported);
;;   - `inf-clojure-minor-mode' in .cljd buffers: C-x C-e, C-M-x / C-c C-c, C-c C-k send code to the app;
;;   - CIDER-style result overlays: the value of C-x C-e / C-M-x appears inline after the form, as " => value",
;;     until the next command (results arrive asynchronously: hot reload takes a moment).

;;; Code:

(require 'subr-x)
(require 'inf-clojure)

(defgroup cljd-repl nil
  "ClojureDart socket REPL via inf-clojure."
  :group 'inf-clojure)

(defcustom cljd-repl-result-max-length 200
  "Longest result shown inline; the full value is always in the REPL buffer."
  :type 'integer)

(defface cljd-repl-result-face
  '((t :inherit shadow :box (:line-width -1)))
  "Face of inline evaluation results.")

;;;; REPL type: plain Clojure forms, nothing from clojure.repl

(with-eval-after-load 'inf-clojure
  (add-to-list 'inf-clojure-repl-features
               (cons 'cljd (inf-clojure--merge-repl-features
                            inf-clojure--clojure-repl-base-features
                            '((load . nil) (doc . nil) (source . nil) (arglists . nil) (apropos . nil)
                              (ns-vars . nil) (completion . nil) (var-meta . nil)
                              (set-ns . "(ns %s)"))))))

;;;; Finding the REPL

(defvar-local cljd-repl--repl-p nil "Non-nil in a REPL buffer opened by `cljd-repl'.")

(defun cljd-repl--lock ()
  "Return (PORT . PID) from the nearest REPL.lock, or signal why not."
  (let* ((root (or (locate-dominating-file default-directory "REPL.lock")
                   (user-error "No REPL.lock above %s: start `clj -M:cljd flutter' first" default-directory)))
         (fields (split-string (with-temp-buffer
                                 (insert-file-contents (expand-file-name "REPL.lock" root))
                                 (buffer-string))))
         (port (string-to-number (or (nth 0 fields) "0")))
         (pid (string-to-number (or (nth 1 fields) "0"))))
    (unless (and (> port 0) (> pid 0) (process-attributes pid))
      (user-error "REPL.lock in %s is stale: the ClojureDart watcher is not running" root))
    (cons port pid)))

;;;###autoload
(defun cljd-repl ()
  "Connect inf-clojure to the ClojureDart REPL of this project.
The project is found from `default-directory' by its REPL.lock."
  (interactive)
  (let* ((port (car (cljd-repl--lock)))
         (inf-clojure-custom-repl-type 'cljd)
         (inf-clojure-enable-eldoc nil))
    (inf-clojure-connect "localhost" port)
    (with-current-buffer inf-clojure-buffer
      (setq cljd-repl--repl-p t)
      (add-hook 'comint-output-filter-functions #'cljd-repl--output-filter nil t))
    (dolist (b (buffer-list))
      (with-current-buffer b
        (when (derived-mode-p 'clojuredart-mode) (cljd-repl--enable))))
    (message "ClojureDart REPL on port %d" port)))

(defun cljd-repl--enable ()
  "Send this buffer's code to the inf-clojure REPL, without eldoc lookups."
  (setq-local inf-clojure-enable-eldoc nil)
  (inf-clojure-minor-mode 1))

(add-hook 'clojuredart-mode-hook #'cljd-repl--enable)

;;;; Inline results

(defvar cljd-repl--pending nil
  "Marker after the form whose result is awaited, or nil.")

(defvar cljd-repl--output ""
  "REPL output received since the form was sent.")

(defvar-local cljd-repl--overlay nil)

(defun cljd-repl--remove-overlay ()
  (when (overlayp cljd-repl--overlay) (delete-overlay cljd-repl--overlay))
  (setq cljd-repl--overlay nil)
  (remove-hook 'pre-command-hook #'cljd-repl--remove-overlay t))

(defun cljd-repl--show (marker result)
  (when-let* ((buf (marker-buffer marker)))
    (with-current-buffer buf
      (cljd-repl--remove-overlay)
      (let* ((one-line (replace-regexp-in-string "[ \t]*\n[ \t]*" " " result))
             (text (truncate-string-to-width one-line cljd-repl-result-max-length nil nil "…"))
             (ov (make-overlay marker marker buf)))
        (overlay-put ov 'after-string
                     (concat " " (propertize (concat "=> " text) 'face 'cljd-repl-result-face)))
        (setq cljd-repl--overlay ov)
        (add-hook 'pre-command-hook #'cljd-repl--remove-overlay nil t)))))

(defun cljd-repl--output-filter (output)
  "Collect OUTPUT until the next prompt, then show it as the pending form's result."
  (when cljd-repl--pending
    (setq cljd-repl--output (concat cljd-repl--output output))
    (when (string-match "\\(?:^\\|\n\\)[^=> \n]+=> *\\'" cljd-repl--output)
      (let ((result (string-trim (substring cljd-repl--output 0 (match-beginning 0))))
            (marker cljd-repl--pending))
        (setq cljd-repl--pending nil cljd-repl--output "")
        (cljd-repl--show marker result)))))

(defun cljd-repl--connected-here-p ()
  (when-let* ((buf (ignore-errors (inf-clojure-proc) inf-clojure-buffer)))
    (buffer-local-value 'cljd-repl--repl-p (get-buffer buf))))

(defun cljd-repl--await-result (end)
  "Show the result of the form ending at END inline once it arrives."
  (when (cljd-repl--connected-here-p)
    (setq cljd-repl--pending (copy-marker end) cljd-repl--output "")))

(defun cljd-repl--around-last-sexp (orig &rest args)
  (cljd-repl--await-result (point))
  (apply orig args))

(defun cljd-repl--around-defun (orig &rest args)
  (cljd-repl--await-result (save-excursion (end-of-defun) (skip-chars-backward " \t\n") (point)))
  (apply orig args))

(advice-add 'inf-clojure-eval-last-sexp :around #'cljd-repl--around-last-sexp)
(advice-add 'inf-clojure-eval-defun :around #'cljd-repl--around-defun)

(provide 'cljd-repl)
;;; cljd-repl.el ends here
