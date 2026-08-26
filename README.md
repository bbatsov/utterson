# utterson

[![CI](https://github.com/bbatsov/utterson/actions/workflows/ci.yml/badge.svg)](https://github.com/bbatsov/utterson/actions/workflows/ci.yml)

A small set of Emacs commands for writing on a [Jekyll](https://jekyllrb.com) blog,
named after Gabriel John Utterson, Doctor Jekyll's loyal friend, the one who kept his
affairs in order.

## Philosophy

Utterson doesn't try to be a Jekyll IDE. If you want dashboards, deploys and previews of
individual posts, [hyde](https://github.com/nibrahim/Hyde) and
[easy-jekyll](https://github.com/masasam/emacs-easy-jekyll) have you covered. Utterson
comes from a different observation: a Jekyll site is just a folder of Markdown files
with YAML front matter, and everything worth automating about writing for one is
bookkeeping.

- Naming the file after the date and the title, and keeping the two in step.
- Filling in the front matter, with the tags you've used before at hand.
- Moving an article between `_drafts/` and `_posts/` without breaking git's history.
- Linking to other posts and to images without looking up their names.

So that's what it does, one small command per chore, and nothing else. Git, the editor
and the browser stay yours: renames go through vc so git records them as renames,
`utterson-serve` runs Jekyll in a buffer and that's the extent of its ambitions, and
nothing ever deploys anything. If you already have a workflow, Utterson should slot into
it rather than replace it.

## Installation

Utterson isn't on any package archive yet. With `package-vc` (Emacs 29+):

```elisp
(use-package utterson
  :vc (:url "https://github.com/bbatsov/utterson" :rev :newest))
```

## Configuration

```elisp
(use-package utterson
  :vc (:url "https://github.com/bbatsov/utterson" :rev :newest)
  :custom
  ;; where to look for sites when a command runs outside one
  (utterson-search-path '("~/projects/"))
  :config
  ;; the commands live in a keymap you bind under a prefix of your choice
  (keymap-set utterson-mode-map "C-c j" 'utterson-command-map)
  ;; enable utterson-mode in the buffers of every Jekyll site
  (global-utterson-mode +1))
```

`utterson-mode` is a minor mode with a menu and `utterson-mode-map`, which is empty until
you bind `utterson-command-map` in it. `global-utterson-mode` turns it on in every local
file buffer under a `_config.yml`.

The other options, with their defaults:

| Option                        | Default                                          | Meaning                                                                                                                               |
|-------------------------------|--------------------------------------------------|---------------------------------------------------------------------------------------------------------------------------------------|
| `utterson-date-format`        | `%Y-%m-%d %H:%M %z`                              | Format of the `date` front matter; it has to start with the day, which names post files                                               |
| `utterson-layout`             | `post`                                           | `layout` of new articles; `nil` leaves it to the site's front matter defaults                                                         |
| `utterson-tags-key`           | `tags`                                           | Front matter key for the tags; `categories` for sites that classify that way, `nil` to skip the prompt                                |
| `utterson-extra-front-matter` | `nil`                                            | Extra `(key . value)` lines for every new article, e.g. `(("comments" . "true"))`                                                     |
| `utterson-file-extension`     | `.md`                                            | Extension of new article files                                                                                                        |
| `utterson-images-directory`   | `assets/images`                                  | Where the images live, relative to the site                                                                                           |
| `utterson-assets-directory`   | `assets`                                         | Where the static files live, relative to the site                                                                                     |
| `utterson-asset-url-style`    | `absolute`                                       | `absolute` for `/assets/images/cat.png`, `relative-url` for `{{ '/assets/images/cat.png' \| relative_url }}` (sites with a `baseurl`) |
| `utterson-serve-command`      | `bundle exec jekyll serve --drafts --livereload` | What `utterson-serve` runs from the site's root                                                                                       |

## Commands

With the `C-c j` prefix from the configuration above:

| Key       | Command                     | What it does                                                                                               |
|-----------|-----------------------------|------------------------------------------------------------------------------------------------------------|
| `C-c j p` | `utterson-new-post`         | Prompts for a title, the file name slug derived from it and tags, then creates `_posts/YYYY-MM-DD-slug.md` |
| `C-c j d` | `utterson-new-draft`        | Same, but as `_drafts/slug.md`                                                                             |
| `C-c j t` | `utterson-toggle-draft`     | Promotes the current draft to a post, dating it now, or demotes a post back to a draft                     |
| `C-c j r` | `utterson-refresh-date`     | Sets the current post's `date` to now and renames the file to match                                        |
| `C-c j f` | `utterson-find-post`        | Visits an article of the site: drafts first, then posts, newest first                                      |
| `C-c j u` | `utterson-insert-post-url`  | Inserts a `{% post_url ... %}` tag for one of the site's posts                                             |
| `C-c j l` | `utterson-insert-post-link` | Inserts a Markdown link to one of the site's posts, titled like the post                                   |
| `C-c j i` | `utterson-insert-image`     | Inserts an image tag for a file under `assets/images`                                                      |
| `C-c j I` | `utterson-add-image`        | Copies a file into `assets/images` (renaming it on the way if you like) and inserts its image tag          |
| `C-c j a` | `utterson-insert-asset`     | Inserts a link to a file under `assets` (an image tag if it's an image)                                    |
| `C-c j s` | `utterson-serve`            | Runs the serve command from the site's root in a `*jekyll serve*` buffer                                   |

Every command that dates something accepts a prefix argument (`C-u`) to read the date
from the minibuffer instead of using the current time.

## Workflows

### Writing a post

`C-c j p` from anywhere in the site. Utterson asks for the title, offers a slug derived
from it (`Neocaml 0.9: A Better REPL` becomes `neocaml-0-9-a-better-repl`, and you can
shorten it right there) and the tags, completing against every tag the site's posts
already use, so you don't end up with both `Emacs` and `emacs`. The file lands in
`_posts/`, saved, with the front matter filled in and point right after it:

```yaml
---
layout: post
title: 'Neocaml 0.9: A Better REPL'
date: 2026-08-26 10:00 +0300
tags:
- Emacs
- OCaml
---
```

The title gets quoted only when YAML needs it. Then you write.

### Drafting first

Some articles take a week. `C-c j d` starts one in `_drafts/`, where `jekyll serve
--drafts` shows it but a deploy doesn't. When it's ready, `C-c j t` moves it to
`_posts/`, gives it the current date, both in the file name and in the front matter, and
stages the rename with git (a `git mv`, not a delete plus an untracked file, so the
history follows). Changed your mind? `C-c j t` again moves it back, and it keeps its
date so the draft ordering stays put.

### Scheduling a post

Jekyll doesn't publish posts dated in the future unless told to, which makes the date
a scheduling tool. `C-u C-c j t` (or `C-u C-c j p`) asks for the date instead of
assuming now, pre-filled with the current time so you only edit the part that matters.
Write `2026-09-01 10:00 +0300`, and the file is named `2026-09-01-...` to match.

### Reviving a stale post

You wrote a post straight into `_posts/`, didn't get around to publishing it, and now
it's dated last Tuesday. `C-c j r` sets the date to now and renames the file so the two
agree again. `C-u C-c j r` lets you pick the date. On a draft it only touches the front
matter, since drafts have no date in their names.

### Cross-referencing

Jekyll's `post_url` tag is the right way to link between posts, because it survives a
change of permalink style, but it wants the post's file name, which nobody remembers.
`C-c j u` completes over the posts, newest first, with their titles as annotations, and
inserts `{% post_url 2026-08-13-projectile-3-4 %}`, which is what you want inside the
parentheses of a link you're already typing. `C-c j l` inserts the whole link, titled
like the post: `[Projectile 3.4]({% post_url 2026-08-13-projectile-3-4 %})`. Posts kept
in category folders under `_posts/` work too; the tag then carries the folder.

### Images and other resources

`C-c j i` completes over `assets/images` (subfolders included) and inserts
`![cat](/assets/images/cat.png)`. `C-c j I` is for the screenshot that's still on your
desktop: it copies the file into `assets/images`, asks what to call it there (so
`Screenshot 2026-08-26 at 13.45.12.png` can become `utterson-menu.png`), and inserts the
tag. `C-c j a` does the same over the whole `assets` folder, inserting a plain link for
anything that isn't an image, like a PDF.

Sites served from a subpath (project pages on GitHub, say) need their asset URLs to go
through Jekyll's `relative_url` filter; set `utterson-asset-url-style` to
`relative-url` and every inserted URL becomes `{{ '/assets/images/cat.png' | relative_url }}`.

### Previewing

`C-c j s` runs `bundle exec jekyll serve --drafts --livereload` from the site's root in a
`*jekyll serve*` buffer and leaves it running. Change the command through
`utterson-serve-command` if your setup differs.

### Several sites

Every command works out which site it's in from the current buffer's file. Outside a site
(in `*scratch*`, say) it offers the sites found in `utterson-search-path`, so `C-c j p`
from anywhere can start a post on any of your blogs.

## Status

Extracted from my Emacs config, where these commands served three blogs for a good
while. The package is young, though, so expect the odd rough edge; reports and patches
are welcome.

## License

Copyright © 2026 Bozhidar Batsov and [contributors](https://github.com/bbatsov/utterson/contributors).

Distributed under the GNU General Public License, version 3.
