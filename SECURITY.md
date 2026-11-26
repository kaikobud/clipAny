# Security policy

## Reporting a vulnerability

Please report security problems **privately**, not in a public issue:

1. Use GitHub's private vulnerability reporting: the repository's **Security** tab › **Report a vulnerability**.
2. If that isn't possible, write to `security@clipany.example.invalid` (a placeholder until the clipAny website exists).

Please include what is affected, how to reproduce it, what an attacker could do with it, and the clipAny and macOS versions. Leave out real clipboard contents.

You'll get an answer as soon as the maintainer can. Please give us a reasonable time to fix the problem before you talk about it publicly.

## Supported versions

Only the latest release gets security fixes.

## Scope

clipAny keeps your clipboard history on your Mac only. Anything that could make it read, keep or send data it shouldn't is in scope: copies marked as concealed or transient being saved, data leaving the Mac, deleted data that can still be recovered, or the update mechanism accepting an update that isn't signed with clipAny's key.
