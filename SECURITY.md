# Security

Plan Revision Compare reads local PDFs. Use caution with files from untrusted sources and keep the OS and PDF dependencies up to date.

For a suspected vulnerability, use **Security → Report a vulnerability** if the repository has private reporting enabled, or contact the maintainer privately before posting technical details publicly. Include affected versions and a minimal synthetic example. Never send real construction drawings, secrets or personal data.

## Evaluation boundary

See the [controlled pilot checklist](docs/pilot.md) for data handling, operational limits and release gates. Reports may contain original sheet data outside visible crops. Treat them as confidential source documents. Use no untrusted PDFs in this evaluation build.

The Windows candidate is unsigned. The package inventory and CI digest support file comparison. Publisher-based AppLocker rules require signed files. See [Microsoft's publisher rule guidance](https://learn.microsoft.com/en-us/windows/security/application-security/application-control/windows-defender-application-control/applocker/understanding-the-publisher-rule-condition-in-applocker).
