# geolocoffee.com

The public site: a support/landing page plus the two legal documents Apple
requires a link to at submission. Plain static HTML, no build step — what is in
this folder is what gets served.

| File | Served at | Used by |
|---|---|---|
| `index.html` | `/` | App Store **Support URL** field |
| `privacy.html` | `/privacy` | App Store **Privacy Policy URL** field, and Settings → About in the app |
| `terms.html` | `/terms` | Settings → About in the app |

The app reads these URLs from a single file, `Features/Settings/Domain/AppLinks.swift`.
Change a path here and change it there.

## Deploying

Cloudflare Pages, connected to this repository:

1. Cloudflare dashboard → **Workers & Pages** → **Create** → **Pages** → **Connect to Git**, pick this repo.
2. Build settings: framework preset **None**, build command **empty**, output directory **`web`**.
3. Deploy. Every push to `main` republishes.
4. **Custom domains** → add `geolocoffee.com` and `www.geolocoffee.com`.
5. Point `geolocoffee.ru` and `geolocoffee.store` at the same place with a bulk redirect to `geolocoffee.com`, so there is one canonical address.

Cloudflare Pages serves `privacy.html` at `/privacy` without configuration, so
the extension-free links in the pages and in the app work as written.

## Support mailbox

`support@geolocoffee.com` is a forwarding address, not a mailbox:
Cloudflare dashboard → the `geolocoffee.com` zone → **Email** → **Email Routing**
→ enable, then add a custom address `support@` forwarding to a personal inbox.
Free, and it means the address on the App Store listing is on the app's own
domain rather than a Gmail account.

Verify the destination address before relying on it — Cloudflare sends a
confirmation link there and forwarding stays off until it is clicked.

## Before submission

- [ ] Both pages load over HTTPS at the addresses above (Apple checks the privacy URL).
- [ ] `support@geolocoffee.com` actually delivers — send one test message.
- [ ] The operator paragraph in both documents names whoever ends up holding the
      App Store account. It is a single marked-up block in each file; see the
      `OPERATOR IDENTITY` comment.
- [ ] `AppLinks.appStoreProductURL` has the real Apple ID instead of `0000000000`
      (only knowable after the first build reaches App Store Connect).
