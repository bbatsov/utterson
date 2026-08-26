;;; utterson.el --- Jekyll blogging helpers -*- lexical-binding: t; -*-

;; Copyright © 2026 Bozhidar Batsov
;;
;; Author: Bozhidar Batsov <bozhidar@batsov.dev>
;; Maintainer: Bozhidar Batsov <bozhidar@batsov.dev>
;; URL: http://github.com/bbatsov/utterson
;; Keywords: hypermedia tools
;; Version: 0.1.0-snapshot
;; Package-Requires: ((emacs "29.1"))

;; This file is not part of GNU Emacs.

;;; Commentary:

;; Utterson is a small set of commands for writing on a Jekyll blog, named
;; after Gabriel John Utterson, Doctor Jekyll's loyal friend, the one who
;; kept his affairs in order.
;;
;; The idea is to stay out of the way.  A Jekyll site is a folder of
;; Markdown files with YAML front matter, and everything worth automating
;; about writing for one is bookkeeping: naming the file after the date and
;; the title, filling in the front matter, moving an article between
;; _drafts/ and _posts/, keeping the date and the file name in step,
;; linking to other posts and to images without looking up their names.
;; That's what the commands here do, one small thing each.  Git, the
;; editor and the browser stay yours: renames go through vc so they get
;; staged, `utterson-serve' just runs Jekyll in a buffer, and nothing ever
;; deploys anything.
;;
;; `utterson-mode' puts the commands on `utterson-command-map' in the
;; buffers of a site, and `global-utterson-mode' enables it there for you.
;; The README walks through the common workflows.

;;; License:

;; This program is free software; you can redistribute it and/or
;; modify it under the terms of the GNU General Public License
;; as published by the Free Software Foundation; either version 3
;; of the License, or (at your option) any later version.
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

;;; Code:

(require 'seq)
(require 'subr-x)

(defgroup utterson nil
  "Jekyll blogging helpers."
  :prefix "utterson-"
  :group 'tools
  :link '(url-link :tag "GitHub" "https://github.com/bbatsov/utterson"))

(defcustom utterson-search-path nil
  "Directories to scan for Jekyll sites.
When a command runs outside a site, the subdirectories of these with a
_posts folder are offered for completion."
  :type '(repeat directory))

(defcustom utterson-date-format "%Y-%m-%d %H:%M %z"
  "Format of the `date' front matter, for `format-time-string'.
It has to start with the day as %Y-%m-%d, which also names post files."
  :type 'string)

