# Contributing to utterson

If you discover issues, have ideas for improvements or new features,
please report them to the [issue tracker][1] of the repository or
submit a pull request. Please, try to follow these guidelines when you
do so.

## Issue reporting

* Check that the issue has not already been reported.
* Check that the issue has not already been fixed in the latest code
  (a.k.a. `main`).
* Be clear, concise and precise in your description of the problem.
* Open an issue with a descriptive title and a summary in grammatically correct,
  complete sentences.
* Mention your Emacs and Jekyll versions and operating system.
* Include any relevant code to the issue summary.

## Pull requests

* Use a topic branch to easily amend a pull request later, if necessary.
* Write [good commit messages][2].
* Mention related tickets in the commit messages (e.g. `[Fix #N] Keep the category folder when ...`).
* Update the [changelog][3].
* Use the same coding conventions as the rest of the project.
* Verify your Emacs Lisp code with `checkdoc` (`C-c ? d`).
* Add tests for your changes to `test/utterson-test.el` and make sure `eldev test` passes.
* [Squash related commits together][4].
* Open a [pull request][5] that relates to *only* one subject with a clear title
  and description in grammatically correct, complete sentences.

## Development

The project uses [Eldev](https://github.com/emacs-eldev/eldev):

```shell
eldev byte-compile --warnings-as-errors
eldev test
eldev lint
```

The tests create throwaway Jekyll sites in temporary git repositories, so `git`
has to be on your `PATH`.

[1]: https://github.com/bbatsov/utterson/issues
[2]: https://chris.beams.io/posts/git-commit/
[3]: https://github.com/bbatsov/utterson/blob/main/CHANGELOG.md
[4]: http://gitready.com/advanced/2009/02/10/squashing-commits-with-rebase.html
[5]: https://help.github.com/articles/using-pull-requests
