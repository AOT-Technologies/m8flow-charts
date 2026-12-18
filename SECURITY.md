# Security policy

## Reporting a vulnerability

Please do not open a public issue for a security problem.

Report it privately through GitHub: on this repository's **Security** tab,
choose **Report a vulnerability**. We acknowledge reports within three working
days and keep you informed until the problem is fixed.

Problems in the m8flow application itself belong to the
[m8flow repository](https://github.com/AOT-Technologies/m8flow/security).

## Supported versions

Only the latest released version of each chart receives fixes. Upgrade to it
before reporting.

## Verifying what you install

Every chart published to `oci://ghcr.io/aot-technologies/m8flow-charts` is signed with
[cosign](https://docs.sigstore.dev/) by this repository's release workflow.
See [Verifying a chart](README.md#verifying-a-chart).
