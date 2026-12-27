# Test pages

Static pages the browser tests open from disk. They are stand-ins written for the tests, not
copies of the real sites: they have the same element names, labels and address shapes the
scrapers look for, and made-up numbers.

- `elements/`: one page that exercises each browser action.
- `gopeer/`: a login form and the investor dashboard.
- `mica/`: the login redirect, the sign-in form, and a single-page portal with the account
  summary, the per-account holdings and a two-page transaction history. The sign-in form
  accepts `investor` / `correct horse` and shows an error for anything else.