(defcustom utterson-layout "post"
  "The `layout' of new articles, or nil to leave it to the site's defaults."
  :type '(choice string (const nil)))

(defcustom utterson-tags-key "tags"
  "Front matter key under which new articles list their tags.
Set it to \"categories\" for sites that classify posts that way, or to nil
not to be asked for tags at all."
  :type '(choice string (const nil)))

(defcustom utterson-extra-front-matter nil
  "Extra front matter for new articles, as (KEY . VALUE) strings.
For instance ((\"comments\" . \"true\")) adds a `comments: true' line."
  :type '(alist :key-type string :value-type string))

(defcustom utterson-file-extension ".md"
  "Extension of new article files."
  :type 'string)

(defcustom utterson-images-directory "assets/images"
  "Directory with the site's images, relative to its root."
  :type 'string)

(defcustom utterson-assets-directory "assets"
  "Directory with the site's static files, relative to its root."
  :type 'string)

(defcustom utterson-asset-url-style 'absolute
  "How to write the URL of an asset in a link or an image tag.
`absolute' is the plain root-relative path, /assets/images/cat.png.
`relative-url' wraps it in Jekyll's relative_url filter, as in
{{ \\='/assets/images/cat.png\\=' | relative_url }}, which also works for
sites served from a subpath (a `baseurl')."
  :type '(choice (const :tag "Root-relative path" absolute)
                 (const :tag "relative_url filter" relative-url)))

(defcustom utterson-serve-command "bundle exec jekyll serve --drafts --livereload"
  "Shell command `utterson-serve' runs from the site's root."
  :type 'string)

;;; Sites

(defun utterson-site-root (&optional dir)
  "Root of the Jekyll site containing DIR, or nil when there is none.
DIR defaults to `default-directory'.  A site is recognized by its
_config.yml."
  (let ((root (locate-dominating-file (or dir default-directory) "_config.yml")))
    (and root (expand-file-name root))))

(defun utterson--site ()
  "Root of the current site, or of one chosen interactively.
The choice is among the sites in `utterson-search-path', or failing that a
directory read from the minibuffer."
  (or (utterson-site-root)
      (let ((sites (mapcan (lambda (path)
                             (when (file-directory-p path)
                               (seq-filter (lambda (dir)
                                             (file-directory-p (expand-file-name "_posts" dir)))
                                           (directory-files path t "\\`[^.]"))))
                           utterson-search-path)))
        (file-name-as-directory
         (expand-file-name
          (if sites
              (completing-read "Site: " (mapcar #'abbreviate-file-name sites) nil t)
            (read-directory-name "Site root: ")))))))

(defun utterson--files (root subdir)
  "The files under SUBDIR of the site at ROOT, as paths relative to ROOT.
Subdirectories count, dot files and dot directories don't."
  (let ((dir (expand-file-name subdir root)))
    (when (file-directory-p dir)
      (mapcar (lambda (file) (file-relative-name file root))
              (directory-files-recursively
               dir "\\`[^.]" nil
               (lambda (subdir) (not (string-prefix-p "." (file-name-nondirectory subdir)))))))))

(defun utterson--drafts (root)
  "The drafts of the site at ROOT, alphabetically."
  (sort (utterson--files root "_drafts") #'string<))

(defun utterson--posts (root)
  "The posts of the site at ROOT, newest first."
  (sort (utterson--files root "_posts")
        (lambda (a b) (string> (file-name-nondirectory a) (file-name-nondirectory b)))))

(defun utterson--completing-read (prompt candidates &optional annotate)
  "Read one of CANDIDATES with PROMPT, keeping their order in the display.
ANNOTATE, when given, is called with a candidate to annotate it."
  (completing-read prompt
                   (lambda (string pred action)
                     (if (eq action 'metadata)
                         `(metadata (display-sort-function . identity)
                                    (cycle-sort-function . identity)
                                    ,@(when annotate `((annotation-function . ,annotate))))
                       (complete-with-action action candidates string pred)))
                   nil t))

;;; Articles

(defun utterson--locate (file)
  "Where FILE sits: (KIND . ROOT) for a `draft' or `post' of the site at ROOT.
Nil for anything outside a _drafts or _posts folder."
  (let ((dir (file-name-directory file))
        kind)
    (while (and dir (not kind))
      (pcase (file-name-nondirectory (directory-file-name dir))
        ("_drafts" (setq kind 'draft))
        ("_posts" (setq kind 'post))
        (_ (setq dir (file-name-parent-directory dir)))))
    (and kind (cons kind (file-name-parent-directory dir)))))

(defun utterson--current-file ()
  "The current buffer's file, which has to be a draft or a post."
  (let ((file (buffer-file-name)))
    (unless (and file (utterson--locate file))
      (user-error "Not visiting a Jekyll draft or post"))
    file))

(defun utterson--read-date (ask)
  "Now, in `utterson-date-format'; with ASK, a date read from the minibuffer."
  (let* ((now (format-time-string utterson-date-format))
         (date (if ask (read-string "Date: " now) now)))
    (unless (string-match-p "\\`[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}" date)
      (user-error "Expected a date starting with YYYY-MM-DD, got %S" date))
    date))

(defun utterson--file-name (base &optional date)
  "BASE stripped of its date prefix, or prefixed with DATE's day instead."
  (let ((name (replace-regexp-in-string "\\`[0-9]\\{4\\}-[0-9]\\{2\\}-[0-9]\\{2\\}-" "" base)))
    (if date (concat (substring date 0 10) "-" name) name)))

(defun utterson--sibling (file folder &optional date)
  "Where FILE would live in FOLDER (_drafts or _posts) of its site.
A subdirectory below the current folder is kept.  With DATE, the file
name gets DATE's day as its prefix, replacing any it had; without, the
prefix is dropped."
  (pcase-let* ((`(,kind . ,root) (utterson--locate file))
               (rel (file-relative-name
                     file (expand-file-name (if (eq kind 'draft) "_drafts" "_posts") root))))
    (expand-file-name (concat folder "/" (or (file-name-directory rel) "")
                              (utterson--file-name (file-name-nondirectory rel) date))
                      root)))

(defun utterson--slug (title)
  "Turn TITLE into a file name slug."
  (string-trim (replace-regexp-in-string "[^a-z0-9]+" "-" (downcase title)) "-+" "-+"))

;;; Front matter

(defun utterson--front-matter-end ()
  "Position right after the current buffer's YAML front matter, or nil."
  (save-excursion
    (goto-char (point-min))
    (and (looking-at "---$") (re-search-forward "^---$" nil t 2))))

(defun utterson--set-front-matter-date (date)
  "Set the `date' key in the current buffer's YAML front matter to DATE."
  (save-excursion
    (let ((end (or (utterson--front-matter-end)
                   (user-error "No YAML front matter found"))))
      (goto-char (point-min))
      (if (re-search-forward "^date:.*$" end t)
          (replace-match (concat "date: " date) t t)
        (goto-char end)
        (forward-line 0)
        (insert "date: " date "\n")))))

(defun utterson--front-matter-value (file key)
  "The value of KEY in the front matter of FILE, unquoted, or nil."
  (with-temp-buffer
    ;; the front matter is at the top, no need to read whole posts
    (insert-file-contents file nil 0 2000)
    (let ((end (utterson--front-matter-end)))
      (when (and end (re-search-forward (concat "^" (regexp-quote key) ": *\\(.*?\\) *$") end t))
        (let ((value (match-string 1)))
          (cond ((string-match "\\`'\\(.*\\)'\\'" value)
                 (string-replace "''" "'" (match-string 1 value)))
                ((string-match "\\`\"\\(.*\\)\"\\'" value)
                 (string-replace "\\\"" "\"" (match-string 1 value)))
                (t value)))))))

(defun utterson--yaml-string (string)
  "STRING as a YAML scalar, single-quoted when YAML would misread it bare."
  (if (string-match-p "\\`[][{}&*!|>%@`-]\\|[:#'\"]" string)
      (format "'%s'" (replace-regexp-in-string "'" "''" string))
    string))

(defun utterson--front-matter (title date tags)
  "The YAML front matter of a new article with TITLE, DATE and TAGS."
  (concat "---\n"
          (when utterson-layout (concat "layout: " utterson-layout "\n"))
          "title: " (utterson--yaml-string title) "\n"
          "date: " date "\n"
          (when tags
            (concat utterson-tags-key ":\n" (mapconcat (lambda (tag) (concat "- " tag "\n")) tags)))
          (mapconcat (lambda (extra) (concat (car extra) ": " (cdr extra) "\n"))
                     utterson-extra-front-matter)
          "---\n\n"))

(defun utterson--known-tags (root)
  "Every tag used by the posts of the site at ROOT, for completion.
Both the block and the inline YAML list forms count."
  (let (tags)
    (dolist (post (and utterson-tags-key (utterson--posts root)))
      (with-temp-buffer
        (insert-file-contents (expand-file-name post root) nil 0 2000)
        (let ((end (utterson--front-matter-end)))
          (when (and end (re-search-forward (concat "^" (regexp-quote utterson-tags-key) ": *\\(.*\\)$")
                                            end t))
            (let ((inline (match-string 1)))
              (if (string-match "\\`\\[\\(.*\\)\\]\\'" inline)
                  (dolist (tag (split-string (match-string 1 inline) "," t "[ \"']+"))
                    (push tag tags))
                (forward-line 1)
                (while (looking-at "- \\(.+\\)$")
                  (push (match-string 1) tags)
                  (forward-line 1))))))))
    (sort (delete-dups tags) #'string<)))

;;; Files

(defun utterson--rename-file (new-file root)
  "Rename the current buffer's file to NEW-FILE, and the buffer along with it.
Goes through `vc-rename-file' when the file is under version control.
ROOT is the site, for the message."
  (let ((file (buffer-file-name)))
    ;; the rename wants a saved buffer backed by a real file
    (when (or (buffer-modified-p) (not (file-exists-p file)))
      (save-buffer))
    (unless (equal new-file file)
      (make-directory (file-name-directory new-file) t)
      (if (vc-backend file)
          (vc-rename-file file new-file)
        (rename-file file new-file)
        (set-visited-file-name new-file t t))
      (message "Moved to %s" (file-relative-name new-file root)))))

(defun utterson--new-article (kind ask-date)
  "Create a KIND (`post' or `draft') in the current site, or in a chosen one.
Prompts for the title, the file name slug derived from it, and tags with
completion against the site's existing ones.  The `date' is now, unless
ASK-DATE.  The file is saved with its front matter and left in the
current window, ready for writing."
  (let* ((root (utterson--site))
         (title (read-string "Title: "))
         (slug (let ((slug (read-string "Slug: " (utterson--slug title))))
                 (if (string-empty-p slug)
                     (user-error "The file name slug can't be empty")
                   slug)))
         (date (utterson--read-date ask-date))
         (tags (when utterson-tags-key
                 (completing-read-multiple (format "%s: " (capitalize utterson-tags-key))
                                           (utterson--known-tags root))))
         (base (concat slug utterson-file-extension))
         (file (expand-file-name (if (eq kind 'post)
                                     (concat "_posts/" (utterson--file-name base date))
                                   (concat "_drafts/" base))
                                 root)))
    (when (file-exists-p file)
      (user-error "%s already exists" (abbreviate-file-name file)))
    (make-directory (file-name-directory file) t)
    (find-file file)
    (insert (utterson--front-matter title date tags))
    (save-buffer)))

;;; Cross-references and assets

(defun utterson--read-post (root)
  "Read a post of the site at ROOT, returning (NAME . FILE).
NAME is what post_url wants: the post's path within _posts, minus the
extension.  The titles show as annotations."
  (let ((posts (mapcar (lambda (post)
                         (cons (file-name-sans-extension (string-remove-prefix "_posts/" post))
                               (expand-file-name post root)))
                       (utterson--posts root))))
    (unless posts
      (user-error "No posts in %s" (abbreviate-file-name root)))
    (assoc (utterson--completing-read
            "Post: " (mapcar #'car posts)
            (lambda (name)
              (let ((title (utterson--front-matter-value (cdr (assoc name posts)) "title")))
                (if title (concat "  " title) ""))))
           posts)))

(defun utterson--asset-url (path)
  "The URL of the asset at PATH (relative to the site) per `utterson-asset-url-style'."
  (let ((url (concat "/" path)))
    (pcase utterson-asset-url-style
      ('relative-url (format "{{ '%s' | relative_url }}" url))
      (_ url))))

(defun utterson--image-p (path)
  "Whether PATH names an image, judging by its extension."
  (let ((case-fold-search t))
    (string-match-p "\\.\\(?:png\\|jpe?g\\|gif\\|svg\\|webp\\|avif\\)\\'" path)))

(defun utterson--insert-asset (path)
  "Insert an image tag or a link for the asset at PATH, relative to the site.
Images get an image tag, anything else a link, both in Markdown."
  (insert (format (if (utterson--image-p path) "![%s](%s)" "[%s](%s)")
                  (file-name-base path) (utterson--asset-url path))))

(defun utterson--read-asset (prompt directory root)
  "Read with PROMPT a file under DIRECTORY of the site at ROOT.
The result is a path relative to ROOT."
  (let ((assets (sort (utterson--files root directory) #'string<)))
    (unless assets
      (user-error "No files under %s" (abbreviate-file-name (expand-file-name directory root))))
    (utterson--completing-read prompt assets)))

;;; Commands

;;;###autoload
(defun utterson-new-post (&optional ask-date)
  "Create a new post in the current site, or in one chosen from the search path.
Prompts for the title (the file name slug is derived from it, but can be
edited) and tags, completing against the site's existing ones.  The date
is now, or read from the minibuffer with a prefix argument (ASK-DATE)."
  (interactive "P")
  (utterson--new-article 'post ask-date))

;;;###autoload
(defun utterson-new-draft (&optional ask-date)
  "Create a new draft; the same as `utterson-new-post', minus the date in the name.
With a prefix argument (ASK-DATE) the date is read from the minibuffer."
  (interactive "P")
  (utterson--new-article 'draft ask-date))

;;;###autoload
(defun utterson-toggle-draft (&optional ask-date)
  "Promote the current draft to a post, or demote a post back to a draft.
A draft `_drafts/foo.md' becomes `_posts/YYYY-MM-DD-foo.md' with its
`date' set to now, or to a date read from the minibuffer with a prefix
argument (ASK-DATE), which is handy for scheduling a post.  A post goes
back to `_drafts/foo.md' and keeps its date."
  (interactive "P")
  (pcase-let* ((file (utterson--current-file))
               (`(,kind . ,root) (utterson--locate file)))
    (utterson--rename-file
     (if (eq kind 'draft)
         (let ((date (utterson--read-date ask-date)))
           (utterson--set-front-matter-date date)
           (utterson--sibling file "_posts" date))
       (utterson--sibling file "_drafts"))
     root)))

;;;###autoload
(defun utterson-refresh-date (&optional ask-date)
  "Set the current post's `date' to now and rename the file to match.
Meant for a post that sat unpublished for a while.  With a prefix
argument (ASK-DATE) the date is read from the minibuffer instead.  On a
draft only the front matter changes."
  (interactive "P")
  (pcase-let* ((file (utterson--current-file))
               (`(,kind . ,root) (utterson--locate file))
               (date (utterson--read-date ask-date)))
    (utterson--set-front-matter-date date)
    (utterson--rename-file (if (eq kind 'post) (utterson--sibling file "_posts" date) file)
                           root)))

;;;###autoload
(defun utterson-find-post ()
  "Visit an article of the current site: drafts first, then posts, newest first."
  (interactive)
  (let* ((root (utterson--site))
         (articles (append (utterson--drafts root) (utterson--posts root))))
    (unless articles
      (user-error "No articles in %s" (abbreviate-file-name root)))
    (find-file (expand-file-name (utterson--completing-read "Article: " articles) root))))

;;;###autoload
(defun utterson-insert-post-url ()
  "Insert a Liquid post_url tag for a post of the current site.
Handy inside the parentheses of a Markdown link you are already writing;
`utterson-insert-post-link' inserts the whole link."
  (interactive)
  (insert (format "{%% post_url %s %%}" (car (utterson--read-post (utterson--site))))))

;;;###autoload
(defun utterson-insert-post-link ()
  "Insert a Markdown link to a post of the current site, titled like the post."
  (interactive)
  (pcase-let ((`(,name . ,file) (utterson--read-post (utterson--site))))
    (insert (format "[%s]({%% post_url %s %%})"
                    (or (utterson--front-matter-value file "title") name)
                    name))))

;;;###autoload
(defun utterson-insert-image ()
  "Insert an image tag for a file under `utterson-images-directory'."
  (interactive)
  (utterson--insert-asset
   (utterson--read-asset "Image: " utterson-images-directory (utterson--site))))

;;;###autoload
(defun utterson-insert-asset ()
  "Insert a link (or an image tag) for a file under `utterson-assets-directory'."
  (interactive)
  (utterson--insert-asset
   (utterson--read-asset "Asset: " utterson-assets-directory (utterson--site))))

;;;###autoload
(defun utterson-add-image (file)
  "Copy FILE into `utterson-images-directory' and insert an image tag for it.
The name it gets there is read from the minibuffer, defaulting to FILE's
own, so a screenshot can be renamed on the way in."
  (interactive "fImage to add: ")
  (let* ((root (utterson--site))
         (name (read-string "Save as: " (file-name-nondirectory file)))
         (path (concat (file-name-as-directory utterson-images-directory) name)))
    (make-directory (expand-file-name utterson-images-directory root) t)
    (copy-file file (expand-file-name path root) 1)
    (utterson--insert-asset path)))

;;;###autoload
(defun utterson-serve ()
  "Serve the current site with `utterson-serve-command'.
The server keeps running in the *jekyll serve* buffer."
  (interactive)
  (let ((default-directory (utterson--site)))
    (compilation-start utterson-serve-command nil (lambda (_mode) "*jekyll serve*"))))

;;; Minor mode

(defvar utterson-command-map
  (let ((map (make-sparse-keymap)))
    (keymap-set map "p" #'utterson-new-post)
    (keymap-set map "d" #'utterson-new-draft)
    (keymap-set map "t" #'utterson-toggle-draft)
    (keymap-set map "r" #'utterson-refresh-date)
    (keymap-set map "f" #'utterson-find-post)
    (keymap-set map "u" #'utterson-insert-post-url)
    (keymap-set map "l" #'utterson-insert-post-link)
    (keymap-set map "i" #'utterson-insert-image)
    (keymap-set map "I" #'utterson-add-image)
    (keymap-set map "a" #'utterson-insert-asset)
    (keymap-set map "s" #'utterson-serve)
    map)
  "Keymap with Utterson's commands, to bind under a prefix of your choice.")
(fset 'utterson-command-map utterson-command-map)

(defvar utterson-mode-map (make-sparse-keymap)
  "Keymap for `utterson-mode'.
It's empty by default; bind `utterson-command-map' in it under the prefix
you like, for instance (keymap-set utterson-mode-map \"C-c j\" \\='utterson-command-map).")

(easy-menu-define utterson-mode-menu utterson-mode-map
  "Menu for `utterson-mode'."
  '("Utterson"
    ["New post" utterson-new-post]
    ["New draft" utterson-new-draft]
    "--"
    ["Publish draft / unpublish post" utterson-toggle-draft]
    ["Refresh date" utterson-refresh-date]
    "--"
    ["Find post" utterson-find-post]
    ["Insert post_url tag" utterson-insert-post-url]
    ["Insert link to post" utterson-insert-post-link]
    ["Insert image" utterson-insert-image]
    ["Add image" utterson-add-image]
    ["Insert link to asset" utterson-insert-asset]
    "--"
    ["Serve site" utterson-serve]))

;;;###autoload
(define-minor-mode utterson-mode
  "Minor mode for the buffers of a Jekyll site, with Utterson's commands at hand."
  :lighter " Utterson"
  :keymap utterson-mode-map)

(defun utterson--turn-on ()
  "Enable `utterson-mode' in a local file buffer that belongs to a Jekyll site."
  (when (and buffer-file-name
             (not (file-remote-p buffer-file-name))
             (utterson-site-root))
    (utterson-mode 1)))

;;;###autoload
(define-globalized-minor-mode global-utterson-mode utterson-mode utterson--turn-on
  :group 'utterson)

(provide 'utterson)

;;; utterson.el ends here
