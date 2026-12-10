# quietreading.app website

A plain static site built from Figma › 🌐 Website (node 285:14364). No build step, no tracking, no cookies, fonts hosted with the site.

```
index.html      the one-pager
privacy.html    privacy policy (DRAFT: add the legal name and address)
terms.html      terms of use (DRAFT)
support.html    help and contact
404.html        page not found
styles.css      all styles (Lamplight colours from the app)
assets/         pictures exported from Figma, icons, fonts (OFL licences included)
```

## Look at it on this Mac
```
python3 -m http.server 8765 --directory website
```
then open http://localhost:8765

## Publish for free (Cloudflare Pages)
1. Create a free Cloudflare account (you).
2. Workers & Pages › Create › Pages › Upload assets › name it `quietreading` › drag the `website` folder in › Deploy.
   The site is live at https://quietreading.pages.dev straight away.
   (Or from Terminal, after `npx wrangler login`: `npx wrangler pages deploy website --project-name quietreading`.)
3. Domain: buy `quietreading.app` (Cloudflare Registrar, or any registrar), then in the Pages project › Custom domains › add `quietreading.app` and `www.quietreading.app`.
4. Email: Cloudflare › Email › Email Routing › forward `hello@quietreading.app` to your own inbox (free).
5. To update the site later: upload the folder again (or run the deploy command again).

## Before the apps are live
- Store badges say “Coming soon”. When the apps are approved, replace them with the official badges
  (Apple: developer.apple.com/app-store/marketing/guidelines · Google: play.google.com/intl/en_us/badges) and link them to the store pages.
- Add the legal name and address in privacy.html.
- Re-export the pictures from Figma if the mockups change (Hero visual, Widget rows, Quotes visual, Astrid visual, Device · iPhone Duo open; PNG at 2x).
