# Security policy

BeyondRep handles workout and health data, so security reports get priority.

## Reporting a vulnerability

Don't open a public issue, discussion or pull request for a vulnerability. Report it privately through GitHub instead:

https://github.com/mishraaditya595/BeyondRep-Health/security/advisories/new

This is the **Report a vulnerability** button on the repository's Security tab. Please include:

- what an attacker could do, and to whose data
- the steps to reproduce it, using test accounts and synthetic data only
- the app, platform and version or commit you tested

Areas we care most about: account isolation, authentication, cloud sync and upload, data export and account deletion, and the Supabase policies under `supabase/`.

## What to expect

The maintainer will acknowledge the report, work on a fix privately, and credit you in the advisory unless you'd rather stay anonymous. Please give us a reasonable time to ship a fix before you disclose anything publicly.

## Supported versions

BeyondRep has not had a public release yet. Reports are checked against the `main` branch.

## Out of scope

- Findings that need a rooted or jailbroken device, or physical access to an unlocked phone
- Reports from automated scanners with no working proof
- Denial of service through high request volume
