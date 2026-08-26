;;; utterson-test.el --- Tests for utterson -*- lexical-binding: t; -*-

;; Copyright © 2026 Bozhidar Batsov

;;; Commentary:

;; The command specs run against a throwaway Jekyll site in a temporary git
;; repository, with the minibuffer prompts answered by stubs.

;;; Code:

(require 'buttercup)
(require 'cl-lib)
(require 'utterson)

;; the specs save files all over the throwaway sites
(setq make-backup-files nil)

(defvar utterson-test--site nil
  "Root of the throwaway site of the current spec.")

(defvar utterson-test--candidates nil
  "The candidates the last stubbed `completing-read' was offered.")

(defvar utterson-test--annotations nil
  "The annotations of those candidates, when the table had any.")

(defun utterson-test--git (&rest args)
  "Run git with ARGS in the site and return its output."
  (let ((default-directory utterson-test--site))
    (with-temp-buffer
      (let ((code (apply #'call-process "git" nil t nil args)))
        (unless (zerop code)
          (error "git %S: %s" args (buffer-string)))
        (string-trim-right (buffer-string))))))

(defun utterson-test--file (rel)
  "The absolute name of REL within the site."
  (expand-file-name rel utterson-test--site))

(defun utterson-test--write (rel content)
  "Write CONTENT to REL within the site, creating directories as needed."
  (let ((file (utterson-test--file rel)))
    (make-directory (file-name-directory file) t)
    (with-temp-file file (insert content))
    file))

(defun utterson-test--slurp (rel)
  "The contents of REL within the site."
  (with-temp-buffer
    (insert-file-contents (utterson-test--file rel))
    (buffer-string)))

(defun utterson-test--status ()
  "The site's porcelain git status."
  (utterson-test--git "status" "--porcelain"))

(defun utterson-test--make-site ()
  "Create a committed Jekyll site with a few articles in a temporary git repo."
  (setq utterson-test--site (file-name-as-directory
                             (file-truename (make-temp-file "utterson-site-" t))))
  (utterson-test--write "_config.yml" "title: Test\n")
  (utterson-test--write "_drafts/foo.md"
                        "---\nlayout: post\ntitle: Foo\ndate: 2020-01-01 10:00 +0300\ntags:\n- X\n---\n\nBody.\n")
  (utterson-test--write "_drafts/nodate.md" "---\nlayout: post\ntitle: Nodate\n---\n\nBody.\n")
  (utterson-test--write "_posts/2026-01-01-bar.md"
                        "---\nlayout: post\ntitle: 'Bar: The ''Sequel'''\ndate: 2026-01-01 10:00 +0300\n---\n\nBar body.\n")
  (utterson-test--write "_posts/2025-12-31-old.md"
                        "---\nlayout: post\ntitle: Old\ndate: 2025-12-31 10:00 +0300\ntags:\n- Emacs 30\n- Emacs\n---\n\nOld body.\n")
  ;; the tags block in the body must not count
  (utterson-test--write "_posts/2025-11-01-tagged.md"
                        "---\nlayout: post\ntitle: \"Tagged \\\"Twice\\\"\"\ndate: 2025-11-01 10:00 +0300\ntags:\n- OCaml\n---\n\ntags:\n- NotATag\n")
  ;; a post in a category folder, with inline tags
  (utterson-test--write "_posts/tech/2024-06-01-nested.md"
                        "---\nlayout: post\ntitle: Nested\ndate: 2024-06-01 10:00 +0300\ntags: [Nested, 'Emacs']\n---\n\nNested body.\n")
  (utterson-test--write "_posts/.hidden.md" "---\ntitle: Hidden\n---\n")
  (utterson-test--write "other/readme.md" "---\ntitle: Nope\n---\n")
  (utterson-test--write "assets/images/cat.png" "not really a png\n")
  (utterson-test--write "assets/images/2026/dog.jpg" "not really a jpg\n")
  (utterson-test--write "assets/files/slides.pdf" "not really a pdf\n")
  (utterson-test--git "init" "-q" "-b" "main")
  (utterson-test--git "add" "-A")
  (utterson-test--git "-c" "user.name=Test" "-c" "user.email=test@example.com"
                      "commit" "-q" "-m" "init")
  (utterson-test--write "_drafts/untracked.md"
                        "---\nlayout: post\ntitle: Untracked\ndate: 2020-01-01 10:00 +0300\n---\n\nBody.\n"))

(defun utterson-test--kill-site ()
  "Kill the buffers visiting the site's files and delete the site."
  (dolist (buffer (buffer-list))
    (let ((file (buffer-file-name buffer)))
      (when (and file (string-prefix-p utterson-test--site file))
        (with-current-buffer buffer
          (set-buffer-modified-p nil))
        (kill-buffer buffer))))
  (delete-directory utterson-test--site t)
  (setq utterson-test--site nil))

(defmacro utterson-test--answering (answers &rest body)
  "Run BODY with the minibuffer prompts answered from ANSWERS.
ANSWERS is an alist of (PROMPT . ANSWER).  The answer `initial' echoes the
prompt's initial input and `first' picks the first candidate."
  (declare (indent 1))
  `(let* ((answers ,answers)
          (lookup (lambda (prompt &optional initial)
                    (let ((cell (assoc prompt answers)))
                      (unless cell
                        (error "Unexpected prompt %S" prompt))
                      (if (eq (cdr cell) 'initial) initial (cdr cell))))))
     (cl-letf (((symbol-function 'read-string)
                (lambda (prompt &optional initial &rest _)
                  (funcall lookup prompt initial)))
               ((symbol-function 'completing-read)
                (lambda (prompt collection &rest _)
                  (setq utterson-test--candidates (all-completions "" collection))
                  (let ((annotate (and (functionp collection)
                                       (alist-get 'annotation-function
                                                  (cdr (funcall collection "" nil 'metadata))))))
                    (setq utterson-test--annotations
                          (and annotate (mapcar annotate utterson-test--candidates))))
                  (let ((answer (funcall lookup prompt)))
                    (if (eq answer 'first) (car utterson-test--candidates) answer))))
               ((symbol-function 'completing-read-multiple)
                (lambda (prompt &rest _) (funcall lookup prompt)))
               ((symbol-function 'read-directory-name)
                (lambda (prompt &rest _) (funcall lookup prompt))))
       ,@body)))

(defun utterson-test--buffer-has (regexp)
  "Whether the current buffer contains a match for REGEXP."
  (save-excursion
    (goto-char (point-min))
    (re-search-forward regexp nil t)))

(defvar utterson-test--today (format-time-string "%Y-%m-%d"))

(defvar utterson-test--date-line
  (concat "date: " utterson-test--today " [0-9][0-9]:[0-9][0-9] [+-][0-9]\\{4\\}")
  "A regexp for a `date' line set to now.")

;;; Pure helpers

(describe "utterson--slug"
  (it "lowercases and dashes the title"
    (expect (utterson--slug "  Hello, World! 2.0 ") :to-equal "hello-world-2-0")
    (expect (utterson--slug "Neocaml 0.9: A Better REPL") :to-equal "neocaml-0-9-a-better-repl")))

(describe "utterson--yaml-string"
  (it "leaves harmless titles bare"
    (expect (utterson--yaml-string "Plain Title") :to-equal "Plain Title")
    (expect (utterson--yaml-string "Hello, World!") :to-equal "Hello, World!"))
  (it "single-quotes titles YAML would misread"
    (expect (utterson--yaml-string "A: B") :to-equal "'A: B'")
    (expect (utterson--yaml-string "Bob's #1") :to-equal "'Bob''s #1'")
    (expect (utterson--yaml-string "- not a list") :to-equal "'- not a list'")))

(describe "utterson--file-name"
  (it "strips the date prefix"
    (expect (utterson--file-name "2026-01-01-x.md") :to-equal "x.md")
    (expect (utterson--file-name "x.md") :to-equal "x.md"))
  (it "replaces or adds the date prefix"
    (expect (utterson--file-name "2026-01-01-x.md" "2030-02-03 10:00 +0300") :to-equal "2030-02-03-x.md")
    (expect (utterson--file-name "x.md" "2030-02-03 10:00 +0300") :to-equal "2030-02-03-x.md")))

(describe "utterson--set-front-matter-date"
  (it "replaces an existing date"
    (with-temp-buffer
      (insert "---\ntitle: X\ndate: old\n---\n\ndate: body\n")
      (utterson--set-front-matter-date "new")
      (expect (buffer-string) :to-equal "---\ntitle: X\ndate: new\n---\n\ndate: body\n")))
  (it "adds a missing date before the closing ---"
    (with-temp-buffer
      (insert "---\ntitle: X\n---\n\nbody\n")
      (utterson--set-front-matter-date "new")
      (expect (buffer-string) :to-equal "---\ntitle: X\ndate: new\n---\n\nbody\n")))
  (it "refuses a buffer without front matter"
    (with-temp-buffer
      (insert "Just text.\n")
      (expect (utterson--set-front-matter-date "new") :to-throw 'user-error))))

(describe "utterson--front-matter"
  (it "quotes the title and lists the tags"
    (expect (utterson--front-matter "A: B" "D" '("x" "y"))
            :to-equal "---\nlayout: post\ntitle: 'A: B'\ndate: D\ntags:\n- x\n- y\n---\n\n"))
  (it "omits the layout and the tags when there are none"
    (let ((utterson-layout nil))
      (expect (utterson--front-matter "T" "D" nil) :to-equal "---\ntitle: T\ndate: D\n---\n\n")))
  (it "honors the tags key and the extra front matter"
    (let ((utterson-tags-key "categories")
          (utterson-extra-front-matter '(("comments" . "true") ("author" . "me"))))
      (expect (utterson--front-matter "T" "D" '("x"))
              :to-equal "---\nlayout: post\ntitle: T\ndate: D\ncategories:\n- x\ncomments: true\nauthor: me\n---\n\n"))))

(describe "utterson--asset-url"
  (it "is root-relative by default"
    (expect (utterson--asset-url "assets/images/cat.png") :to-equal "/assets/images/cat.png"))
  (it "can go through the relative_url filter"
    (let ((utterson-asset-url-style 'relative-url))
      (expect (utterson--asset-url "assets/images/cat.png")
              :to-equal "{{ '/assets/images/cat.png' | relative_url }}"))))

(describe "utterson--insert-asset"
  (it "makes an image tag for images and a link for the rest"
    (with-temp-buffer
      (utterson--insert-asset "assets/images/cat.png")
      (insert " ")
      (utterson--insert-asset "assets/files/slides.pdf")
      (expect (buffer-string)
              :to-equal "![cat](/assets/images/cat.png) [slides](/assets/files/slides.pdf)")))
  (it "recognizes images whatever the case of their extension"
    (let ((case-fold-search nil))
      (expect (utterson--image-p "a/B.PNG") :to-be-truthy)
      (expect (utterson--image-p "a/b.JPEG") :to-be-truthy)
      (expect (utterson--image-p "a/b.pdf") :to-be nil))))

(describe "utterson--locate"
  (it "gives up at the filesystem root instead of looping"
    (expect (utterson--locate "/foo.md") :to-be nil)
    (expect (utterson--locate (expand-file-name "x.md" temporary-file-directory)) :to-be nil)))

;;; Commands

(describe "with a site"
  (before-each (utterson-test--make-site))
  (after-each (utterson-test--kill-site))

  (describe "utterson-site-root"
    (it "finds the root from a nested directory"
      (expect (utterson-site-root (utterson-test--file "_posts/tech/")) :to-equal utterson-test--site))
    (it "is nil outside a site"
      (expect (utterson-site-root temporary-file-directory) :to-be nil)))

  (describe "utterson--locate"
    (it "knows drafts and posts, nested or not"
      (expect (utterson--locate (utterson-test--file "_drafts/foo.md"))
              :to-equal (cons 'draft utterson-test--site))
      (expect (utterson--locate (utterson-test--file "_posts/tech/2024-06-01-nested.md"))
              :to-equal (cons 'post utterson-test--site)))
    (it "is nil for anything else"
      (expect (utterson--locate (utterson-test--file "other/readme.md")) :to-be nil)))

  (describe "utterson--sibling"
    (it "keeps the category folder and swaps the date prefix"
      (let ((nested (utterson-test--file "_posts/tech/2024-06-01-nested.md")))
        (expect (utterson--sibling nested "_drafts") :to-equal (utterson-test--file "_drafts/tech/nested.md"))
        (expect (utterson--sibling nested "_posts" "2030-01-02 10:00 +0300")
                :to-equal (utterson-test--file "_posts/tech/2030-01-02-nested.md")))))

  (describe "utterson--posts"
    (it "lists the posts newest first, category folders included, dot files excluded"
      (expect (utterson--posts utterson-test--site)
              :to-equal '("_posts/2026-01-01-bar.md" "_posts/2025-12-31-old.md"
                          "_posts/2025-11-01-tagged.md" "_posts/tech/2024-06-01-nested.md"))))

  (describe "utterson--front-matter-value"
    (it "reads bare and quoted values"
      (expect (utterson--front-matter-value (utterson-test--file "_posts/2025-12-31-old.md") "title")
              :to-equal "Old")
      (expect (utterson--front-matter-value (utterson-test--file "_posts/2026-01-01-bar.md") "title")
              :to-equal "Bar: The 'Sequel'")
      (expect (utterson--front-matter-value (utterson-test--file "_posts/2025-11-01-tagged.md") "title")
              :to-equal "Tagged \"Twice\""))
    (it "is nil for a missing key"
      (expect (utterson--front-matter-value (utterson-test--file "_posts/2025-12-31-old.md") "nope")
              :to-be nil)))

  (describe "utterson--known-tags"
    (it "collects block and inline tags of the posts, sorted and deduplicated"
      (expect (utterson--known-tags utterson-test--site)
              :to-equal '("Emacs" "Emacs 30" "Nested" "OCaml"))))

  (describe "utterson-toggle-draft"
    (it "promotes a tracked draft, dating it and staging the rename"
      (let ((post (utterson-test--file (concat "_posts/" utterson-test--today "-foo.md"))))
        (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/foo.md"))
          (utterson-toggle-draft)
          (expect (buffer-file-name) :to-equal post)
          (expect (buffer-modified-p) :to-be nil)
          (expect (utterson-test--buffer-has (concat "^" utterson-test--date-line "$")) :to-be-truthy)
          (expect (utterson-test--buffer-has "^tags:\n- X\n---\n\nBody\\.\n\\'") :to-be-truthy))
        (expect (file-exists-p (utterson-test--file "_drafts/foo.md")) :to-be nil)
        (expect (utterson-test--status)
                :to-match (concat "^R[ M] +_drafts/foo\\.md -> _posts/" utterson-test--today "-foo\\.md$"))))

    (it "demotes a post back to a draft, keeping its date"
      (with-current-buffer (find-file-noselect (utterson-test--file "_posts/2026-01-01-bar.md"))
        (utterson-toggle-draft)
        (expect (buffer-file-name) :to-equal (utterson-test--file "_drafts/bar.md"))
        (expect (utterson-test--buffer-has "^date: 2026-01-01 10:00 \\+0300$") :to-be-truthy))
      (expect (utterson-test--status) :to-match "^R  _posts/2026-01-01-bar\\.md -> _drafts/bar\\.md$"))

    (it "keeps a post's category folder on the way to the drafts and back"
      (with-current-buffer (find-file-noselect (utterson-test--file "_posts/tech/2024-06-01-nested.md"))
        (utterson-toggle-draft)
        (expect (buffer-file-name) :to-equal (utterson-test--file "_drafts/tech/nested.md"))
        (utterson-toggle-draft)
        (expect (buffer-file-name)
                :to-equal (utterson-test--file (concat "_posts/tech/" utterson-test--today "-nested.md")))))

    (it "round-trips a draft, leaving git with just the content change"
      (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/foo.md"))
        (utterson-toggle-draft)
        (utterson-toggle-draft)
        (expect (buffer-file-name) :to-equal (utterson-test--file "_drafts/foo.md"))
        (expect (buffer-modified-p) :to-be nil))
      (expect (utterson-test--status) :to-match "^ M _drafts/foo\\.md$"))

    (it "promotes an untracked draft with a plain rename, saving edits first"
      (let ((post (concat "_posts/" utterson-test--today "-untracked.md")))
        (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/untracked.md"))
          (goto-char (point-max))
          (insert "More.\n")
          (utterson-toggle-draft)
          (expect (buffer-file-name) :to-equal (utterson-test--file post))
          (expect (buffer-modified-p) :to-be nil))
        (expect (utterson-test--slurp post) :to-match "Body\\.\nMore\\.\n\\'")
        (expect (utterson-test--status) :to-match (concat "^\\?\\? " post "$"))))

    (it "adds a date to a draft without one"
      (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/nodate.md"))
        (utterson-toggle-draft)
        (expect (buffer-string)
                :to-match (concat "\\`---\nlayout: post\ntitle: Nodate\n" utterson-test--date-line "\n---\n\nBody\\.\n\\'"))))

    (it "reads the date with a prefix argument"
      (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/foo.md"))
        (utterson-test--answering '(("Date: " . "2030-05-06 10:00 +0300"))
          (utterson-toggle-draft t))
        (expect (buffer-file-name) :to-equal (utterson-test--file "_posts/2030-05-06-foo.md"))
        (expect (utterson-test--buffer-has "^date: 2030-05-06 10:00 \\+0300$") :to-be-truthy)))

    (it "rejects a garbage date before touching anything"
      (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/foo.md"))
        (expect (utterson-test--answering '(("Date: " . "next tuesday"))
                  (utterson-toggle-draft t))
                :to-throw 'user-error)
        (expect (buffer-file-name) :to-equal (utterson-test--file "_drafts/foo.md"))
        (expect (buffer-modified-p) :to-be nil)))

    (it "saves a never-saved draft on the way"
      (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/new.md"))
        (insert "---\nlayout: post\ntitle: New\n---\n\nNew body.\n")
        (utterson-toggle-draft)
        (expect (buffer-file-name) :to-equal (utterson-test--file (concat "_posts/" utterson-test--today "-new.md")))
        (expect (file-exists-p (buffer-file-name)) :to-be-truthy)
        (expect (buffer-modified-p) :to-be nil)))

    (it "refuses files outside _drafts and _posts"
      (with-current-buffer (find-file-noselect (utterson-test--file "other/readme.md"))
        (expect (utterson-toggle-draft) :to-throw 'user-error)))

    (it "refuses a draft without front matter"
      (with-current-buffer (find-file-noselect (utterson-test--write "_drafts/bare.md" "Just text.\n"))
        (expect (utterson-toggle-draft) :to-throw 'user-error)
        (expect (file-exists-p (utterson-test--file "_drafts/bare.md")) :to-be-truthy))))

  (describe "utterson-refresh-date"
    (it "re-dates a tracked post and renames it to match"
      (let ((post (concat "_posts/" utterson-test--today "-old.md")))
        (with-current-buffer (find-file-noselect (utterson-test--file "_posts/2025-12-31-old.md"))
          (utterson-refresh-date)
          (expect (buffer-file-name) :to-equal (utterson-test--file post))
          (expect (buffer-modified-p) :to-be nil)
          (expect (utterson-test--buffer-has (concat "^" utterson-test--date-line "\ntags:\n- Emacs 30\n- Emacs\n---"))
                  :to-be-truthy))
        (expect (utterson-test--status)
                :to-match (concat "^R[ M] +_posts/2025-12-31-old\\.md -> " post "$"))))

    (it "keeps the name on a same-day refresh"
      (with-current-buffer (find-file-noselect (utterson-test--file "_posts/2025-12-31-old.md"))
        (utterson-refresh-date)
        (let ((name (buffer-file-name)))
          (utterson-refresh-date)
          (expect (buffer-file-name) :to-equal name)
          (expect (buffer-modified-p) :to-be nil))))

    (it "reads the date with a prefix argument"
      (with-current-buffer (find-file-noselect (utterson-test--file "_posts/2025-12-31-old.md"))
        (utterson-test--answering '(("Date: " . "2031-01-02 09:00 +0300"))
          (utterson-refresh-date t))
        (expect (buffer-file-name) :to-equal (utterson-test--file "_posts/2031-01-02-old.md"))
        (expect (utterson-test--buffer-has "^date: 2031-01-02 09:00 \\+0300$") :to-be-truthy)))

    (it "only updates the front matter of a draft"
      (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/foo.md"))
        (utterson-test--answering '(("Date: " . "2032-03-04 08:00 +0300"))
          (utterson-refresh-date t))
        (expect (buffer-file-name) :to-equal (utterson-test--file "_drafts/foo.md"))
        (expect (buffer-modified-p) :to-be nil)
        (expect (utterson-test--buffer-has "^date: 2032-03-04 08:00 \\+0300$") :to-be-truthy)))

    (it "refuses anything else"
      (with-current-buffer (find-file-noselect (utterson-test--file "other/readme.md"))
        (expect (utterson-refresh-date) :to-throw 'user-error))))

  (describe "utterson-new-post"
    (it "creates a dated post from the title, quoting it for YAML"
      (let ((default-directory (utterson-test--file "_posts/")))
        (utterson-test--answering '(("Title: " . "Neocaml 0.9: A Better REPL")
                                    ("Slug: " . initial)
                                    ("Tags: " . ("Emacs" "OCaml")))
          (utterson-new-post))
        (expect (buffer-file-name)
                :to-equal (utterson-test--file (concat "_posts/" utterson-test--today "-neocaml-0-9-a-better-repl.md")))
        (expect (buffer-modified-p) :to-be nil)
        (expect (file-exists-p (buffer-file-name)) :to-be-truthy)
        (expect (buffer-string)
                :to-match (concat "\\`---\nlayout: post\ntitle: 'Neocaml 0\\.9: A Better REPL'\n"
                                  utterson-test--date-line "\ntags:\n- Emacs\n- OCaml\n---\n\n\\'"))
        (expect (eobp) :to-be-truthy)))

    (it "skips the tags prompt when there is no tags key"
      (let ((default-directory (utterson-test--file "_posts/"))
            (utterson-tags-key nil))
        (utterson-test--answering '(("Title: " . "Untagged") ("Slug: " . initial))
          (utterson-new-post))
        (expect (buffer-string) :to-match (concat "\\`---\nlayout: post\ntitle: Untagged\n" utterson-test--date-line "\n---\n\n\\'"))))

    (it "refuses to clobber an existing post"
      (let ((default-directory (utterson-test--file "_posts/")))
        (expect (utterson-test--answering '(("Title: " . "Bar")
                                            ("Slug: " . initial)
                                            ("Date: " . "2026-01-01 10:00 +0300")
                                            ("Tags: " . nil))
                  (utterson-new-post t))
                :to-throw 'user-error)))

    (it "refuses an empty slug"
      (let ((default-directory (utterson-test--file "_posts/")))
        (expect (utterson-test--answering '(("Title: " . "") ("Slug: " . initial))
                  (utterson-new-post))
                :to-throw 'user-error))))

  (describe "utterson-new-draft"
    (it "picks the site from the search path when outside one"
      (let ((default-directory temporary-file-directory)
            (utterson-search-path (list (file-name-directory (directory-file-name utterson-test--site))
                                        "/nonexistent/path")))
        (utterson-test--answering `(("Site: " . ,(abbreviate-file-name (directory-file-name utterson-test--site)))
                                    ("Title: " . "Hello, World!")
                                    ("Slug: " . initial)
                                    ("Tags: " . nil))
          (utterson-new-draft))
        (expect (buffer-file-name) :to-equal (utterson-test--file "_drafts/hello-world.md"))
        (expect (buffer-string)
                :to-match (concat "\\`---\nlayout: post\ntitle: Hello, World!\n" utterson-test--date-line "\n---\n\n\\'"))))

    (it "falls back to reading a directory when the search path has no sites"
      (let ((default-directory temporary-file-directory)
            (utterson-search-path nil))
        (utterson-test--answering `(("Site root: " . ,utterson-test--site)
                                    ("Title: " . "Third")
                                    ("Slug: " . "custom-slug")
                                    ("Tags: " . ("Emacs")))
          (utterson-new-draft))
        (expect (buffer-file-name) :to-equal (utterson-test--file "_drafts/custom-slug.md"))
        (expect (buffer-string) :to-match "\ntags:\n- Emacs\n---\n\n\\'"))))

  (describe "utterson-find-post"
    (it "offers drafts first, then posts newest first, and visits the pick"
      (let ((default-directory utterson-test--site))
        (utterson-test--answering '(("Article: " . "_posts/tech/2024-06-01-nested.md"))
          (utterson-find-post))
        (expect utterson-test--candidates
                :to-equal '("_drafts/foo.md" "_drafts/nodate.md" "_drafts/untracked.md"
                            "_posts/2026-01-01-bar.md" "_posts/2025-12-31-old.md"
                            "_posts/2025-11-01-tagged.md" "_posts/tech/2024-06-01-nested.md"))
        (expect (buffer-file-name) :to-equal (utterson-test--file "_posts/tech/2024-06-01-nested.md")))))

  (describe "utterson-insert-post-url"
    (it "inserts a post_url tag, offering the posts with their titles"
      (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/foo.md"))
        (goto-char (point-max))
        (utterson-test--answering '(("Post: " . "tech/2024-06-01-nested"))
          (utterson-insert-post-url))
        (expect utterson-test--candidates
                :to-equal '("2026-01-01-bar" "2025-12-31-old" "2025-11-01-tagged" "tech/2024-06-01-nested"))
        (expect utterson-test--annotations
                :to-equal '("  Bar: The 'Sequel'" "  Old" "  Tagged \"Twice\"" "  Nested"))
        (expect (utterson-test--buffer-has "{% post_url tech/2024-06-01-nested %}\\'") :to-be-truthy))))

  (describe "utterson-insert-post-link"
    (it "inserts a Markdown link titled like the post"
      (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/foo.md"))
        (goto-char (point-max))
        (utterson-test--answering '(("Post: " . first))
          (utterson-insert-post-link))
        (expect (utterson-test--buffer-has "\\[Bar: The 'Sequel'\\]({% post_url 2026-01-01-bar %})\\'")
                :to-be-truthy))))

  (describe "utterson-insert-image"
    (it "offers the images, subfolders included, and inserts an image tag"
      (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/foo.md"))
        (goto-char (point-max))
        (utterson-test--answering '(("Image: " . "assets/images/2026/dog.jpg"))
          (utterson-insert-image))
        (expect utterson-test--candidates :to-equal '("assets/images/2026/dog.jpg" "assets/images/cat.png"))
        (expect (utterson-test--buffer-has "!\\[dog\\](/assets/images/2026/dog\\.jpg)\\'") :to-be-truthy))))

  (describe "utterson-insert-asset"
    (it "offers everything under the assets folder and links non-images"
      (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/foo.md"))
        (goto-char (point-max))
        (let ((utterson-asset-url-style 'relative-url))
          (utterson-test--answering '(("Asset: " . "assets/files/slides.pdf"))
            (utterson-insert-asset)))
        (expect utterson-test--candidates
                :to-equal '("assets/files/slides.pdf" "assets/images/2026/dog.jpg" "assets/images/cat.png"))
        (expect (utterson-test--buffer-has "\\[slides\\]({{ '/assets/files/slides\\.pdf' | relative_url }})\\'")
                :to-be-truthy))))

  (describe "utterson-add-image"
    (it "copies the file into the images folder under the chosen name and inserts it"
      (let ((screenshot (make-temp-file "Screenshot 2026-08-26" nil ".png" "pixels\n")))
        (unwind-protect
            (with-current-buffer (find-file-noselect (utterson-test--file "_drafts/foo.md"))
              (goto-char (point-max))
              (utterson-test--answering '(("Save as: " . "utterson-menu.png"))
                (utterson-add-image screenshot))
              (expect (utterson-test--slurp "assets/images/utterson-menu.png") :to-equal "pixels\n")
              (expect (utterson-test--buffer-has "!\\[utterson-menu\\](/assets/images/utterson-menu\\.png)\\'")
                      :to-be-truthy))
          (delete-file screenshot)))))

  (describe "utterson-serve"
    (it "runs the serve command from the site's root"
      (let ((default-directory (utterson-test--file "_posts/"))
            started)
        (cl-letf (((symbol-function 'compilation-start)
                   (lambda (command &rest _) (setq started (cons command default-directory)))))
          (utterson-serve))
        (expect started :to-equal (cons utterson-serve-command utterson-test--site)))))

  (describe "global-utterson-mode"
    (it "turns the mode on in the site's file buffers only"
      (unwind-protect
          (progn
            (global-utterson-mode 1)
            (with-current-buffer (find-file-noselect (utterson-test--file "_config.yml"))
              (expect utterson-mode :to-be t))
            (let ((elsewhere (make-temp-file "utterson-elsewhere-")))
              (unwind-protect
                  (with-current-buffer (find-file-noselect elsewhere)
                    (expect utterson-mode :to-be nil)
                    (kill-buffer))
                (delete-file elsewhere)))
            (with-temp-buffer
              (expect utterson-mode :to-be nil)))
        (global-utterson-mode -1)))))

(provide 'utterson-test)

;;; utterson-test.el ends here
