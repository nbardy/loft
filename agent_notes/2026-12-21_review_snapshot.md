# Historical text export

The review branch at `de9f3143` is a text-only export of `fc7b5eda`. Its sole change removed 878 paths, including the corpus, examples and media. The main working tree keeps those files. The export itself can be reproduced byte for byte from its Git tree without deleting any project data.

```sh
mkdir -p out/reviews
git archive --format=tar.gz --prefix=loft/ --output=out/reviews/loft-de9f3143.tar.gz de9f3143
git diff --name-status fc7b5eda de9f3143
```

The rescue at `74b6cb64` adds only a machine-local `node_modules` symlink. The source commit preserves the target string. Package installations remain local to each checkout.
