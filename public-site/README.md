# LivestokOS public website

This is a static HTML website with no build step or runtime dependencies. Deploy
the contents of this directory as the document root for
`livestockos.nyxarith.com`.

Configure the static host to serve each directory's `index.html` for its clean
route (for example, `/platform/` serves `platform/index.html`). Keep directory
index routing enabled so public URLs do not expose `.html` extensions.

The canonical URLs, sitemap and crawler files use `https://livestockos.nyxarith.com`.
Update them together if the public domain changes.
