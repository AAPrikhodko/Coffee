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
cd web && nvm use 22 && npx wrangler pages deploy . --project-name geolocoffee --branch main
```

Wrangler 4 needs Node 22.12+; the shell default here is 20. If the upload
fails with `fetch failed` right after login, retry with
`NODE_OPTIONS=--dns-result-order=ipv4first`. Cloudflare's Email Address
Obfuscation rewrites `mailto:` links on the live pages, so a byte-for-byte
diff against `web/` always differs there.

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

`support@geolocoffee.com` sends and receives, but it is not a mailbox — it is
two free halves bolted together, and knowing which half is which matters when
something breaks.

Receiving is Cloudflare Email Routing: `MX` onto `route1..3.mx.cloudflare.net`,
an SPF record, a DKIM key on `cf2024-1._domainkey`, and one rule forwarding
`support@` to the personal Gmail account. Cloudflare has no outbound SMTP at
all, so this half can only deliver mail inward.

Sending is Gmail's *Send mail as*, authenticated against `smtp.gmail.com:587`
with a Google app password. That is why the SPF record carries two includes:

```
v=spf1 include:_spf.mx.cloudflare.net include:_spf.google.com ~all
```

**Do not publish a strict DMARC policy.** Mail sent this way is DKIM-signed by
`gmail.com` and its envelope sender is the Gmail account, so neither signature
nor envelope aligns with `geolocoffee.com`. A `p=quarantine` record — which
several popular guides for this exact setup recommend — would therefore
quarantine our own replies to users. There is deliberately no `_dmarc` record.
Free Gmail cannot DKIM-sign for a domain it does not host; the fix, if replies
ever start landing in spam, is a real relay, not a DNS tweak.

Two things that will waste an afternoon otherwise:

Email Routing locks the records it creates **and hides them from DNS → Records**,
so the SPF record simply is not there to edit. Unlock them first —
`PATCH /zones/{id}/email/routing/dns`, or Email Routing → Settings → Unlock.
They are unlocked on this zone now, which also means they can be deleted by
hand; deleting the `MX` records stops incoming mail instantly.

Only one `v=spf1` record may exist on a name. Merge includes into the existing
record; adding a second one breaks SPF evaluation entirely rather than
combining the two.

A destination address that matches the Cloudflare account owner is verified
automatically. Any other inbox gets a confirmation link and forwarding stays
off until it is clicked.

## Before submission

- [x] Both pages load over HTTPS at the addresses above (Apple checks the privacy URL).
- [x] `support@geolocoffee.com` delivers in both directions — tested end to end.
- [ ] The operator paragraph in both documents names whoever ends up holding the
      App Store account. It is a single marked-up block in each file; see the
      `OPERATOR IDENTITY` comment.
- [x] `AppLinks.appStoreProductURL` has the real Apple ID (`6834105874`)
      (only knowable after the first build reaches App Store Connect).
