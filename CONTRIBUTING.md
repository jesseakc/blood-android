# Contributing

Thanks for helping document Blood on Android.

## Privacy rules for contributions

Keep this repository free of anything that identifies a person or a private
project:

- No real names, email addresses, phone numbers, postal addresses, or social
  handles in content or examples.
- No local home-directory paths (`/home/<user>`), hostnames, device serials,
  IP addresses, or private network names. Use `~`, `$HOME`, or placeholders.
- No API keys, tokens, passwords, keystores, signing keys, or `.env` files.
- No private project names, internal URLs, or screenshots containing personal
  information.
- For commands, use generic device names (for example, `dev-phone`) and
  placeholder paths.

Git commit metadata is public. If you contribute from your own machine,
configure git to use a neutral display name and a GitHub noreply address if
you do not want your real name or email published.

## What to include

- Steps you actually ran, with the Blood version, host OS/architecture, NDK
  version, and phone Android version/SoC family (no serial numbers).
- The exact command and observed output or error for verification.
- Clearly mark what is verified versus community-reported or untested.
- Keep findings reproducible: public download URLs, checksums, and generic
  example code only.

## Style

- Markdown, short sections, command blocks that can be copy-pasted.
- Prefer updating existing docs over adding overlapping pages.
- Note the date or Blood version when documenting behavior that may change.
