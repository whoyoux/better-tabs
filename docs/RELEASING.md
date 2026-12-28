# Releasing

## Make a release

1. Merge everything into `main` and wait for the Build check to pass.
2. Tag that commit and push the tag:

   ```sh
   git switch main && git pull
   git tag v1.0.0 && git push origin v1.0.0
   ```

GitHub then runs [`release.yml`](../.github/workflows/release.yml): tests, build,
signature, Apple's notarization, and a public release with a DMG, a ZIP and
checksums. The version comes from the tag. Tags must look like `v1.0.0` and point
to a commit on `main`. Versions below 1.0 are marked as pre-releases.

Then replace the generated list of changes with a few sentences for users:
`gh release edit v1.0.0 --notes-file <file>`.

If it fails before publishing, fix the cause and use **Re-run jobs** when the code
did not change. Otherwise use a new version number: do not move a tag that people
may already have.

To try the packaging on your own Mac, without Apple and without publishing:

```sh
VERSION=0.0.1 scripts/release.sh --skip-notarization
```

## Set up or renew signing

Do this before the first release and then **once a year**: Apple issues Developer
ID certificates for one year. A release stops with a clear message when the
certificate has less than 14 days left. Apps that are already released keep
working after the certificate expires.

You must be the Account Holder of the Apple Developer account.

1. Run `scripts/setup-signing.sh request`. It makes a new private key and a
   request file, and shows the next steps.
2. **Certificate.** Open
   [Certificates](https://developer.apple.com/account/resources/certificates/add),
   choose **Developer ID Application**, then **G2 Sub-CA** if asked. Upload the
   request file and download the `.cer`.
3. **API key.** In App Store Connect, open Users and Access, Integrations,
   [Team Keys](https://appstoreconnect.apple.com/access/integrations/api).
   Generate a key named `better-tabs-notary` with **Developer** access and
   download the `.p8`. Individual keys cannot notarize. The first time, Apple may
   ask you to request access, and may take a while to approve it. When renewing,
   you can use the existing key if you kept its `.p8`. The one from Better Stats works
   too.
4. Run `scripts/setup-signing.sh upload <certificate.cer> <AuthKey.p8>`. It checks
   both files with Apple before it changes anything on GitHub.
5. Move the `.p8` to a password manager, or delete it.

An account can hold five Developer ID Application certificates at a time. Let the
old one expire. Do not revoke it: see below.

## Where the secrets are

In the GitHub environment `release`, which only `v*` tags can use. GitHub never
shows them again, and nothing is kept on your Mac.

| Secret | What it is |
| --- | --- |
| `MACOS_CERTIFICATE` | Certificate and private key, `.p12` as Base64 |
| `MACOS_CERTIFICATE_PWD` | Random password of that file |
| `NOTARY_KEY` | App Store Connect key, `.p8` |
| `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID` | IDs that belong to it |

If the private key is lost, nothing can be recovered. Run the setup again.

## If a key leaks

1. **API key:** in App Store Connect, Team Keys, click Edit, select the key and
   click **Revoke Key**. This is safe for released apps.
2. **Certificate:** in
   [Certificates](https://developer.apple.com/account/resources/certificates/list),
   select it and click **Revoke**, or write to product-security@apple.com. **After
   that, nobody can install versions signed with it**, so do this only for a real
   leak. Other apps with their own certificates are not affected.
3. Run the setup above and publish a new version right away.
4. Delete the old files from GitHub Releases.

Sources: Apple on
[certificates](https://developer.apple.com/support/certificates/),
[revoking](https://developer.apple.com/help/account/certificates/revoke-a-certificate),
[G2 and yearly renewal](https://developer.apple.com/help/account/certificates/replace-developer-id-certificates/) and
[API keys](https://developer.apple.com/help/app-store-connect/get-started/app-store-connect-api/).
