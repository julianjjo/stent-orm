# How to work in this repo

`main` is protected: every change goes in through a pull request, with no direct pushes.
Everything in the repo and its PRs is written in English.

1. Create a branch from an up-to-date `main`, with a short name that says what changes (`sqlite-prototype`).

   ```
   git switch main && git pull && git switch -c my-change
   ```

2. Push the branch and open the PR as a draft. One PR, one topic.

   ```
   git push -u origin my-change && gh pr create --draft
   ```

   The title and description become the commit message on `main`: say what changes and how to check it.

3. When it is ready and the `test` check passes, mark it as ready and merge it.

   ```
   gh pr ready && gh pr merge --squash
   ```

Each PR becomes a single commit on `main`, and GitHub deletes its branch on merge.
No approval is required, because GitHub does not let you approve your own PR. If someone else joins, require one.
