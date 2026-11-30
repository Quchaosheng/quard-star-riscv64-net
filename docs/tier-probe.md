# Documentation-only CI tier probe

This file exists only to verify one property of the `m8-smoke` workflow: a pull
request that changes documentation and nothing else must select `tier: none` and
skip the QEMU runtime tier.

It is not part of the project's documentation. Its pull request is closed
without merging once the tier decision has been observed.
