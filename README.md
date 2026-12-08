# susanaihoshi

Source for susanaihoshi.ca, built with [Eleventy](https://www.11ty.dev/). Needs Node 22 or later.

```sh
npm ci
npm start          # preview at http://localhost:8080/ with live reload
npm run build      # write the site to _site/
sh scripts/check-links.sh _site
```

Pages are templates in `src/`. Photo captions, links, reviews and old-URL redirects are JSON
files in `src/_data/`. Original photographs are in `src/images/`; the build resizes them.
