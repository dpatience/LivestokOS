# LivestokOS public website

This is a static HTML website with no build step or runtime dependencies. Deploy
the contents of this directory as the document root for
`livestockos.nyxarith.com`.

Configure the static host to serve each directory's `index.html` for its clean
route (for example, `/platform/` serves `platform/index.html`). Keep directory
index routing enabled so public URLs do not expose `.html` extensions.

The canonical URLs, sitemap and crawler files use `https://livestockos.nyxarith.com`.
Update them together if the public domain changes.

The PWA icon and AI mark are copied from the existing LivestokOS frontend.
Feature imagery uses optimized JPEG photographs referenced by the HTML pages,
Open Graph metadata and image sitemap. The legacy SVG illustrations in
`assets/visuals/` are retained but are no longer used by the site.

Photo credits:
- Herd monitoring: Anna Ogiienko, [Unsplash](https://unsplash.com/photos/cows-grazing-in-a-field-0AvNK_whrcI)
- Field operator: Land O'Lakes, Inc., [Unsplash](https://unsplash.com/photos/man-holding-tablet-standing-by-a-wooden-fence-outdoors-7ddaKmX7Tow)
- Paddock insights: Matthias Morize, [Unsplash](https://unsplash.com/photos/green-fields-with-stone-walls-FAmG2ZvyGwM)
