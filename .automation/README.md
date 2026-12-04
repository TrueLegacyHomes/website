# Automation triggers

Claude cloud scheduled tasks drive the estate sales workflow by pushing small
"trigger" files to the `staging` branch. GitHub Actions does the real work.

| File (push to `staging`) | Starts | Touches |
|---|---|---|
| `run-estate-sales` | `.github/workflows/estate-sales-weekly.yml` | staging site + Mailchimp **draft** |
| `promote-to-production` | `.github/workflows/estate-sales-promote.yml` | merges staging → main, deploys live site |

Write `skip-email` inside `run-estate-sales` to skip the Mailchimp draft.
Each weekly run writes its report to `reports/estate-sales-latest.md`.

Secrets needed (repo Settings → Secrets and variables → Actions):
`CF_API_TOKEN`, `CF_ACCOUNT_ID`, `MAILCHIMP_API_KEY`.
