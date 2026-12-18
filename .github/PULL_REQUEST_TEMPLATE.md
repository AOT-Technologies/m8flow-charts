## What and why

<!-- What changes, and why. Link the Jira ticket or issue. -->

## Charts changed

| Chart | Old version | New version | Kind of change |
|-------|-------------|-------------|----------------|
|       |             |             | patch / minor / major |

## Checklist

- [ ] Every changed chart has a higher `version` in `Chart.yaml` ([versioning rules](../CONTRIBUTING.md#versioning)).
- [ ] `artifacthub.io/changes` in `Chart.yaml` lists this version's changes.
- [ ] New or changed values have a `# key -- description` comment, and `make docs` has been run.
- [ ] `make check` passes locally (or CI is green).
- [ ] Breaking change? The major version is bumped and the chart README's upgrade notes say what to do.
- [ ] No secrets, account IDs, hostnames of private systems or real credentials in values, examples or docs.
