# geolocoffee.com

The public site: a support/landing page plus the two legal documents Apple
requires a link to at submission. Plain static HTML, no build step — what is in
this folder is what gets served.

| File | Served at | Used by |
|---|---|---|
| `index.html` | `/` | App Store **Support URL** field |
| `privacy.html` | `/privacy` | App Store **Privacy Policy URL** field, and Settings → About in the app |
| `terms.html` | `/terms` | Settings → About in the app |
| `404.html` | anything else | — |

`404.html` is not decoration: without it Pages answers every unknown path with
the homepage and a `200`, so a mistyped privacy link would look healthy to
Apple's checker while serving the wrong page.

The app reads these URLs from a single file, `Features/Settings/Domain/AppLinks.swift`.
Change a path here and change it there.

## Deploying

Cloudflare Pages project `geolocoffee`, published by direct upload:

```sh
cd web && npx wrangler pages deploy . --project-name geolocoffee --branch main
```

Run it from inside `web/`, not from the repository root — Pages treats a
`functions/` directory next to the working directory as Pages Functions, and
at the root it would try to compile the Firebase Cloud Functions instead.

Direct upload rather than the Git integration on purpose. Connecting Cloudflare
to this repository would hand it read access to the whole iOS project so that
three static files could redeploy themselves, and those files change perhaps
twice a year. This also keeps the site independent of what is or is not pushed
to `origin`.

Cloudflare Pages serves `privacy.html` at `/privacy` without configuration, so
the extension-free links in the pages and in the app work as written.

Keep this file out of `web/` — anything in that folder is served publicly.

## Connecting the domain

The site is live at `geolocoffee.pages.dev` regardless of DNS. Putting it on
`geolocoffee.com` needs the zone inside Cloudflare, which is a dashboard job —
neither wrangler nor the OAuth token it holds can create a zone.

1. Cloudflare dashboard → **Add a domain** → `geolocoffee.com` → **Free** plan.
   Cloudflare imports the existing records and hands back two nameservers.
2. reg.ru, where all three domains are registered → the domain's DNS settings →
   replace reg.ru's nameservers with the Cloudflare pair. `.ru` and `.com` both
   allow foreign nameservers; delegation usually updates within the hour.
3. Once the zone shows **Active**: **Workers & Pages** → `geolocoffee` →
   **Custom domains** → add `geolocoffee.com` and `www.geolocoffee.com`.
   The certificate is issued automatically.

Moving the nameservers is what makes the support mailbox possible too — Email
Routing works only on zones whose MX records Cloudflare controls. Pointing a
single `CNAME` at Pages from reg.ru would serve the site but leave no way to
receive mail on the domain.

`geolocoffee.ru` and `geolocoffee.store` can stay parked, or redirect to the
`.com` so there is one canonical address. Nothing in the app refers to them.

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
