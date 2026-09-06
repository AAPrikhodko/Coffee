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

## The domain

Done, and recorded here because none of it is visible from the repository.
`geolocoffee.com` is registered at reg.ru but its nameservers now point at
Cloudflare (`alex`/`athena.ns.cloudflare.com`), so the zone — and with it the
future MX records — lives in the same account as the Pages project. The apex
and `www` are `CNAME`s onto `geolocoffee.pages.dev`, proxied; an apex `CNAME`
is legal here because Cloudflare flattens it. Certificates come from Google
Trust Services and renew on their own.

Two things about this that cost time and would cost it again:

The OAuth token wrangler holds can read zones but not write DNS records, so
`POST /zones/{id}/dns_records` answers `10000 Authentication error`. Attaching
a custom domain over the API therefore leaves it `pending` forever — the API
does not create the record the way the dashboard wizard does. Either add the
two `CNAME`s by hand first, or do the whole custom-domain step in the UI.

`.com` delegation propagated in about five minutes despite reg.ru warning about
24 hours, but the dashboard kept showing a stale "pending until we can verify
ownership" banner well after the zone had gone active. Trust
`GET /zones?name=…` over the banner.

`geolocoffee.ru` and `geolocoffee.store` are still parked at reg.ru. Nothing in
the app refers to them; they can redirect to the `.com` whenever it matters.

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
