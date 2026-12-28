# v1.8.4 stable source release readiness — build 10909

Founder accepted the RC9 development phase and authorized final publication on 2026-12-28. Exact accepted candidate `4e5a19aa6fc987d562559dd621a9f9e9994dd6cb` passed [native Apple Silicon CI](https://github.com/HartBeat-OS/knowledge-harvester/actions/runs/52335696696), job 161865817337. The founder chose to release source first and prepare the compiled edition for signing; a Developer ID certificate and notarization setup are not yet available.

## Source release gate
- Promote the accepted build to stable identity (v1.8.4, build 10909, no RC marker); keep app runtime behavior unchanged.
- Verify exact native compile/test/signature and stable release identity, support RC9-to-stable upgrade and stable reinstall without relaxing prior backup, version, signature or permission safeguards.
- Version-match setup, Instructions, About, README, contributor guidance and release notes; retain historical test plans, brand rights and licenses.
- Record exact stable native CI, verified merge tree and tag/release evidence in [PR #44](https://github.com/HartBeat-OS/knowledge-harvester/pull/44). Founder acceptance is not independent verification of every interactive GUI, clean-install, permission or live update case.

## Compiled signing-input and user edition
- Native CI packages only the verified arm64 stable app into an explicitly UNNOTARIZED signing-input ZIP, tests extraction and code signature, and records SHA-256 and exact source commit. The CI artifact is for maintainers, expires under GitHub retention, and requires authenticated access. It is not a consumer download.
- No credentials are stored in this public repository. Before a compiled consumer edition can ship: obtain the authorized Developer ID Application identity, sign with hardened runtime and reviewed entitlements, notarize, staple, assess Gatekeeper, test a clean Apple Silicon Mac plus supported upgrade paths, verify the final archive and publish its checksums. Do not bypass protections or use an ad-hoc build as a notarized distribution.
- Follow [compiled release preparation](docs/releases/COMPILED-MAC.md). No new runtime permissions, dependencies, paid services or storage migration. No Core, Gate 4, other repository or cross-platform changes.
- Apple Silicon only; Intel Mac, Windows and Ubuntu remain deferred.

See [release notes](docs/releases/v1.8.4.md), [RC9 acceptance](V1.8.4-RC9-TEST-PLAN.md), and [historical source readiness](docs/releases/v1.8.3-readiness.md).
